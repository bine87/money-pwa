import 'package:flutter/material.dart';

import '../data/ledger_repository.dart';
import '../models/ledger.dart';

/// 장부 관리 화면.
///
/// 여러 장부("생활비", "용돈" 등)를 추가·이름수정·삭제한다.
/// 장부를 삭제하면 그 장부의 거래·카테고리도 함께 사라진다(되돌릴 수 없음).
/// 마지막 한 개 장부는 삭제할 수 없다.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key, required this.ledgers});

  final LedgerRepository ledgers;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  List<Ledger> _all = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await widget.ledgers.load();
    if (!mounted) return;
    setState(() {
      _all = all;
      _loading = false;
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addLedger() async {
    final name = await _promptName(title: '새 장부', initial: '');
    if (name == null || name.trim().isEmpty) return;
    await widget.ledgers.add(name);
    await _load();
  }

  Future<void> _renameLedger(Ledger ledger) async {
    final name = await _promptName(title: '장부 이름 수정', initial: ledger.name);
    if (name == null || name.trim().isEmpty) return;
    await widget.ledgers.rename(ledger.id, name);
    await _load();
  }

  Future<void> _deleteLedger(Ledger ledger) async {
    if (_all.length <= 1) {
      _toast('마지막 장부는 삭제할 수 없습니다.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('장부를 삭제할까요?'),
        content: Text(
          '"${ledger.name}" 장부와 그 안의 모든 거래·카테고리가 삭제됩니다.\n'
          '이 작업은 되돌릴 수 없습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await widget.ledgers.delete(ledger.id);
    if (!ok) {
      _toast('마지막 장부는 삭제할 수 없습니다.');
      return;
    }
    await _load();
  }

  /// 장부 이름 입력 다이얼로그. null=취소.
  Future<String?> _promptName({required String title, required String initial}) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: '장부 이름'),
          onSubmitted: (_) => Navigator.pop(ctx, controller.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('저장'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('장부 관리'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _addLedger,
            icon: const Icon(Icons.add),
            tooltip: '새 장부',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ListView(
                  children: [
                    for (final ledger in _all)
                      ListTile(
                        leading: const Icon(Icons.book_outlined),
                        title: Text(ledger.name),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit_outlined),
                              tooltip: '이름 수정',
                              onPressed: () => _renameLedger(ledger),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: '삭제',
                              onPressed: _all.length <= 1
                                  ? null
                                  : () => _deleteLedger(ledger),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
