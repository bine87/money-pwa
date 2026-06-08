import 'dart:io';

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
  Future<List<int>> packData() async {
    final archive = Archive();
    final rootPath = paths.root.path;
    await for (final entity in paths.root.list(recursive: true)) {
      if (entity is! File) continue;
      final bytes = await entity.readAsBytes();
      archive.addFile(
        ArchiveFile(_relative(rootPath, entity.path), bytes.length, bytes),
      );
    }
    return ZipEncoder().encode(archive);
  }

  /// zip 바이트를 받아 data 폴더를 교체 복원한다.
  ///
  /// 순서:
  /// 1. zip을 먼저 디코드해 유효성을 확인한다(깨진 zip이면 데이터를 건드리지 않음).
  /// 2. 현재 data를 [safetyFileName] zip으로 로컬 백업한다.
  /// 3. data 폴더를 비우고 zip 내용으로 채운다.
  ///
  /// 만든 안전백업 파일을 돌려준다(호출 측에서 경로를 안내할 수 있게).
  Future<File> restoreFromBytes(List<int> zipBytes, DateTime now) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    // 깨진/빈 zip이면 data를 비우기 전에 중단한다(decodeBytes는 깨진 입력에도
    // throw하지 않고 빈 archive를 돌려줄 수 있다).
    if (archive.files.where((f) => f.isFile).isEmpty) {
      throw const FormatException('유효한 백업 zip이 아닙니다.');
    }
    final safety = await _writeSafetyBackup(now);
    await _clearRoot();
    for (final entry in archive) {
      if (!entry.isFile) continue;
      final out = File('${paths.root.path}/${entry.name}');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(entry.readBytes() ?? const []);
    }
    await paths.ensureDirectories();
    return safety;
  }

  /// 현재 data를 안전백업 zip으로 [safetyBackupDir]에 쓰고 그 파일을 돌려준다.
  Future<File> _writeSafetyBackup(DateTime now) async {
    final bytes = await packData();
    if (!await safetyBackupDir.exists()) {
      await safetyBackupDir.create(recursive: true);
    }
    final file = File('${safetyBackupDir.path}/${safetyFileName(now)}');
    await file.writeAsBytes(bytes);
    return file;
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
