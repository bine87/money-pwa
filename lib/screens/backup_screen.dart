import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/backup_service.dart';

/// 백업 / 불러오기 화면.
///
/// Phase 1: 로컬 파일로 zip 내보내기 / zip 가져와 복원.
/// (Phase 2에서 저장 위치만 Google Drive로 확장할 예정.)
///
/// 복원이 성공하면 `Navigator.pop(true)`로 돌아가 호출 화면이 데이터를
/// 다시 읽도록 한다.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, required this.service});

  final BackupService service;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 현재 data 폴더를 zip으로 묶어 사용자가 고른 위치에 저장한다.
  ///
  /// 비밀번호를 입력하면 백업 zip을 AES-256으로 암호화한다(비우면 평문).
  Future<void> _backup() async {
    final password = await _promptPassword(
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

  /// zip을 골라 복원한다. 복원 전 안내(현재 data 교체)를 확인받는다.
  ///
  /// 암호화된 백업이면 비밀번호를 받아 복호화한다. 비밀번호가 틀리면 현재
  /// 데이터를 건드리지 않고 재입력 기회를 준다.
  Future<void> _restore() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: '백업 zip 선택',
      type: FileType.custom,
      allowedExtensions: const ['zip'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    if (!mounted) return;

    // 교체 경고 + 선택적 비밀번호. null이면 취소.
    String? password = await _confirmRestore(file.name);
    if (password == null) return;

    final bytes = file.bytes ?? await File(file.path!).readAsBytes();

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
        final retry = await _promptPassword(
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
    final controller = TextEditingController();
    var obscure = true;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('복원하시겠어요?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '현재 데이터를 "$fileName" 내용으로 교체합니다.\n'
                '복원 전 현재 데이터는 안전백업(safety_backup)으로 따로 저장됩니다.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                obscureText: obscure,
                decoration: InputDecoration(
                  labelText: '비밀번호 (암호화한 백업만)',
                  helperText: '암호화하지 않은 백업이면 비워 두세요.',
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () => setLocal(() => obscure = !obscure),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('복원'),
            ),
          ],
        ),
      ),
    ).whenComplete(controller.dispose);
  }

  /// 비밀번호 입력 다이얼로그.
  ///
  /// 반환값: `null`=취소, 그 외=입력한 비밀번호(빈 문자열 가능).
  Future<String?> _promptPassword({
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    final controller = TextEditingController();
    var obscure = true;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                obscureText: obscure,
                autofocus: true,
                onSubmitted: (_) => Navigator.pop(ctx, controller.text),
                decoration: InputDecoration(
                  labelText: '비밀번호',
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () => setLocal(() => obscure = !obscure),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ),
    ).whenComplete(controller.dispose);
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
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('데이터 백업 / 복원'),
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
}
