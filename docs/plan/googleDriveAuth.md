# 백업/복구용 Google Drive 연동

## Context
현재 백업은 `BackupService`가 `money_data/`를 zip으로 묶고, `backup_screen.dart`가
`file_picker`로 저장 위치(예: 동기화된 Google Drive 폴더)를 고르는 방식이다.
사용자는 앱이 **Drive에 직접 연결**(OAuth 로그인 후 업로드/목록/다운로드)되길 원한다.
제공된 OAuth 클라이언트 ID: `79192458819-4qds7kpecmfovru4bjmb4dcsgp9oeue0.apps.googleusercontent.com`
(프로젝트 번호 `79192458819`).
기존 file_picker와 구글 자동 연동 기능은 유저가 선택해 사용할 수 있어야 한다.

**결정 사항(사용자 확인됨)**
- 대상 플랫폼: Android / iOS / macOS / PC(Windows·Linux) 전부.
- 저장 위치: 내 드라이브에 **보이는 폴더** → 스코프 `drive.file`, 폴더명 `Money 백업`.

`drive.file`는 "앱이 만든 파일만" 접근하는 비제한(non-sensitive) 스코프라 폴더/백업이
사용자 Drive에 보이면서도 Google 앱 검증(verification) 부담이 작다.

## 아키텍처 제약 반영
ARCHITECTURE.md: "패키지 최소화", "과도한 추상화 금지", "로컬 저장". Drive 연동은 백업 전용
예외(앱 본 데이터는 그대로 로컬). 무거운 `googleapis` 패키지 대신 인증 http 클라이언트로
Drive REST를 **직접 호출**해 프로젝트의 수동 구현 철학을 따른다.

## 사전 준비 (사용자가 Google Cloud Console에서 — 코드 외 작업)
google_sign_in은 플랫폼마다 OAuth 클라이언트 타입이 달라, 같은 프로젝트(79192458819) 안에
플랫폼별 클라이언트를 만들어야 한다. 받은 ID 하나로는 전 플랫폼이 안 된다.
- **Web 클라이언트**: Android의 `serverClientId` 및 Web 빌드용.
- **Android 클라이언트**: 패키지 `com.rtics.money` + 디버그/릴리스 SHA-1 지문.
- **iOS 클라이언트**: 번들 `com.rtics.money` → iOS clientId + reversed-client-id.
- **Desktop 클라이언트(데스크톱 앱 타입)**: client ID + client secret. 승인된 리디렉션 URI에
  `http://localhost`(loopback) 추가. Windows/Linux/(macOS 데스크톱)에서 사용.
- **OAuth 동의 화면**: `drive.file` 스코프 추가, 미검증 동안 테스트 사용자에 본인 계정 등록.

이 값들을 `lib/data/google_drive_config.dart`에 플랫폼별로 채운다(아래). 받은 ID는 어떤
타입인지 사용자가 확인 후 해당 칸에 넣는다. 데스크톱 secret은 installed-app 특성상 "공개로
취급"되는 값이라 코드 포함이 표준 관행이다.

## 변경 사항

### 1. 의존성 (`pubspec.yaml`)
- 추가: `google_sign_in_all_platforms`(전 플랫폼 OAuth 단일 인터페이스 — Windows/Linux를
  위해 불가피; 모바일/웹/macOS는 내부적으로 공식 `google_sign_in` v7 사용),
  `http`(Drive REST 호출 + 인증 클라이언트 타입).
- 이유 주석을 dependencies에 명시(프로젝트 관례).

### 2. 설정 파일 `lib/data/google_drive_config.dart` (신규)
- `Platform`/`kIsWeb`로 분기해 플랫폼별 clientId / clientSecret(데스크톱만) 반환.
- 공통 스코프: `['https://www.googleapis.com/auth/drive.file']`.
- 백업 폴더명 상수 `Money 백업`.

### 3. 서비스 `lib/data/google_drive_service.dart` (신규)
`BackupService`(순수 zip)는 그대로 두고, 클라우드 전송만 담당하는 얇은 서비스.
- `GoogleSignIn`(google_sign_in_all_platforms) 보관, `signIn()` / `signOut()` /
  `trySilentSignIn()` / 로그인 상태 노출.
- `authenticatedClient`(자동 토큰 갱신 http.Client)로 Drive REST 직접 호출:
  - `_findOrCreateFolder()`: `q=name='Money 백업' and mimeType='...folder' and trashed=false`
    조회 → 없으면 폴더 생성(POST files). id 캐시.
  - `uploadBackup(bytes, fileName)`: multipart 업로드
    (`POST /upload/drive/v3/files?uploadType=multipart`, parents=[folderId]).
  - `listBackups()`: `q=parents in folderId and trashed=false`,
    `fields=files(id,name,modifiedTime)`, `orderBy=modifiedTime desc` → 목록 반환.
  - `downloadBackup(id)`: `GET /drive/v3/files/{id}?alt=media` → bytes.
- 모델 없이 작은 record/Map 사용(과도한 추상화 금지).

### 4. 진입점 배선 (`lib/main.dart`)
- `GoogleDriveService` 생성해 `MoneyApp` → `HomeScreen` → `BackupScreen`로 주입
  (기존 `backup` 주입 패턴 그대로 추가).

### 5. UI (`lib/screens/backup_screen.dart`)
- 기존 로컬 zip 내보내기/불러오기는 유지(폴백).
- 상단에 **Google Drive 섹션** 추가:
  - 미로그인: "Google Drive 연결" 버튼 → `signIn()`. 로그인 계정/상태 표시 + "연결 해제".
  - 로그인 시: "Drive에 백업"(packData → uploadBackup), "Drive에서 불러오기"
    (listBackups → 목록 다이얼로그에서 선택 → downloadBackup → 기존 복원 확인 →
    `BackupService.restoreFromBytes` → `pop(true)`).
- 복원 흐름/안전백업/`pop(true)` 재로드는 기존 로직 재사용.

### 6. 네이티브 설정
- **iOS** `ios/Runner/Info.plist`: `CFBundleURLTypes`에 reversed iOS client ID URL scheme 추가.
- **macOS**: `Info.plist` 동일 URL scheme;
  `DebugProfile.entitlements`·`Release.entitlements`에 `com.apple.security.network.client`
  추가(Drive 아웃바운드), Release에도 `network.server`(loopback) 추가.
- **Android** `android/app/build.gradle.kts`: 필요 시 `minSdk` 상향(google_sign_in v7 요구
  버전 확인 후). google_sign_in v7은 Credential Manager 사용 — `serverClientId`(Web 클라ID)
  를 config에 둠. google-services.json은 drive.file/serverClientId 방식에선 불필요.
- **Windows/Linux**: 추가 네이티브 설정 없음(loopback + 기본 브라우저). config의 데스크톱
  clientId/secret만 필요.

### 7. 문서 (`docs/ARCHITECTURE.md`)
- 의존성 목록에 `google_sign_in_all_platforms`, `http` + 이유 추가.
- 디렉토리 구조에 `google_drive_service.dart`, `google_drive_config.dart` 추가.
- 백업 섹션에 "로컬 zip + Drive 직접 연동(drive.file, 보이는 폴더)" 명시.

## 검증
1. `flutter pub get` → `flutter analyze` (0건 유지).
2. `flutter test` — 기존 단위 테스트 통과 확인(`BackupService` 로직 불변).
   GoogleDriveService는 네트워크/플랫폼 의존이라 단위 테스트 제외(REST URL 조립 헬퍼만
   순수 함수로 빼면 선택적 테스트 가능).
3. 수동(플랫폼별, config 채운 뒤):
   - macOS/데스크톱: `flutter run -d macos` → 백업 화면 → "Google Drive 연결" → 브라우저
     동의 → "Drive에 백업" → Drive 웹에서 `Money 백업` 폴더에 zip 확인 →
     "Drive에서 불러오기" → 목록에서 선택 복원 → 홈 재로드 확인.
   - Android/iOS: 동일 흐름. iOS는 URL scheme 동의 리디렉션 확인.

## 리스크/주의
- `google_sign_in_all_platforms`는 커뮤니티 패키지(Windows/Linux 커버 위해 불가피). 공식
  대안은 없음. 모바일/웹/macOS 부분은 내부적으로 공식 google_sign_in.
- drive scope는 미검증 시 테스트 사용자에서만 동작. 외부 배포 전 Google 검증 필요할 수 있음
  (drive.file은 부담이 작은 편).
- 데스크톱 client secret 코드 포함은 installed-app 표준 관행(진짜 비밀 아님)이나, 공개 저장소
  push 시 사용자 인지 필요.
