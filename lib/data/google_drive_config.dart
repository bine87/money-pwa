import 'package:flutter/foundation.dart';

/// Google Drive(백업 전용) OAuth 설정.
///
/// 본 데이터 저장은 그대로 로컬이고, Drive 연동은 백업 zip을 사용자의 드라이브에
/// 직접 올리고/내려받기 위한 **선택 기능**이다.
///
/// 스코프는 비제한(non-sensitive) `drive.file` 하나만 쓴다. "앱이 만든 파일만"
/// 접근하므로, 백업 폴더/파일은 사용자 드라이브에 보이면서도 Google 앱 검증
/// 부담이 작다.
///
/// google_sign_in은 플랫폼마다 OAuth 클라이언트 타입이 달라, 같은 프로젝트
/// (번호 79192458819) 안에 플랫폼별 클라이언트를 만들어 아래 칸을 채워야 한다.
/// 받은 ID `79192458819-4qds7kpecmfovru4bjmb4dcsgp9oeue0.apps.googleusercontent.com`
/// 는 어떤 타입인지 콘솔에서 확인 후 해당 칸에 넣는다.
/// (자세한 콘솔 준비 절차는 docs/plan/googleDriveAuth.md 참고)
class GoogleDriveConfig {
  GoogleDriveConfig._();

  /// Drive 연동 UI를 켤지 여부(마스터 스위치).
  ///
  /// 개인용이라 플랫폼별 OAuth 설정(콘솔 클라이언트·SHA-1 등)을 마치기 전까지는
  /// 백업 화면에서 Drive 섹션을 통째로 숨긴다(로컬 zip 백업/복원은 그대로 동작).
  /// 설정을 끝낸 뒤 `true`로 바꾸면 다시 나타난다.
  static const enabled = false;

  /// 공통 스코프 — 앱이 만든 파일만 접근하는 비제한 스코프.
  static const scopes = ['https://www.googleapis.com/auth/drive.file'];

  /// 백업 zip을 모아 둘 내 드라이브 폴더 이름(사용자에게 보임).
  static const backupFolderName = 'Money 백업';

  // ── 플랫폼별 OAuth 클라이언트 ───────────────────────────────────────────
  // TODO(사용자): Google Cloud Console에서 만든 실제 값으로 채운다.

  /// Web 클라이언트 ID. Web 빌드 및 Android의 serverClientId로 쓰인다.
  /// 받은 ID가 Web 클라이언트 타입이면 여기에 둔다.
  static const _webClientId =
      '79192458819-4qds7kpecmfovru4bjmb4dcsgp9oeue0.apps.googleusercontent.com';

  /// iOS 클라이언트 ID(번들 com.rtics.money). 콘솔에서 iOS 클라이언트 생성 후 채운다.
  /// reversed-client-id는 ios/Runner/Info.plist의 URL scheme에도 넣어야 한다.
  static const _iosClientId = '';

  /// 데스크톱(installed-app) 클라이언트 ID + secret. Windows/Linux/macOS에서 쓴다.
  /// 승인된 리디렉션 URI에 http://localhost(loopback)를 추가한다.
  /// 데스크톱 secret은 installed-app 특성상 "공개로 취급"되는 값이라 코드 포함이 표준 관행.
  static const _desktopClientId = '';
  static const _desktopClientSecret = '';

  /// 현재 플랫폼의 OAuth 클라이언트 ID.
  ///
  /// 웹에서도 컴파일되도록 `dart:io`의 `Platform` 대신 foundation의
  /// [defaultTargetPlatform]/[kIsWeb]으로 분기한다.
  static String get clientId {
    if (kIsWeb) return _webClientId;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _webClientId; // serverClientId(Web 클라ID)
      case TargetPlatform.iOS:
        return _iosClientId;
      default:
        return _desktopClientId; // macOS / Windows / Linux
    }
  }

  /// 데스크톱(installed-app)만 client secret이 필요하다. 그 외 플랫폼은 null.
  static String? get clientSecret {
    if (kIsWeb) return null;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        return null;
      default:
        return _desktopClientSecret;
    }
  }

  /// 설정이 채워져 있는지(미설정이면 UI에서 안내). clientId가 비어 있으면 미설정으로 본다.
  static bool get isConfigured => clientId.isNotEmpty;
}
