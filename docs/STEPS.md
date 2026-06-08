# Money App — 구현 스텝

`docs/Plan.rtf`를 실행 가능한 스텝으로 분해한 문서.
**세션 안정성을 위해 한 세션당 한 스텝**만 작업한다. 새 세션은 이 파일을 먼저 읽고
`진행 상태`에서 다음 `TODO` 스텝부터 이어서 작업한다.

## 작업 규칙 (Plan에서)
- 서버/백엔드/로그인/회원가입/실시간동기화/SQLite **금지**
- 데이터는 로컬 파일(CSV + JSON)로만 저장
- 내부 데이터/코드/CSV 컬럼은 영어, UI는 한글
- 과도한 추상화 금지, 읽기 쉬운 코드, 작은 파일 단위, 패키지 최소화
- 기능 단위로 자동 커밋(사용자에게 묻지 않음). 커밋 메시지는 `feat:`/`fix:` 형식
- 새 패키지 추가 시 이유 명시

## 의존성 정책
- `path_provider` — 모든 플랫폼에서 쓰기 가능한 앱 문서 디렉토리를 찾기 위해 필요. (승인됨)
- CSV는 **수동 파싱/직렬화**로 처리(RFC4180 따옴표 규칙). 외부 의존성 줄여 장기 유지보수성 확보.
- 숫자 천단위 포맷도 수동 헬퍼로 처리(intl 미사용).

## 디렉토리 구조 (lib)
```
lib/
├── main.dart
├── models/         # Transaction, Category 등 순수 데이터 모델
├── data/           # 파일 경로, CSV/JSON 저장소(repository)
├── screens/        # 화면 단위 위젯
└── widgets/        # 재사용 위젯
```

## 데이터 저장 위치 (런타임)
앱 문서 디렉토리 하위 `money_data/`:
```
money_data/
├── transactions/<year>.csv
├── categories.json
└── settings.json   # (MVP에서는 미사용, 후속)
```
CSV 컬럼: `id,date,type,amount,categoryId,memo`

---

## 스텝 목록 / 진행 상태

- [x] **Step 1 — 데이터 기반**  `상태: DONE`
  - 디렉토리 구조 생성, `path_provider` 추가
  - `models/transaction.dart`, `models/category.dart` (파싱/직렬화 포함)
  - `data/app_paths.dart` (저장 경로 헬퍼, 디렉토리 보장)
  - 모델 단위 테스트
  - 커밋: `feat: add transaction & category models`

- [x] **Step 2 — 카테고리 저장소**  `상태: DONE`
  - `data/category_repository.dart`: categories.json 로딩, 없으면 기본 생성
  - `data/default_categories.dart`: Plan의 기본 카테고리(지출 9 + 수입 4)
  - 테스트
  - 커밋: `feat: add category repository with defaults`

- [x] **Step 3 — CSV 거래 저장소**  `상태: DONE`
  - `data/csv.dart`: RFC4180 인코딩/디코딩 유틸 + 테스트
  - `data/transaction_repository.dart`: 연도별 CSV load/add/update/delete, ID 생성(`yyyyMMdd-NNN`)
  - 테스트
  - 커밋: `feat: add csv transaction storage`

- [x] **Step 4 — 앱 셸 + 거래 목록 + 월별 합계**  `상태: DONE`
  - `main.dart` 교체, 앱 진입/초기화
  - `screens/home_screen.dart`: 월 선택, 거래 목록(카테고리명 한글 표시), 월별 수입/지출/합계
  - 빈 상태 처리
  - 커밋: `feat: add transaction list and monthly summary`

- [x] **Step 5 — 거래 추가 화면 + 카테고리 선택**  `상태: DONE`
  - `screens/transaction_form_screen.dart`: 날짜/구분/금액/카테고리/메모 입력
  - 구분(income/expense)에 따라 카테고리 필터링
  - 추가 후 목록 갱신
  - 커밋: `feat: add transaction form`

- [x] **Step 6 — 거래 수정 / 삭제**  `상태: DONE`
  - 목록 항목 탭 → 수정 폼(같은 화면 재사용), 삭제 버튼
  - 커밋: `feat: add edit and delete transaction`

- [x] **Step 7 — 마무리/다듬기**  `상태: DONE`
  - 금액 천단위 포맷, 정렬(최신 날짜 우선), 데스크톱/안드로이드 레이아웃 점검
  - `flutter analyze` 정리
  - 커밋: `polish: formatting and layout`

---

## 변경 이력 (스텝 완료 시 한 줄씩 추가)
- Step 1: models(Transaction, Category), data/app_paths, path_provider 추가, 모델 테스트 8개 통과.
- Step 2: data/category_repository(load/save/loadByType, 없으면 기본 생성), data/default_categories(지출 9 + 수입 4), 저장소 테스트 5개 통과.
- Step 3: data/csv(RFC4180 encode/decode), data/transaction_repository(연도별 load/add/update/delete, id yyyyMMdd-NNN 생성), csv 테스트 7개 + 거래 저장소 테스트 9개 통과.
- Step 4: main.dart 교체(AppPaths 초기화 후 저장소 주입), screens/home_screen(월 선택 ←/→, 월별 수입/지출/합계 요약, 거래 목록 카테고리 한글 표시·최신 날짜순, 빈 상태 안내). 기본 카운터 위젯 테스트 삭제(Step 4는 위젯 테스트 비요구, MyApp 제거로 무효). analyze 0건, 테스트 28개 통과.
- Step 5: screens/transaction_form_screen(날짜 선택기·구분 SegmentedButton·금액 검증·구분별 카테고리 드롭다운·메모). home_screen에 FAB 추가→폼 열고 저장 시 목록 재로딩. analyze 0건, 테스트 28개 통과.
- Step 6: transaction_form_screen에 existing 인자로 수정 모드 추가(필드 미리 채움·제목/버튼 "수정"·AppBar 삭제 버튼+확인 다이얼로그). 수정 시 연도 변경되면 기존 연도에서 delete 후 새 연도에 새 id로 add, 같은 연도면 id 유지 update. home_screen 목록 항목 탭→수정 폼 열기, 변경 시 재로딩. analyze 0건, 테스트 28개 통과.
- Step 7: lib/format.dart(천단위 콤마 헬퍼 formatThousands/formatAmount, intl 미사용) 추가→home_screen 요약·목록 금액에 적용. home/form body를 Center+ConstrainedBox(maxWidth 600)로 감싸 데스크톱 넓은 창 레이아웃 점검. 정렬은 Step 4의 최신 날짜순 유지 확인. dart format 적용, format_test 5개 추가. analyze 0건, 테스트 33개 통과.
