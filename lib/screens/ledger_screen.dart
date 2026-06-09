import 'package:flutter/material.dart';

import '../data/ledger_repository.dart';
import '../models/ledger.dart';
import 'dialogs.dart';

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
    final result = await showNewLedgerPrompt(context);
    if (result == null || result.name.trim().isEmpty) return;
    await widget.ledgers.add(result.name, password: result.password);
    await _load();
  }

  Future<void> _renameLedger(Ledger ledger) async {
    final name = await showTextPrompt(
      context,
      title: '장부 이름 수정',
      label: '장부 이름',
      initial: ledger.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await widget.ledgers.rename(ledger.id, name);
    await _load();
  }

  Future<void> _deleteLedger(Ledger ledger) async {
    if (_all.length <= 1) {
      _toast('마지막 장부는 삭제할 수 없습니다.');
      return;
    }
    // 잠긴 장부는 비밀번호를 알아야 삭제할 수 있다.
    if (ledger.hasPassword) {
      final input = await showPasswordPrompt(
        context,
        title: '${ledger.name} 삭제',
        message: '삭제하려면 이 장부의 비밀번호를 입력하세요.',
      );
      if (input == null) return;
      if (!widget.ledgers.verify(ledger, input)) {
        _toast('비밀번호가 올바르지 않습니다.');
        return;
      }
    }
    if (!mounted) return;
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
                        leading: Icon(
                          ledger.hasPassword
                              ? Icons.lock_outline
                              : Icons.book_outlined,
                        ),
                        title: Text(ledger.name),
                        subtitle:
                            ledger.hasPassword ? const Text('비밀번호 잠김') : null,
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
