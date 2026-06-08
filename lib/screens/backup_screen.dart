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
  Future<void> _backup() async {
    setState(() => _busy = true);
    try {
      final data = Uint8List.fromList(await widget.service.packData());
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('복원하시겠어요?'),
        content: Text(
          '현재 데이터를 "${file.name}" 내용으로 교체합니다.\n'
          '복원 전 현재 데이터는 안전백업(safety_backup)으로 따로 저장됩니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('복원'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      final bytes = file.bytes ?? await File(file.path!).readAsBytes();
      final safety = await widget.service.restoreFromBytes(
        bytes,
        DateTime.now(),
      );
      _toast('복원 완료 (안전백업: ${safety.uri.pathSegments.last})');
      if (mounted) Navigator.pop(context, true); // 호출 화면이 데이터 재로드
    } catch (e) {
      _toast('복원 실패: $e');
      if (mounted) setState(() => _busy = false);
    }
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
                  'Google Drive 폴더를 고르면 클라우드에 보관됩니다.\n'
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
