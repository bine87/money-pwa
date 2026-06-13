import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/backup_service.dart';
import '../data/google_drive_config.dart';
import '../data/google_drive_service.dart';
import 'dialogs.dart';

/// 백업 / 불러오기 화면.
///
/// 두 가지 경로를 제공하고 사용자가 골라 쓴다.
/// - **로컬 zip**: file_picker로 저장 위치를 고르거나 zip을 골라 복원(폴백/오프라인).
/// - **Google Drive**: OAuth 로그인 후 백업 폴더에 직접 올리고/내려받기.
///
/// 순수 zip 묶기/복원은 [BackupService]가, 클라우드 전송은 [GoogleDriveService]가
/// 맡는다. 복원이 성공하면 `Navigator.pop(true)`로 돌아가 호출 화면이 데이터를
/// 다시 읽도록 한다.
class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.service,
    required this.drive,
  });

  final BackupService service;
  final GoogleDriveService drive;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;

  /// Drive 로그인 상태와 표시용 계정 이메일.
  bool _signedIn = false;
  String? _accountEmail;

  @override
  void initState() {
    super.initState();
    // 저장된 토큰이 있으면 조용히 로그인 상태를 복구한다(연동이 켜지고 설정이
    // 채워진 경우만).
    if (GoogleDriveConfig.enabled && GoogleDriveConfig.isConfigured) {
      _trySilentSignIn();
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ── 로컬 zip ───────────────────────────────────────────────────────────

  /// 현재 data 폴더를 zip으로 묶어 사용자가 고른 위치에 저장한다.
  ///
  /// 비밀번호를 입력하면 백업 zip을 AES-256으로 암호화한다(비우면 평문).
  Future<void> _backup() async {
    final password = await showPasswordPrompt(
      context,
      title: '백업 비밀번호 (선택)',
      message: '비밀번호를 입력하면 백업 zip을 암호화합니다.\n'
          '비워 두면 암호화하지 않습니다. (비밀번호 분실 시 복구 불가)',
      confirmLabel: '백업',
    );
    if (password == null) {
      _toast('백업을 취소했습니다.');
      return;
    }

    setState(() => _busy = true);
    try {
      final data = Uint8List.fromList(
        await widget.service.packData(password: password),
      );
      final fileName = BackupService.backupFileName(DateTime.now());

      String? savedPath;
      if (Platform.isAndroid || Platform.isIOS) {
        // 모바일: file_picker가 bytes를 직접 써준다.
        savedPath = await FilePicker.saveFile(
          dialogTitle: '백업 저장',
          fileName: fileName,
          bytes: data,
        );
      } else {
        // 데스크톱: 경로만 받고 직접 쓴다.
        final path = await FilePicker.saveFile(
          dialogTitle: '백업 저장',
          fileName: fileName,
        );
        if (path != null) {
          await File(path).writeAsBytes(data);
          savedPath = path;
        }
      }

      if (savedPath == null) {
        _toast('백업을 취소했습니다.');
      } else {
        _toast('백업을 저장했습니다: $fileName');
      }
    } catch (e) {
      _toast('백업 실패: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 로컬 zip을 골라 복원한다. 복원 전 안내(현재 data 교체)를 확인받는다.
  Future<void> _restore() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: '백업 zip 선택',
      type: FileType.custom,
      allowedExtensions: const ['zip'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    await _restoreFromBytes(bytes, file.name);
  }

  // ── Google Drive ───────────────────────────────────────────────────────

  Future<void> _trySilentSignIn() async {
    final ok = await widget.drive.trySilentSignIn();
    if (!ok || !mounted) return;
    setState(() => _signedIn = true);
    _refreshAccountEmail();
  }

  Future<void> _refreshAccountEmail() async {
    try {
      final email = await widget.drive.accountEmail();
      if (mounted) setState(() => _accountEmail = email);
    } catch (_) {
      // 이메일 표시는 부가 정보라 실패해도 무시한다.
    }
  }

  Future<void> _driveSignIn() async {
    setState(() => _busy = true);
    try {
      final ok = await widget.drive.signIn();
      if (!mounted) return;
      setState(() => _signedIn = ok);
      if (ok) {
        _toast('Google Drive에 연결했습니다.');
        await _refreshAccountEmail();
      } else {
        _toast('연결을 취소했습니다.');
      }
    } catch (e) {
      _toast('연결 실패: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _driveSignOut() async {
    await widget.drive.signOut();
    if (!mounted) return;
    setState(() {
      _signedIn = false;
      _accountEmail = null;
    });
    _toast('연결을 해제했습니다.');
  }

  /// 현재 data를 zip으로 묶어 Drive 백업 폴더에 올린다(선택적 암호화).
  Future<void> _driveBackup() async {
    final password = await showPasswordPrompt(
      context,
      title: '백업 비밀번호 (선택)',
      message: '비밀번호를 입력하면 백업 zip을 암호화합니다.\n'
          '비워 두면 암호화하지 않습니다. (비밀번호 분실 시 복구 불가)',
      confirmLabel: 'Drive에 백업',
    );
    if (password == null) {
      _toast('백업을 취소했습니다.');
      return;
    }

    setState(() => _busy = true);
    try {
      final data = await widget.service.packData(password: password);
      final fileName = BackupService.backupFileName(DateTime.now());
      await widget.drive.uploadBackup(data, fileName);
      _toast('Drive에 백업했습니다: $fileName');
    } catch (e) {
      _toast('Drive 백업 실패: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Drive 백업 폴더의 목록을 받아 다이얼로그로 고른 뒤 내려받아 복원한다.
  Future<void> _driveRestore() async {
    setState(() => _busy = true);
    List<DriveBackup> backups;
    try {
      backups = await widget.drive.listBackups();
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _toast('목록 조회 실패: $e');
      return;
    }
    if (mounted) setState(() => _busy = false);
    if (!mounted) return;
    if (backups.isEmpty) {
      _toast('Drive에 백업이 없습니다.');
      return;
    }

    final chosen = await _pickBackup(backups);
    if (chosen == null) return;

    setState(() => _busy = true);
    List<int> bytes;
    try {
      bytes = await widget.drive.downloadBackup(chosen.id);
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _toast('다운로드 실패: $e');
      return;
    }
    if (mounted) setState(() => _busy = false);
    await _restoreFromBytes(bytes, chosen.name);
  }

  /// Drive 백업 목록에서 복원할 파일을 고르는 다이얼로그. null=취소.
  Future<DriveBackup?> _pickBackup(List<DriveBackup> backups) {
    return showDialog<DriveBackup>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Drive에서 불러올 백업 선택'),
        children: [
          for (final b in backups)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, b),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.description_outlined),
                title: Text(b.name),
                subtitle:
                    b.modifiedTime == null ? null : Text(b.modifiedTime!),
              ),
            ),
        ],
      ),
    );
  }

  // ── 공용 복원 흐름 ───────────────────────────────────────────────────────

  /// zip 바이트를 받아 복원한다. 교체 경고 + 비밀번호 재입력 루프를 거치며,
  /// 성공하면 안전백업을 안내하고 `pop(true)`로 호출 화면이 재로드하게 한다.
  /// 로컬 zip / Drive 다운로드가 모두 이 흐름을 공유한다.
  Future<void> _restoreFromBytes(List<int> bytes, String sourceName) async {
    if (!mounted) return;
    // 교체 경고 + 선택적 비밀번호. null이면 취소.
    String? password = await _confirmRestore(sourceName);
    if (password == null) return;

    while (true) {
      setState(() => _busy = true);
      try {
        final safety = await widget.service.restoreFromBytes(
          bytes,
          DateTime.now(),
          password: password,
        );
        _toast('복원 완료 (안전백업: ${safety.uri.pathSegments.last})');
        if (mounted) Navigator.pop(context, true); // 호출 화면이 데이터 재로드
        return;
      } on FormatException catch (e) {
        if (mounted) setState(() => _busy = false);
        if (e.message != BackupService.wrongPasswordMessage) {
          _toast('복원 실패: ${e.message}');
          return;
        }
        // 비밀번호가 틀렸거나 필요함 → 재입력 기회(파일은 그대로).
        if (!mounted) return;
        final retry = await showPasswordPrompt(
          context,
          title: '비밀번호 필요',
          message: '이 백업은 암호화되어 있거나 비밀번호가 올바르지 않습니다.\n'
              '백업 비밀번호를 입력해 주세요.',
          confirmLabel: '복원',
        );
        if (retry == null || retry.isEmpty) {
          _toast('복원을 취소했습니다.');
          return;
        }
        password = retry;
      } catch (e) {
        if (mounted) setState(() => _busy = false);
        _toast('복원 실패: $e');
        return;
      }
    }
  }

  /// 복원 확인 다이얼로그(교체 경고 + 선택적 비밀번호 입력).
  ///
  /// 반환값: `null`=취소, 그 외=입력한 비밀번호(빈 문자열이면 비암호화 백업).
  Future<String?> _confirmRestore(String fileName) {
    return showPasswordPrompt(
      context,
      title: '복원하시겠어요?',
      message: '현재 데이터를 "$fileName" 내용으로 교체합니다.\n'
          '복원 전 현재 데이터는 안전백업(safety_backup)으로 따로 저장됩니다.',
      label: '비밀번호 (암호화한 백업만)',
      helperText: '암호화하지 않은 백업이면 비워 두세요.',
      confirmLabel: '복원',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('백업 / 불러오기')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (GoogleDriveConfig.enabled) ...[
                _buildDriveSection(),
                const Divider(height: 32),
              ],
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('로컬 파일로 백업 / 복원'),
                subtitle: Text(
                  '백업: 현재 데이터를 zip으로 내보냅니다. 저장 위치로 '
                  'Google Drive 폴더를 고르면 클라우드에 보관됩니다. '
                  '비밀번호를 입력하면 zip을 암호화합니다.\n'
                  '불러오기: 백업 zip을 골라 복원합니다(복원 전 현재 데이터는 '
                  '자동으로 따로 보관).',
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy ? null : _backup,
                icon: const Icon(Icons.backup_outlined),
                label: const Text('백업 (zip 내보내기)'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _busy ? null : _restore,
                icon: const Icon(Icons.restore_outlined),
                label: const Text('불러오기 (zip 복원)'),
              ),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 상단 Google Drive 섹션. 설정 미완료/미로그인/로그인 상태에 따라 분기한다.
  Widget _buildDriveSection() {
    if (!GoogleDriveConfig.isConfigured) {
      return const ListTile(
        leading: Icon(Icons.cloud_off_outlined),
        title: Text('Google Drive (미설정)'),
        subtitle: Text(
          'Drive 연동을 쓰려면 OAuth 클라이언트 설정이 필요합니다. '
          'lib/data/google_drive_config.dart를 채워 주세요.',
        ),
      );
    }

    if (!_signedIn) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ListTile(
            leading: Icon(Icons.cloud_outlined),
            title: Text('Google Drive 연동'),
            subtitle: Text(
              '로그인하면 백업을 "${GoogleDriveConfig.backupFolderName}" 폴더에 '
              '직접 올리고 내려받을 수 있습니다.',
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _driveSignIn,
            icon: const Icon(Icons.login),
            label: const Text('Google Drive 연결'),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.cloud_done_outlined, color: Colors.teal),
          title: const Text('Google Drive 연결됨'),
          subtitle: Text(_accountEmail ?? '연결된 계정으로 백업합니다.'),
          trailing: TextButton(
            onPressed: _busy ? null : _driveSignOut,
            child: const Text('연결 해제'),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _busy ? null : _driveBackup,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: const Text('Drive에 백업'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _busy ? null : _driveRestore,
          icon: const Icon(Icons.cloud_download_outlined),
          label: const Text('Drive에서 불러오기'),
        ),
      ],
    );
  }
}
