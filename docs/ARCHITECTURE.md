# Money App — 프로젝트 구조

가계부(개인 수입/지출 기록) Flutter 앱. 서버/DB 없이 **로컬 파일(CSV + JSON)**로만 동작한다.
이 문서는 코드 구조의 단일 참조점이다. 작업 전 이 문서로 전체 그림을 잡는다.

> **작업 시 주의** (Plan 규칙)
> - 서버/백엔드/로그인/회원가입/실시간 동기화/SQLite **금지**. 저장은 로컬 CSV+JSON만.
> - 내부 데이터·코드·CSV 컬럼은 **영어**, UI 텍스트는 **한글**.
> - 과도한 추상화 금지. 작은 파일, 읽기 쉬운 코드, 패키지 최소화(추가 시 이유 명시).
> - 기능 단위 자동 커밋(`feat:`/`fix:` 형식).

## 기술 스택
- **Flutter** (Material 3), Dart SDK `^3.12.1`
- 의존성: `path_provider`(앱 문서 디렉토리 경로), `cupertino_icons`. dev: `flutter_lints`
- CSV 파싱/직렬화, 천단위 포맷은 **외부 패키지 없이 수동 구현**(`intl`·csv 패키지 미사용)

## 디렉토리 구조 (`lib/`)
```
lib/
├── main.dart                         앱 진입점. AppPaths 초기화 → 저장소 생성 → MoneyApp 실행
├── format.dart                       금액 천단위/「원」 포맷 헬퍼
├── models/                           순수 데이터 모델 (Flutter 의존 없음)
│   ├── transaction.dart              Transaction: CSV 한 행과 1:1, 날짜 파싱/직렬화 포함
│   └── category.dart                 Category: categories.json 한 항목과 1:1, JSON 변환
├── data/                             파일 경로 + 저장소(repository) 계층
│   ├── app_paths.dart                AppPaths: money_data/ 경로 헬퍼, 디렉토리 보장
│   ├── csv.dart                      Csv: RFC4180 encode/decode 유틸 (정적 메서드)
│   ├── default_categories.dart       기본 카테고리 13개(지출 9 + 수입 4)
│   ├── category_repository.dart      CategoryRepository: categories.json load/save/loadByType
│   └── transaction_repository.dart   TransactionRepository: 연도별 CSV load/add/update/delete
└── screens/                          화면 위젯
    ├── home_screen.dart              메인: 월 선택 + 월별 요약 + 거래 목록 + FAB
    └── transaction_form_screen.dart  거래 추가/수정/삭제 폼
```
> `widgets/` 디렉토리는 계획상 존재하나 아직 없음. 재사용 위젯은 현재 각 화면 파일 내 private 위젯
> (`_MonthSelector`, `_SummaryBar`, `_TransactionTile`, `_DateField`)으로 둔다.

## 데이터 저장 (런타임)
앱 문서 디렉토리 하위 `money_data/`:
```
money_data/
├── transactions/<year>.csv    연도별 거래. 첫 줄은 헤더
├── categories.json            카테고리 목록(없으면 기본값으로 자동 생성)
└── settings.json              (현재 미사용, 후속용)
```
- **CSV 컬럼**: `id,date,type,amount,categoryId,memo`
- **거래 id**: `yyyyMMdd-NNN` (같은 날짜 안에서 001부터 순번). 저장소가 생성
- **date**: `yyyy-MM-dd` (날짜 단위, 시각 미사용)
- **type**: `income` 또는 `expense`
- **amount**: 정수(원)

## 계층 / 데이터 흐름
```
main.dart
  └─ AppPaths.create()            앱 문서 디렉토리 탐색 + money_data 디렉토리 생성
  └─ CategoryRepository(paths)    ┐ 저장소를 생성해
  └─ TransactionRepository(paths) ┘ HomeScreen에 주입(DI)
        └─ HomeScreen             저장소를 읽어 화면 구성, FAB/탭으로
              └─ TransactionFormScreen 폼에서 add/update/delete 후 pop(true)
        └─ pop(true) 받으면 HomeScreen 이 _load()로 목록 재조회
```
- **모델 ↔ 파일 변환은 모델이 책임**: `Transaction.fromCells/toCells`, `Category.fromJson/toJson`
- **파일 I/O는 저장소가 책임**: 화면은 저장소 메서드만 호출, 파일을 직접 만지지 않음
- 상태 관리 라이브러리 없음 — `StatefulWidget` + `setState`로 충분

### 주요 동작 규칙
- **수정 시 연도 변경**: 같은 연도면 id 유지 `update`. 연도가 바뀌면 기존 연도에서 `delete` 후 새 연도에 새 id로 `add` (`transaction_form_screen.dart:118` 분기)
- **목록 정렬**: 최신 날짜 우선, 동일 날짜는 id 역순 (`home_screen.dart` `_monthTransactions`)
- **카테고리 정렬**: type → sortOrder 순. sortOrder는 10 단위 간격(사이 삽입 용이)
- **월 이동**: 연도가 바뀔 때만 재조회(연 단위로 거래를 캐시)

## 테스트 (`test/`)
모델·저장소·유틸 단위 테스트. 실행: `flutter test`
- `models_test.dart`, `category_repository_test.dart`, `csv_test.dart`,
  `transaction_repository_test.dart`, `format_test.dart`
- 저장소 테스트는 `AppPaths.forRoot(임시 디렉토리)`로 격리

## 자주 쓰는 명령
```bash
flutter test       # 단위 테스트
flutter analyze    # 정적 분석 (커밋 전 0건 유지)
flutter run        # 앱 실행
```
