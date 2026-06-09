# 빌드 가이드 (Android)

money 앱(Flutter) Android 빌드 레퍼런스. 빠른 실행은 `/build` 슬래시 커맨드 사용.

## 빌드 명령

| 목적 | 명령 | 산출물 |
|---|---|---|
| **release 단일 APK** (기본·테스트 설치) | `flutter build apk --release` | `build/app/outputs/apk/release/app-release.apk` |
| debug APK | `flutter build apk --debug` | `build/app/outputs/apk/debug/app-debug.apk` |
| ABI 분할 APK (용량↓) | `flutter build apk --release --split-per-abi` | `build/app/outputs/apk/release/app-{abi}-release.apk` |
| 스토어용 App Bundle | `flutter build appbundle --release` | `build/app/outputs/bundle/release/app-release.aab` |

> 모든 명령은 프로젝트 루트 `/Users/rtics/Projects/money` 에서 실행.

기기 설치(연결된 디바이스):
```bash
flutter install --release
# 또는
adb install -r build/app/outputs/apk/release/app-release.apk
```

## 서명(signing) 현황

- `android/app/build.gradle.kts` 의 release 빌드 타입이 **debug 키로 서명**하도록 설정됨:
  ```kotlin
  buildTypes {
      release {
          signingConfig = signingConfigs.getByName("debug")
      }
  }
  ```
- 본인 기기 설치·테스트에는 문제 없음.
- **스토어(Play) 배포 시에만** 별도 작업 필요: 릴리즈 키스토어 생성 →
  `android/key.properties` + `signingConfigs { release { ... } }` 추가 → release 빌드가 그것을 쓰도록 변경.

## 환경 정보 (확인 시점 기준)

| 항목 | 값 |
|---|---|
| Flutter | 3.44.1 (stable) |
| Dart | 3.12.1 |
| Android Gradle Plugin | 9.0.1 |
| Gradle wrapper | 9.1.0 |
| Kotlin | 2.3.20 |
| Java | 17 (필수 — source/target/jvmTarget 모두 17) |
| applicationId | `com.rtics.money` |
| version | 1.0.0+1 (versionName 1.0.0 / versionCode 1, `pubspec.yaml` 관리) |
| minSdk / targetSdk / compileSdk | 24 / 36 / 36 |
| 빌드 변형(flavor) | 없음 (debug/release 기본 타입만) |
| Flutter SDK 경로 | `/opt/homebrew/share/flutter` |
| Android SDK 경로 | `~/Library/Android/sdk` |

버전을 올리려면 `pubspec.yaml` 의 `version: 1.0.0+1` 을 수정 (앞=versionName, `+`뒤=versionCode).

## 네이티브 의존성

NDK용 C/C++ 코드 없음. Android 관련 플러그인은 모두 플랫폼 채널 또는 순수 Dart:
- `path_provider` — 문서 디렉토리 경로 (플랫폼 채널)
- `file_picker` — 네이티브 파일 선택 UI (플랫폼 채널)
- `archive` — 순수 Dart (zip 압축/해제)

## 트러블슈팅

- **첫 빌드가 오래 걸림**: Gradle 의존성 최초 다운로드 때문. 정상이며 이후 빌드는 빠름. 빌드 명령 타임아웃을 넉넉히(수 분) 설정.
- **Java 버전 오류**: JDK 17 필요. `flutter doctor -v` 로 사용 중인 JDK 확인.
- **SDK 경로/라이선스 문제**: `flutter doctor` → 부족분 안내대로 처리 (`flutter doctor --android-licenses`).
- **빌드 캐시 꼬임**: `flutter clean` 후 재빌드.
