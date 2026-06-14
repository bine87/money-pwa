import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';

import 'app_paths.dart';

/// money_data 폴더 전체를 zip으로 묶고/풀어 백업·복원하는 서비스.
///
/// - **백업**: [paths].root 아래 모든 파일을 상대 경로 그대로 zip에 담는다.
/// - **복원**: 복원 전 현재 data를 safety_backup zip으로 로컬에 남기고,
///   기존 data를 비운 뒤 zip 내용으로 교체한다.
///
/// 외부 서비스(Google Drive 등)와 무관한 순수 파일/압축 로직만 담는다.
/// "어디에 저장할지 / 어디서 가져올지"는 호출하는 화면이 정한다.
class BackupService {
  BackupService(this.paths);

  final AppPaths paths;

  /// `money_backup_yyyyMMdd_HHmmss.zip` 형식의 백업 파일명.
  static String backupFileName(DateTime now) =>
      'money_backup_${_stamp(now)}.zip';

  /// `safety_backup_yyyyMMdd_HHmmss.zip` 형식의 복원 전 안전백업 파일명.
  static String safetyFileName(DateTime now) =>
      'safety_backup_${_stamp(now)}.zip';

  /// 복원 전 안전백업 zip이 쌓이는 로컬 디렉토리(data 폴더 옆에 둔다).
  /// data 폴더를 비울 때 함께 지워지지 않도록 root 바깥에 둔다.
  Directory get safetyBackupDir =>
      Directory('${paths.root.parent.path}/money_safety_backups');

  /// 현재 data 폴더 전체를 zip 바이트로 묶는다(상대 경로 유지).
  ///
  /// [password]가 비어있지 않으면 AES-256으로 암호화한 zip을 만든다.
  /// (null이거나 빈 문자열이면 평문 zip.)
  ///
  /// zip 압축(+AES 암호화)은 CPU를 오래 점유해 메인 아이소레이트에서 돌리면
  /// UI가 멈춘다(랙). 파일 읽기까지 묶어 백그라운드 아이소레이트에서 처리해
  /// UI 스레드를 비워 둔다. ([rootPath]/[pw]만 넘기므로 보낼 값이 가볍다.)
  Future<List<int>> packData({String? password}) {
    final pw = (password != null && password.isNotEmpty) ? password : null;
    final rootPath = paths.root.path;
    return Isolate.run(() => _packSync(rootPath, pw));
  }

  /// 백그라운드 아이소레이트에서 도는 동기 압축 본체. 인스턴스 상태(this)를
  /// 건드리지 않게 static으로 두고 sendable한 값만 인자로 받는다.
  static List<int> _packSync(String rootPath, String? pw) {
    final archive = Archive();
    for (final entity
        in Directory(rootPath).listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final bytes = entity.readAsBytesSync();
      // 데이터가 수백 KB 수준이라 압축 이득이 작다. store(무압축)로 두어
      // Deflate CPU 비용을 없앤다. (복원 측은 zip 표준대로 자동 인식한다.)
      archive.addFile(
        ArchiveFile(_relative(rootPath, entity.path), bytes.length, bytes)
          ..compression = CompressionType.none,
      );
    }
    return ZipEncoder(password: pw).encode(archive);
  }

  /// 암호화된 백업을 비밀번호 없이/틀린 비밀번호로 열려고 할 때 던지는 예외.
  /// 호출 측이 "비밀번호 다시 입력" UI로 분기할 수 있게 별도 타입으로 둔다.
  static const wrongPasswordMessage =
      '백업을 열 수 없습니다. 비밀번호가 올바르지 않거나 파일이 손상되었습니다.';

  /// zip 바이트를 받아 data 폴더를 교체 복원한다.
  ///
  /// 순서:
  /// 1. zip을 디코드하고, **data를 건드리기 전에** 모든 항목을 미리 복호화/추출해
  ///    유효성을 확인한다. 비밀번호가 틀리거나 깨진 zip이면 여기서 중단하므로
  ///    현재 데이터는 그대로 보존된다.
  /// 2. 현재 data를 [safetyFileName] zip으로 로컬 백업한다.
  /// 3. data 폴더를 비우고 미리 추출해 둔 내용으로 채운다.
  ///
  /// [password]가 비어있지 않으면 암호화된 zip으로 보고 복호화한다.
  /// 만든 안전백업 파일을 돌려준다(호출 측에서 경로를 안내할 수 있게).
  Future<File> restoreFromBytes(
    List<int> zipBytes,
    DateTime now, {
    String? password,
  }) async {
    final pw = (password != null && password.isNotEmpty) ? password : null;
    // 복호화/압축해제도 CPU 부담이 커 백그라운드 아이소레이트에서 미리 추출한다.
    // data를 건드리기 전에 끝나므로, 비번 오류/깨진 zip이면 예외만 올라오고
    // 현재 데이터는 그대로 보존된다(아래 safety/clear로 진입하지 않는다).
    final entries = await Isolate.run(() => _extractSync(zipBytes, pw));
    final safety = await _writeSafetyBackup(now);
    await _clearRoot();
    for (final entry in entries) {
      final out = File('${paths.root.path}/${entry.name}');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(entry.bytes);
    }
    await paths.ensureDirectories();
    return safety;
  }

  /// 백그라운드 아이소레이트에서 zip을 복호화/압축해제해 (이름, 바이트) 목록으로
  /// 추출한다. 깨진/빈 zip이나 비번 오류면 [FormatException]을 던진다(이 예외는
  /// sendable이라 호출 측까지 그대로 전달돼 "비밀번호 다시 입력" 분기가 동작한다).
  static List<({String name, List<int> bytes})> _extractSync(
    List<int> zipBytes,
    String? pw,
  ) {
    final archive = ZipDecoder().decodeBytes(zipBytes, password: pw);
    // 깨진/빈 zip이면 중단한다(decodeBytes는 깨진 입력에도 throw하지 않고 빈
    // archive를 돌려줄 수 있다).
    if (archive.files.where((f) => f.isFile).isEmpty) {
      throw const FormatException('유효한 백업 zip이 아닙니다.');
    }
    // 암호화 zip은 readBytes 시점에 복호화가 일어난다. 비밀번호가 틀리면 여기서
    // 던지고, data는 아직 손대지 않은 상태로 남는다.
    final entries = <({String name, List<int> bytes})>[];
    try {
      for (final entry in archive) {
        if (!entry.isFile) continue;
        entries.add((name: entry.name, bytes: entry.readBytes() ?? const []));
      }
    } catch (_) {
      throw const FormatException(wrongPasswordMessage);
    }
    return entries;
  }

  /// 보관할 안전백업 최대 개수. 초과하면 오래된 것부터 자동 삭제한다.
  static const maxSafetyBackups = 10;

  /// 현재 data를 안전백업 zip으로 [safetyBackupDir]에 쓰고 그 파일을 돌려준다.
  /// 쓰고 난 뒤 [maxSafetyBackups]개를 초과한 오래된 백업을 정리한다.
  Future<File> _writeSafetyBackup(DateTime now) async {
    final bytes = await packData();
    if (!await safetyBackupDir.exists()) {
      await safetyBackupDir.create(recursive: true);
    }
    final file = File('${safetyBackupDir.path}/${safetyFileName(now)}');
    await file.writeAsBytes(bytes);
    await _pruneSafetyBackups();
    return file;
  }

  /// 안전백업이 [maxSafetyBackups]개를 넘으면 오래된 것부터 지운다.
  ///
  /// 파일명이 `safety_backup_yyyyMMdd_HHmmss.zip` 형식이라 이름 오름차순 =
  /// 시간 오름차순. 앞쪽(오래된 것)부터 초과분을 삭제한다.
  Future<void> _pruneSafetyBackups() async {
    final backups = <File>[];
    await for (final entity in safetyBackupDir.list()) {
      if (entity is File &&
          entity.uri.pathSegments.last.startsWith('safety_backup_') &&
          entity.path.endsWith('.zip')) {
        backups.add(entity);
      }
    }
    if (backups.length <= maxSafetyBackups) return;
    backups.sort((a, b) => a.path.compareTo(b.path));
    final removeCount = backups.length - maxSafetyBackups;
    for (final old in backups.take(removeCount)) {
      await old.delete();
    }
  }

  /// root 디렉토리 안의 내용만 모두 지운다(디렉토리 자체는 유지).
  Future<void> _clearRoot() async {
    await for (final entity in paths.root.list()) {
      await entity.delete(recursive: true);
    }
  }

  /// root 기준 상대 경로를 zip 표준 구분자(`/`)로 돌려준다.
  static String _relative(String root, String full) {
    var rel = full.substring(root.length);
    if (rel.startsWith('/') || rel.startsWith('\\')) rel = rel.substring(1);
    return rel.replaceAll('\\', '/');
  }

  /// `yyyyMMdd_HHmmss` 타임스탬프.
  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }
}
