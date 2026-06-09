# 홈마스터 가계부(.mdb) → 새 앱 거래 데이터 이관 계획

## 배경

예전에 쓰던 PC용 "홈마스터 가계부" 데이터가 MS Access(Jet) `.mdb` 파일로 남아 있고,
이를 지금 만드는 Flutter 가계부 앱으로 가져오려 한다.

> **주의**: 가계부 원본 데이터(`.mdb`)는 **실행 시점에 최신본으로 다시 가져온다.**
> 아래 경로·파일명은 조사 당시(`~/Downloads/backup26-02-27/`) 기준 예시이며,
> 실제 작업 전 최신 백업 폴더 경로로 교체할 것.

### 조사 결과 (read-only 검증 완료)
- `.mdb`는 옛 Jet DB이고, 한글 텍스트는 **CP949(EUC-KR)** 로 저장돼 있다.
  CP949로 디코딩하면 항목명·메모가 정상 복원됨을 확인 → **이관 가능**.
- 파일별 도메인:
  - `homemaster.mdb / homemaster2.mdb / homemaster4.mdb / homemaster5.mdb`
    = **가계부 수입·지출 거래**(날짜·금액·항목·메모·계정과목).
    `homemaster5`가 가장 크고 최신, `homemaster2`는 급여/수입·계정과목 체계가 두드러짐.
  - `asset.mdb` = 자산(증권/카드/부동산), `main.mdb` = 일정·주소록·환경설정 → **이관 대상 아님**.
- 정확한 행/열·금액 추출은 `strings`로는 불가. Jet B-tree를 파싱하는 **`mdbtools`** 필요.

### 결정사항
- **스코프**: 가계부 거래 내역만 (`homemaster*.mdb`). asset/main 제외.
- **대상**: 기존 "기본 가계부"는 건드리지 않고 **새 장부로 분리** (비파괴적).
- **카테고리**: 홈마스터의 계정과목/분류를 **그대로 새 카테고리로 유지**.

## 타겟 앱 데이터 구조 (앱 코드 수정 불필요)

새 장부는 파일만 만들어 넣으면 앱이 그대로 인식한다. macOS 실제 데이터 루트:

```
~/Library/Containers/com.rtics.money/Data/Documents/money_data/
├── ledgers.json                         # 장부 목록(JSON 배열) — 항목 하나 append
├── settings.json                        # activeLedgerId 등 (건드릴 필요 없음)
└── ledgers/<newId>/
    ├── categories.json                  # 카테고리 배열
    └── transactions/<year>.csv          # 연도별 거래
```

- `ledgers.json` 항목: `{ "id", "name", "sortOrder" }` (`lib/models/ledger.dart`)
- 거래 CSV 헤더: `id,date,type,amount,categoryId,memo,item` (`lib/models/transaction.dart`)
  - `id`: `yyyyMMdd-NNN` (같은 날짜 안에서 1부터 순번)
  - `date`: `yyyy-MM-dd` / `type`: `income`|`expense` / `amount`: 양의 정수
  - CSV 인코딩은 `lib/data/csv.dart`(RFC4180)와 동일해야 함.
- 카테고리는 2단계 트리: 대분류(`parentId` 빈 값) → 소분류(`parentId`=대분류 id).
  매핑 안 되는 거래는 type별 "미분류"(`uncategorized_expense`/`uncategorized_income`)로
  (`lib/data/default_categories.dart`).

## 실행 절차

### Phase 0 — 덤프 & 스키마 매핑
1. `brew install mdbtools` 설치.
2. **최신 백업 폴더 경로**의 4개 homemaster 파일을 스테이징(`/tmp/hm_dump/`)에 덤프:
   - `mdb-tables -1 <f>.mdb` — 테이블 목록
   - `mdb-schema <f>.mdb` — 컬럼·타입
   - `mdb-export <f>.mdb <table>` — 각 테이블 CSV(UTF-8).
     한글 깨지면 `iconv -f cp949 -t utf-8` 또는 `MDB_JET3_CHARSET=cp949`로 보정.
3. 덤프를 보고 **거래 테이블·컬럼 매핑 확정**:
   - 날짜(`날짜/일시/거래일자/입력일자`), 금액, 수입/지출 구분(부호 또는 구분 컬럼),
     계정과목 코드, 항목/품목, 적요/비고/메모.
   - 계정과목 체계 테이블(`계정과목/계정분류/계정코드`) → 카테고리 트리 소스.
   - **4개 파일이 서로 다른 기간인지, 중복인지** 판단 → dedup vs 단순 합산 결정.

### Phase 1 — 변환 스크립트 `tool/import_homemaster.dart`
프로젝트 모델/유틸을 재사용하는 일회성 Dart 스크립트(`dart run tool/import_homemaster.dart`).
1. Phase 0의 mdb-export CSV들을 입력으로 받는다.
2. **카테고리 빌드**: 계정분류→대분류, 계정과목→소분류로 매핑해 `Category` 리스트 생성
   (영문 id 자동 생성 + name 한글 보존, sortOrder 10단위). 매핑 안 되면 "미분류".
3. **거래 빌드**: 각 행 → `Transaction` (날짜 파싱, 금액 절댓값+`type`,
   계정과목→categoryId, 항목→`item`, 적요/비고→`memo`). 날짜순 정렬 후 연도별로
   `yyyyMMdd-NNN` id 부여. `Csv.encode`로 직렬화.
4. 출력은 우선 스테이징(`/tmp/new_ledger/`)에 쓰고 **건수·합계·연도 분포 로그** 출력(검수용).

### Phase 2 — 새 장부로 설치 & 검증
1. **안전장치**: 앱 종료 후 `money_data` 폴더 통째로 백업(또는 앱 백업 기능 사용).
2. 새 장부 id(`ledger_<ts>`, `ledger_repository.dart` 규칙) 생성 →
   `ledgers/<newId>/`에 categories.json + transactions/*.csv 배치 →
   `ledgers.json`에 `{id, name:"이전 가계부", sortOrder: max+10}` append.
3. 앱 실행 → 장부 전환에서 "이전 가계부" 선택 → 월별 내역·요약(잔액) 확인.
   홈마스터 원본의 특정 달과 **금액·건수 스팟 체크**로 검증.
4. 기존 "기본 가계부"가 비파괴로 그대로 남아 있는지 확인.

## 위험요소 / 확정 필요
- **인코딩**: mdb-export가 cp949 자동변환 못 하면 iconv 보정 필요(Phase 0에서 확인).
- **4개 homemaster 파일 관계**(기간 분할 vs 중복) — 덤프 후 확정. 중복이면
  (날짜,금액,항목) 기준 dedup.
- **수입/지출 구분 방식**(부호 vs 구분 컬럼) — 덤프에서 확인.
- 변환 스크립트는 일회성 도구.
