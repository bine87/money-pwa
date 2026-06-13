import 'dart:convert';

import 'package:google_sign_in_all_platforms/google_sign_in_all_platforms.dart';
import 'package:http/http.dart' as http;

import 'google_drive_config.dart';

/// Drive에 들어 있는 백업 파일 한 건(목록 표시·선택용).
typedef DriveBackup = ({String id, String name, String? modifiedTime});

/// 백업 zip을 사용자의 Google Drive에 올리고/내려받는 얇은 서비스.
///
/// 순수 zip 묶기/복원은 [BackupService]가 그대로 담당하고, 이 서비스는 클라우드
/// 전송(로그인 + Drive REST 호출)만 맡는다. `googleapis` 같은 무거운 패키지 대신
/// 인증된 http.Client로 Drive REST v3을 직접 호출한다(프로젝트의 수동 구현 철학).
///
/// 모든 파일은 `drive.file` 스코프로 만든 [GoogleDriveConfig.backupFolderName]
/// 폴더 안에 둔다.
class GoogleDriveService {
  GoogleDriveService()
      : _signIn = GoogleSignIn(
          params: GoogleSignInParams(
            clientId: GoogleDriveConfig.clientId,
            clientSecret: GoogleDriveConfig.clientSecret,
            scopes: GoogleDriveConfig.scopes,
          ),
        );

  final GoogleSignIn _signIn;

  /// 로그인 상태 캐시. signIn/silentSignIn 성공 시 채우고, signOut 시 비운다.
  GoogleSignInCredentials? _credentials;

  /// 백업 폴더 id 캐시(폴더 조회/생성을 매번 하지 않도록).
  String? _folderId;

  bool get isSignedIn => _credentials != null;

  /// 대화형 로그인(브라우저/시스템 동의). 성공하면 true.
  Future<bool> signIn() async {
    _credentials = await _signIn.signIn();
    return isSignedIn;
  }

  /// 저장된 토큰으로 조용히 로그인 시도(앱 시작 시). 실패해도 예외 없이 false.
  Future<bool> trySilentSignIn() async {
    try {
      _credentials = await _signIn.silentSignIn();
    } catch (_) {
      _credentials = null;
    }
    return isSignedIn;
  }

  /// 로그아웃하고 저장된 토큰·캐시를 비운다.
  Future<void> signOut() async {
    await _signIn.signOut();
    _credentials = null;
    _folderId = null;
  }

  /// 로그인 계정 이메일(상태 표시용). 실패하면 null.
  Future<String?> accountEmail() async {
    final client = await _client();
    final res = await client.get(
      Uri.https('www.googleapis.com', '/drive/v3/about', {
        'fields': 'user(emailAddress,displayName)',
      }),
    );
    if (res.statusCode != 200) return null;
    return (jsonDecode(res.body)['user'] as Map?)?['emailAddress'] as String?;
  }

  /// 백업 zip 바이트를 [fileName]으로 백업 폴더에 multipart 업로드한다.
  Future<void> uploadBackup(List<int> bytes, String fileName) async {
    final client = await _client();
    final folderId = await _findOrCreateFolder(client);

    const boundary = 'money_backup_boundary';
    final metadata = jsonEncode({
      'name': fileName,
      'parents': [folderId],
    });
    final body = <int>[
      ...utf8.encode('--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '$metadata\r\n'
          '--$boundary\r\n'
          'Content-Type: application/zip\r\n\r\n'),
      ...bytes,
      ...utf8.encode('\r\n--$boundary--\r\n'),
    ];

    final res = await client.post(
      Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
        'uploadType': 'multipart',
        'fields': 'id,name',
      }),
      headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
      body: body,
    );
    _ensureOk(res, '업로드');
  }

  /// 백업 폴더 안의 파일을 수정시간 내림차순으로 나열한다.
  Future<List<DriveBackup>> listBackups() async {
    final client = await _client();
    final folderId = await _findOrCreateFolder(client);
    final res = await client.get(
      Uri.https('www.googleapis.com', '/drive/v3/files', {
        'q': "'$folderId' in parents and trashed=false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'spaces': 'drive',
      }),
    );
    _ensureOk(res, '목록 조회');
    final files = (jsonDecode(res.body)['files'] as List?) ?? const [];
    return [
      for (final f in files.cast<Map<String, dynamic>>())
        (
          id: f['id'] as String,
          name: f['name'] as String,
          modifiedTime: f['modifiedTime'] as String?,
        ),
    ];
  }

  /// 파일 id의 zip 바이트를 내려받는다.
  Future<List<int>> downloadBackup(String id) async {
    final client = await _client();
    final res = await client.get(
      Uri.https('www.googleapis.com', '/drive/v3/files/$id', {'alt': 'media'}),
    );
    _ensureOk(res, '다운로드');
    return res.bodyBytes;
  }

  /// 백업 폴더를 찾고 없으면 만든다(id 캐시).
  Future<String> _findOrCreateFolder(http.Client client) async {
    final cached = _folderId;
    if (cached != null) return cached;

    final query = "name='${GoogleDriveConfig.backupFolderName}' "
        "and mimeType='application/vnd.google-apps.folder' and trashed=false";
    final listRes = await client.get(
      Uri.https('www.googleapis.com', '/drive/v3/files', {
        'q': query,
        'fields': 'files(id,name)',
        'spaces': 'drive',
      }),
    );
    _ensureOk(listRes, '폴더 조회');
    final files = (jsonDecode(listRes.body)['files'] as List?) ?? const [];
    if (files.isNotEmpty) {
      return _folderId = (files.first as Map)['id'] as String;
    }

    final createRes = await client.post(
      Uri.https('www.googleapis.com', '/drive/v3/files', {'fields': 'id'}),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': GoogleDriveConfig.backupFolderName,
        'mimeType': 'application/vnd.google-apps.folder',
      }),
    );
    _ensureOk(createRes, '폴더 생성');
    return _folderId = jsonDecode(createRes.body)['id'] as String;
  }

  /// 자동 토큰 갱신이 붙은 인증 http.Client. 로그인되어 있지 않으면 예외.
  Future<http.Client> _client() async {
    final client = await _signIn.authenticatedClient;
    if (client == null) {
      throw StateError('Google Drive에 로그인되어 있지 않습니다.');
    }
    return client;
  }

  /// 2xx가 아니면 단계명과 함께 예외를 던진다.
  void _ensureOk(http.Response res, String action) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw Exception('Drive $action 실패 (${res.statusCode})');
  }
}
