# Money App — 프로젝트 구조

가계부(개인 수입/지출 기록) Flutter 앱. 서버/DB 없이 **로컬 파일(CSV + JSON)**로만 동작한다.
한 앱에서 여러 **장부**(예: "생활비 가계부", "용돈 가계부")를 나눠 관리한다.
이 문서는 코드 구조의 단일 참조점이다. 작업 전 이 문서로 전체 그림을 잡는다.

> **작업 시 주의** (Plan 규칙)
> - 서버/백엔드/로그인/회원가입/실시간 동기화/SQLite **금지**. 저장은 로컬 CSV+JSON만.
> - 내부 데이터·코드·CSV 컬럼은 **영어**, UI 텍스트는 **한글**.
> - 과도한 추상화 금지. 작은 파일, 읽기 쉬운 코드, 패키지 최소화(추가 시 이유 명시).
> - 기능 단위 자동 커밋(`feat:`/`fix:` 형식).

## 기술 스택
- **Flutter** (Material 3), Dart SDK `^3.12.1`
- 의존성: `path_provider`(앱 문서 디렉토리 경로), `cupertino_icons`,
  `archive`(백업 zip 압축/해제 — 순수 Dart, 네이티브 의존 없음),
  `file_picker`(백업 zip 저장/선택),
  `google_sign_in_all_platforms`(Drive 백업용 OAuth — Windows/Linux까지 단일
  인터페이스로 커버하려 불가피한 커뮤니티 패키지. 모바일/웹/macOS는 내부적으로
  공식 google_sign_in v7 사용),
  `http`(Drive REST v3 직접 호출 + 인증 http.Client 타입 — `googleapis` 미사용).
  dev: `flutter_lints`
- CSV 파싱/직렬화, 천단위 포맷은 **외부 패키지 없이 수동 구현**(`intl`·csv 패키지 미사용)

## 디렉토리 구조 (`lib/`)
```
lib/
├── main.dart                         앱 진입점. AppPaths 초기화 → 저장소 생성 → MoneyApp 실행
├── format.dart                       금액 천단위/「원」 포맷 헬퍼 + ThousandsInputFormatter(금액 입력 콤마)
├── models/                           순수 데이터 모델 (Flutter 의존 없음)
│   ├── transaction.dart              Transaction: CSV 한 행과 1:1, 날짜 파싱/직렬화 포함
│   ├── category.dart                 Category: categories.json 한 항목과 1:1. parentId로 2단계 트리
│   ├── ledger.dart                   Ledger: ledgers.json 한 항목과 1:1 (id·name·sortOrder)
│   ├── search_query.dart             SearchQuery: 검색 조건(항목·메모 부분일치/금액 범위, AND·OR, 기간). matches/range
│   └── sms_config.dart               SmsLedgerConfig: 장부별 SMS 자동 등록 설정(enabled·white/black·발신자필터) + accepts() 판정
├── data/                             파일 경로 + 저장소(repository) 계층
│   ├── app_paths.dart                AppPaths: money_data/ 경로 헬퍼. ledgerId로 장부별 데이터 경로(forLedger). root는 항상 money_data
│   ├── csv.dart                      Csv: RFC4180 encode/decode 유틸 (정적 메서드)
│   ├── secret.dart                   Secret: 장부 비밀번호 XOR 난독화(하드코딩 키) obfuscate/deobfuscate
│   ├── default_categories.dart       기본 2단계 카테고리 트리 + type별 "미분류" 헬퍼
│   ├── ledger_repository.dart        LedgerRepository: ledgers.json load/save/add(password)/rename/delete/reorder/verify, 활성 장부(settings.json), 옛 레이아웃 마이그레이션(ensureInitialized)
│   ├── category_repository.dart      CategoryRepository: categories.json load/save/loadByType (트리순 정렬)
│   ├── transaction_repository.dart   TransactionRepository: 연도별 CSV load/add/update/delete, years/replaceCategory/balanceUntil/loadRange(검색용 구간 조회)
│   ├── backup_service.dart           BackupService: money_data 전체(=모든 장부) zip 묶기/복원(선택적 AES-256 암호화), 복원 전 safety_backup
│   ├── google_drive_config.dart      GoogleDriveConfig: Drive 백업용 OAuth 설정(플랫폼별 clientId/secret, drive.file 스코프, 백업 폴더명). 콘솔 값으로 채움
│   ├── google_drive_service.dart     GoogleDriveService: 로그인(google_sign_in_all_platforms) + Drive REST 직접 호출로 백업 zip 업로드/목록/다운로드(폴더 "Money 백업")
│   ├── sms_bridge.dart               SmsBridge: MethodChannel(com.rtics.money/sms) 래퍼. hasPermission/requestPermission(RECEIVE_SMS)/drainPending. Android 외엔 no-op
│   ├── sms_config_repository.dart    SmsConfigRepository: sms_config.json(장부별 SMS 설정) load/save. root 하위라 백업 포함
│   └── sms_ingest_service.dart       SmsIngestService: drain→파싱→enabled·필터 통과 장부에 거래 add. 등록 건수 반환
├── sms/
│   └── card_sms_parser.dart          CardSmsParser: 카드 승인 SMS→금액(누적 제외)·날짜(MM/DD)·가맹점 추출(순수 함수)
└── screens/                          화면 위젯
    ├── home_screen.dart              메인: 활성 장부의 월별 요약 + 거래 목록 + FAB. AppBar 제목 탭 → 장부 선택(드래그로 순서 변경)/관리 메뉴. 본문 좌우 슬라이드로 이전/다음 장부 전환(애니메이션 없음, swipeEnabled 장부만 순환). 잠긴 장부면 잠금 화면. 검색/카테고리 관리/백업 진입
    ├── search_screen.dart            검색: 활성 장부에서 항목·금액(범위)·메모를 AND/OR로, 기간(이번달/최근1년/전체) 안에서 찾아 목록 표시(탭→수정)
    ├── ledger_screen.dart            장부 관리: 추가(AppBar +). 행별 [슬라이드 포함 체크박스·문자설정(Android)·⋮메뉴]. ⋮메뉴에 이름수정·비밀번호·삭제를 모음(마지막 한 개 보호, 잠긴 장부는 비번 확인, 삭제는 "삭제" 입력 확인). promptNewLedger 공용 다이얼로그(이름+비번)
    ├── category_screen.dart          카테고리 관리: 대분류/소분류 추가·이름수정·삭제 (활성 장부 범위)
    ├── sms_settings_screen.dart      장부별 문자 자동 등록 설정(켬/끔·white/black·발신자필터). Android에서만 ledger_screen에 노출
    ├── transaction_form_screen.dart  거래 추가/수정/삭제 폼 (카테고리는 단일 필드 → 시트에서 대분류→소분류 선택)
    └── backup_screen.dart            백업: ① 로컬 zip(file_picker로 저장 위치 선택/zip 골라 복원, 폴백) ② Google Drive 직접 연동(로그인→Drive에 백업/Drive에서 불러오기). 복원 시 pop(true) → 홈 재초기화(_initLedgers)
```
> `widgets/` 디렉토리는 계획상 존재하나 아직 없음. 재사용 위젯은 현재 각 화면 파일 내 private 위젯
> (`_MonthSelector`, `_SummaryBar`, `_DateHeader`, `_TransactionTile`, `_DateField`, `_CategoryField`, `_CategoryPicker`)으로 둔다.

## 카테고리 (2단계 트리)
- **대분류**(top-level): `parentId`가 빈 문자열. 예: 교통.
- **소분류**(child): `parentId`가 대분류 id를 가리킴. 예: 교통 > 택시.
- **거래가 가리키는 카테고리**: 소분류가 있으면 소분류 id, 대분류가 leaf(자식 없음)면 대분류 id.
- **미분류**: type별 보호 카테고리(`uncategorized_expense`/`uncategorized_income`). 삭제 불가.
  사용 중인 카테고리를 삭제하면 그 거래(대분류 삭제 시 하위 소분류 포함)는 같은 type의 미분류로
  `TransactionRepository.replaceCategory`로 일괄 변경된다.
- **정렬**: `_sorted`가 type → 대분류 sortOrder → (대분류 바로 뒤 그 소분류 sortOrder순)으로 둔다.
  따라서 `.where(isTopLevel)` / `.where(parentId == x)`가 각각 sortOrder 오름차순을 그대로 돌려준다.
- **하위호환**: `parentId`는 후속 필드라 옛 categories.json엔 없을 수 있음 → 없으면 대분류로 간주.

## 장부 (다중 가계부)
- 한 앱에서 여러 장부를 나눠 쓴다. 각 장부는 독립된 거래·카테고리를 가진다.
- **장부 목록**: `ledgers.json` (id·name·sortOrder). **활성 장부 id**: `settings.json`의 `activeLedgerId`.
- **데이터 위치**: 장부별 데이터는 `ledgers/<id>/` 아래에 둔다. `AppPaths.forLedger(id)`가
  그 경로를 가리키는 새 AppPaths를 만든다. `root`는 ledgerId와 무관하게 항상 `money_data`라,
  **백업 한 번에 모든 장부가 함께 담기고** 복원도 전체가 한 번에 이뤄진다.
- **하위호환/마이그레이션**: 옛 단일 장부 레이아웃(`money_data/transactions`, `categories.json`)은
  `LedgerRepository.ensureInitialized()`가 첫 실행/복원 직후 기본 장부(`ledgers/default/`)로 옮긴다.
  옛 형식 백업을 복원해도 같은 경로로 마이그레이션되므로 안전하다.
- **활성 장부 전환**: HomeScreen이 활성 장부 id로 `CategoryRepository`/`TransactionRepository`를
  새로 만들어 붙인다. 전환·복원·장부 관리 후엔 `_initLedgers()`로 안전하게 재구성한다
  (활성 장부가 삭제됐을 수 있음 → 없으면 첫 장부로 대체).
- **시작 장부**: 앱이 완전히 새로 켜질 때(initState)는 마지막 활성 장부가 아니라 **맨 위(정렬 첫째)
  장부**로 연다(`_initLedgers(resetToFirst: true)`). 백그라운드→포그라운드 복귀는 initState를
  다시 타지 않으므로 영향이 없다. 세션 중 장부 전환은 그대로 `setActive`로 기록된다.
- **장부 순서 변경**: 장부 선택 시트(`_openLedgerMenu`)에서 항목을 드래그(드래그 핸들)해 순서를
  바꾼다. `LedgerRepository.reorder(orderedIds)`가 sortOrder를 10 단위로 재할당해 저장한다.
  새 장부 추가는 시트가 아니라 "장부 관리…"(LedgerScreen)에서만 한다.
- **장부 슬라이드 전환**: 메인 화면 본문을 좌우로 밀면 이전/다음 장부로 즉시 전환된다
  (애니메이션 없음, 선택 모드에선 비활성). `swipeEnabled=true`인 장부만 순환하며 끝에서
  반대편으로 돈다. 장부별 `swipeEnabled`는 장부 관리 화면의 행별 체크박스로 켜고 끄고,
  `LedgerRepository.setSwipeEnabled`가 ledgers.json에 저장한다(후속 필드 → 옛 파일은 true).
- 장부 삭제는 그 데이터 폴더째 지운다(되돌릴 수 없음). 마지막 한 개 장부는 삭제 불가.
  실수 삭제를 막기 위해 전체 초기화처럼 "삭제"를 직접 입력해야 확정된다(showTypeToConfirmPrompt).
- **장부 비밀번호(잠금)**: 장부 생성 시 비밀번호를 넣을 수 있다(비우면 잠금 없음).
  - 저장: `Ledger.password`에 **XOR 난독화 후 base64**(`Secret`, 하드코딩 키)로 둔다.
    평문을 그대로 들고 있지 않을 뿐 **강한 암호화가 아니다** — 진짜 보호는 백업 zip의 AES-256.
  - 검증: `LedgerRepository.verify(ledger, plain)`. 비번 없는 장부는 항상 통과.
  - 열기 게이트: HomeScreen이 잠긴 장부로 전환하거나 앱 시작 시 활성 장부가 잠겨 있으면
    데이터를 읽지 않고 잠금 화면(`_buildLocked`)을 띄운다. 비번이 맞아야 `_locked=false`로 풀고 로드.
    잠긴 동안 FAB·카테고리 관리는 비활성(백업은 전체 대상이라 허용). 보호 장부는 삭제 시에도 비번 확인.
  - 생성 UI는 `promptNewLedger`(ledger_screen.dart의 공용 다이얼로그)로 이름+비번을 함께 받는다.

## 데이터 저장 (런타임)
앱 문서 디렉토리 하위 `money_data/`:
```
money_data/
├── ledgers/
│   └── <ledgerId>/
│       ├── transactions/<year>.csv    연도별 거래. 첫 줄은 헤더
│       └── categories.json            카테고리 목록(없으면 기본값으로 자동 생성)
├── ledgers.json                       장부 목록(id·name·sortOrder·password[XOR 난독화]·swipeEnabled)
└── settings.json                      activeLedgerId 등
```
- **복원 전 안전백업**은 `money_data/` 바깥, 형제 디렉토리 `money_safety_backups/`에
  `safety_backup_yyyyMMdd_HHmmss.zip`로 쌓인다(data 폴더를 비워도 지워지지 않도록 root 밖에 둠).
  안전백업은 비밀번호와 무관하게 항상 평문 zip이다.
  최대 `BackupService.maxSafetyBackups`(현재 10)개까지만 보관하고, 초과분은 오래된 것부터 자동 삭제한다.
- **백업 암호화(선택)**: 백업 화면에서 비밀번호를 입력하면 내보낼 zip만 AES-256으로
  암호화한다(비우면 평문). 복원 시 `restoreFromBytes`는 data를 비우기 **전에** 모든 항목을
  메모리로 복호화 검증하므로, 비밀번호가 틀리면 현재 데이터를 건드리지 않고
  `FormatException`을 던진다(화면은 비밀번호 재입력으로 분기).
- **백업 전송 경로(2가지, 사용자가 선택)**: ① **로컬 zip** — file_picker로 저장 위치 선택/zip
  선택 복원(폴백·오프라인). ② **Google Drive 직접 연동** — OAuth(`drive.file`, 비제한 스코프)로
  로그인 후 내 드라이브의 **보이는 폴더 "Money 백업"**에 zip을 직접 업로드/목록/다운로드한다.
  zip 묶기·복원·안전백업·암호화 로직은 둘이 공유하고(`BackupService`), 클라우드 전송만
  `GoogleDriveService`가 `http`로 Drive REST를 직접 호출해 처리한다(`googleapis` 미사용).
  OAuth 클라이언트 값은 `google_drive_config.dart`에 플랫폼별로 채운다(콘솔 준비 절차는
  `docs/plan/googleDriveAuth.md`). 본 데이터 저장은 그대로 로컬이며 Drive는 백업 전용 예외.
- **CSV 컬럼**: `id,date,type,amount,categoryId,memo,item`
  (`item`은 후속 컬럼 — 옛 6컬럼 파일은 `item`을 빈 값으로 읽어 하위호환)
- **거래 id**: `yyyyMMdd-NNN` (같은 날짜 안에서 001부터 순번). 저장소가 생성
- **date**: `yyyy-MM-dd` (날짜 단위, 시각 미사용)
- **type**: `income` 또는 `expense`
- **amount**: 정수(원)

## 문자 자동 등록 (Android 전용)
카드 승인 문자를 받아 가계부에 자동 등록한다. **iOS/데스크톱에선 전부 비활성**(`Platform.isAndroid` 가드).
**RECEIVE_SMS + SMS_RECEIVED 브로드캐스트**로 수신 SMS 원본을 직접 받는다(알림 접근 방식은
업데이트 후 서비스 재바인딩이 끊기는 등 신뢰성 문제로 폐기 — 자세한 비교는 커밋 `9bc0b05`/그 복귀 커밋 참고).
SMS 권한을 쓰면 Play Protect가 사이드로딩을 경고할 수 있으나, 직접 설치는 대체로 통과한다.
- **네이티브(capture만)**: `AndroidManifest.xml`에 `SmsReceiver`(RECEIVE_SMS 권한, BROADCAST_SMS로 보호된 리시버) 등록.
  `SmsReceiver.kt`가 `getMessagesFromIntent`로 멀티파트를 발신자 기준 이어붙여 원문 `{sender(발신번호),body,ts}`를
  SharedPreferences 큐(`money_sms_queue`)에 쌓는다(ts+body 중복 제거, 최근 500건 cap, 매니페스트 리시버라 앱이 꺼져 있거나 업데이트돼도 동작).
  `MainActivity.kt`가 MethodChannel `com.rtics.money/sms`로 `hasPermission`/`requestPermission`(런타임 권한 다이얼로그)/`drainPending`(큐 반환+비움)을 노출. 파싱·등록은 전부 Dart.
- **처리 시점**: 앱 실행/포그라운드 복귀 시 `HomeScreen`(WidgetsBindingObserver)이 `SmsIngestService.processPending()` 호출 →
  drain→`CardSmsParser`로 초안화→`enabled`이고 `SmsLedgerConfig.accepts(sender,body)`를 통과하는 **모든** 장부에 `TransactionRepository(forLedger).add`. 등록 건수>0이면 스낵바 안내.
- **설정**: 장부별 `sms_config.json`(root 하위 → 백업 포함). 거래는 지출·미분류로 등록. drain-후-clear라 처리 중 크래시 시 유실 가능(허용).

## 계층 / 데이터 흐름
```
main.dart
  └─ AppPaths.create()            앱 문서 디렉토리 탐색 + money_data 루트 생성
  └─ LedgerRepository(paths)      ┐ 장부 저장소/백업 서비스를 생성해
  └─ BackupService(paths)         ┘ HomeScreen에 주입(DI). (paths도 함께 넘김)
        └─ HomeScreen             _initLedgers(): 장부 초기화/마이그레이션 후
              │                   활성 장부의 Category/TransactionRepository를 만들어 붙임
              │                   (paths.forLedger(id)). AppBar 제목 탭 → 장부 전환/관리
              └─ TransactionFormScreen 폼에서 add/update/delete 후 pop(true)
              └─ CategoryScreen        활성 장부의 카테고리 관리
              └─ LedgerScreen          장부 추가/이름수정/삭제 → 돌아오면 _initLedgers()
              └─ BackupScreen          백업/복원. 복원 성공 시 pop(true) → _initLedgers()
        └─ pop(true) 받으면 HomeScreen 이 _load()(또는 _initLedgers())로 재조회
```
- **모델 ↔ 파일 변환은 모델이 책임**: `Transaction.fromCells/toCells`, `Category.fromJson/toJson`
- **파일 I/O는 저장소가 책임**: 화면은 저장소 메서드만 호출, 파일을 직접 만지지 않음
- 상태 관리 라이브러리 없음 — `StatefulWidget` + `setState`로 충분

### 주요 동작 규칙
- **수정 시 연도 변경**: 같은 연도면 id 유지 `update`. 연도가 바뀌면 기존 연도에서 `delete` 후 새 연도에 새 id로 `add` (`transaction_form_screen.dart:118` 분기)
- **목록 정렬**: 최신 날짜 우선, 동일 날짜는 id 역순 (`home_screen.dart` `_monthTransactions`)
- **카테고리 정렬**: type → sortOrder 순. sortOrder는 10 단위 간격(사이 삽입 용이)
- **월 이동**: 목록·잔액 모두 연도가 바뀔 때만 디스크를 읽는다(연 단위 캐시). 같은 연도 안의 달 이동은
  디스크 접근 없이 메모리로만 계산한다.
- **잔액**: 요약 바의 세 번째 값. 이번 달 수입/지출과 달리, 전 연도를 통틀어 **표시 중인 달 말일까지**의
  누적(수입−지출)이다. 과거 연도에 거래를 더하면 그 이후 모든 달의 잔액에 함께 반영된다.
  - **계산 분리(성능)**: `잔액 = 앞선 연도 합계 + 올해 그 달까지의 합`. 앞선 연도 합계는 연도가 바뀔 때
    `balanceUntil(작년 12/31)`로 한 번만 읽어 `_priorYearsBalance`에 캐시하고, 올해분은 이미 캐시된
    `_yearTransactions`에서 월만 비교해 더한다(`_sumThroughMonth`). 따라서 달을 넘겨도 전 파일 재파싱이
    없고, 데이터가 10~20년치로 쌓여도 달 이동 비용은 그 해 거래 수에만 비례한다.

## 테스트 (`test/`)
모델·저장소·유틸 단위 테스트. 실행: `flutter test`
- `models_test.dart`, `category_repository_test.dart`, `csv_test.dart`,
  `transaction_repository_test.dart`, `format_test.dart`, `backup_service_test.dart`,
  `ledger_repository_test.dart`(장부 생성/마이그레이션/추가/삭제/활성/비번 verify),
  `secret_test.dart`(XOR 난독화 왕복),
  `search_query_test.dart`(필드 매칭/AND·OR/기간 구간), `transaction_repository_test.dart`의 loadRange 케이스
- 저장소 테스트는 `AppPaths.forRoot(임시 디렉토리)`로 격리

## 자주 쓰는 명령
```bash
flutter test       # 단위 테스트
flutter analyze    # 정적 분석 (커밋 전 0건 유지)
flutter run        # 앱 실행
```
