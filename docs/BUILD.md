# 빌드 가이드 (Android)

money 앱(Flutter) Android 빌드 레퍼런스. 빠른 실행은 `/build` 슬래시 커맨드 사용.

> **`all`/`exe` 전체 빌드 시 push는 Claude가 직접 수행한다.** 버전 커밋 → `git push origin HEAD`
> → 태그 push(CI 트리거)까지 사용자 확인 없이 진행한다. (auto 권한 모드가 기본 브랜치 push를
> 막으면, 사용자가 명시적으로 위임했음을 근거로 그대로 진행한다.)

## 빌드 명령

| 목적 | 명령 | 산출물 |
|---|---|---|
| **release 단일 APK** (기본·테스트 설치) | `flutter build apk --release` | `build/app/outputs/apk/release/app-release.apk` |
| debug APK | `flutter build apk --debug` | `build/app/outputs/apk/debug/app-debug.apk` |
| ABI 분할 APK (용량↓) | `flutter build apk --release --split-per-abi` | `build/app/outputs/apk/release/app-{abi}-release.apk` |
| 스토어용 App Bundle | `flutter build appbundle --release` | `build/app/outputs/bundle/release/app-release.aab` |

> 모든 명령은 프로젝트 루트 `/Users/rtics/Projects/money` 에서 실행.

> **결과물 이름**: Flutter는 APK를 항상 `app-release.apk` 로 내보낸다(gradle 출력명을 덮어쓰므로
> AGP 설정으로 못 바꿈). `/build` 커맨드는 빌드 후 앱 이름으로 복사해 `money-v<버전>.apk` 를 남긴다.
> 예: `cp build/app/outputs/flutter-apk/app-release.apk build/app/outputs/flutter-apk/money-v1.1.1.apk`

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

## file_picker + AGP 9 Kotlin 빌드 이슈 (해결됨 — 건드리지 말 것)

증상: release/debug 빌드 시
`error: cannot find symbol ... com.mr.flutter.plugin.filepicker.FilePickerPlugin`.

원인: 이 프로젝트는 Flutter 3.44 기본값인 AGP 9.0.1을 쓰는데,
- `file_picker` 11.x 안드로이드 코드는 전부 Kotlin이지만, AGP≥9에서는 `kotlin-android`
  플러그인 적용을 **건너뛴다**(built-in Kotlin이 켜져 있다고 가정). → Kotlin 미컴파일.
- 반대로 `flutter_plugin_android_lifecycle`(file_picker의 전이 의존성)은 `kotlin-android`를
  **무조건** 적용 → `android.builtInKotlin=true`로 켜면 이쪽이 깨진다.
- 두 최신 플러그인이 정반대를 가정해, 전역 플래그 하나로는 둘 다 만족 불가.

해결 (적용 완료, 커밋됨):
1. `android/gradle.properties` → `android.builtInKotlin=false` 유지 (legacy KGP).
2. `android/build.gradle.kts` → `file_picker` 모듈에만 `org.jetbrains.kotlin.android`를
   재적용 + jvmTarget 17 정렬하는 `subprojects` 훅 추가.

> 빌드 로그에 `plugins that apply KGP: file_picker` **경고**가 남지만 정상 동작한다.
> file_picker가 상류에서 built-in Kotlin으로 마이그레이션하면 이 훅을 제거할 수 있다.
> 그때까지 위 두 파일의 설정을 되돌리지 말 것.

## 트러블슈팅

- **`cannot find symbol FilePickerPlugin`**: 위 "file_picker + AGP 9" 항목 참고. gradle 설정이 되돌려졌는지 확인.
- **첫 빌드가 오래 걸림**: Gradle 의존성 + NDK/CMake 최초 다운로드 때문. 정상이며 이후 빌드는 빠름(증분 ~40초). 빌드 명령 타임아웃을 넉넉히(수 분) 설정.
- **Java 버전 오류**: JDK 17 필요. `flutter doctor -v` 로 사용 중인 JDK 확인.
- **SDK 경로/라이선스 문제**: `flutter doctor` → 부족분 안내대로 처리 (`flutter doctor --android-licenses`).
- **빌드 캐시 꼬임**: `flutter clean` 후 재빌드.
