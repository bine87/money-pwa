import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/ledger_repository.dart';
import '../data/sms_bridge.dart';
import '../data/sms_config_repository.dart';
import '../models/ledger.dart';
import '../models/sms_config.dart';
import 'dialogs.dart';
import 'sms_settings_screen.dart';

/// 장부 관리 화면.
///
/// 여러 장부("생활비", "용돈" 등)를 추가·이름수정·삭제한다.
/// 장부를 삭제하면 그 장부의 거래·카테고리도 함께 사라진다(되돌릴 수 없음).
/// 마지막 한 개 장부는 삭제할 수 없다.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({
    super.key,
    required this.ledgers,
    required this.smsConfig,
    required this.smsBridge,
  });

  final LedgerRepository ledgers;
  final SmsConfigRepository smsConfig;
  final SmsBridge smsBridge;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  List<Ledger> _all = [];
  Map<String, SmsLedgerConfig> _smsConfigs = {};
  bool _loading = true;

  /// SMS 자동 등록은 네이티브 Android에서만 의미가 있다(웹/iOS 등은 SMS 접근 불가).
  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await widget.ledgers.load();
    // 문자 자동 등록이 켜진 장부는 목록에서 다른 아이콘으로 표시한다(Android만 의미).
    final configs = _isAndroid ? await widget.smsConfig.loadAll() : null;
    if (!mounted) return;
    setState(() {
      _all = all;
      if (configs != null) _smsConfigs = configs;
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

  /// 장부 비밀번호를 추가·변경·삭제(잠금 해제)한다.
  ///
  /// 이미 잠긴 장부면 현재 비밀번호를 먼저 확인하고, 새 비밀번호를 비워서
  /// 저장하면 잠금이 풀린다.
  Future<void> _changePassword(Ledger ledger) async {
    if (ledger.hasPassword) {
      final current = await showPasswordPrompt(
        context,
        title: '${ledger.name} 비밀번호 확인',
        message: '비밀번호를 변경하려면 현재 비밀번호를 입력하세요.',
      );
      if (current == null) return;
      if (!widget.ledgers.verify(ledger, current)) {
        _toast('비밀번호가 올바르지 않습니다.');
        return;
      }
    }
    if (!mounted) return;
    final next = await showPasswordPrompt(
      context,
      title: ledger.hasPassword
          ? '${ledger.name} 비밀번호 변경'
          : '${ledger.name} 비밀번호 설정',
      message: ledger.hasPassword
          ? '새 비밀번호를 입력하세요. 비워서 저장하면 잠금이 해제됩니다.'
          : '이 장부에 설정할 비밀번호를 입력하세요.',
      label: '새 비밀번호',
      helperText: '비워 두면 잠그지 않습니다.',
      confirmLabel: '저장',
    );
    if (next == null) return;
    await widget.ledgers.setPassword(ledger.id, next);
    if (!mounted) return;
    final String message;
    if (next.isEmpty) {
      message =
          ledger.hasPassword ? '비밀번호 잠금을 해제했습니다.' : '비밀번호를 설정하지 않았습니다.';
    } else {
      message = ledger.hasPassword ? '비밀번호를 변경했습니다.' : '비밀번호를 설정했습니다.';
    }
    _toast(message);
    await _load();
  }

  /// 이 장부를 메인 화면 좌우 슬라이드 순환에 포함할지 토글한다.
  Future<void> _setSwipeEnabled(Ledger ledger, bool enabled) async {
    await widget.ledgers.setSwipeEnabled(ledger.id, enabled);
    await _load();
  }

  /// 이 장부의 문자 자동 등록 설정 화면을 연다(Android 전용).
  Future<void> _openSmsSettings(Ledger ledger) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SmsSettingsScreen(
          ledger: ledger,
          config: widget.smsConfig,
          bridge: widget.smsBridge,
        ),
      ),
    );
    // 설정에서 자동 등록을 켜고/끄고 돌아왔을 수 있으니 아이콘을 새로 읽는다.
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
    // 실수 삭제를 막기 위해 "삭제"를 직접 입력해야 확정된다(전체 초기화와 동일).
    final confirmed = await showTypeToConfirmPrompt(
      context,
      title: '장부를 삭제할까요?',
      message: '"${ledger.name}" 장부와 그 안의 모든 거래·카테고리가 삭제됩니다.\n'
          '이 작업은 되돌릴 수 없습니다.\n\n'
          '계속하려면 아래에 "삭제"를 입력하세요.',
      confirmWord: '삭제',
      confirmLabel: '삭제',
    );
    if (confirmed != true) return;
    final ok = await widget.ledgers.delete(ledger.id);
    if (!ok) {
      _toast('마지막 장부는 삭제할 수 없습니다.');
      return;
    }
    await _load();
  }

  /// 모든 장부·거래·카테고리를 지우고 빈 기본 장부 하나만 남긴다.
  /// 되돌릴 수 없으므로 실행 전에 확인 팝업을 띄운다.
  Future<void> _resetAllData() async {
    final confirmed = await showTypeToConfirmPrompt(
      context,
      title: '전체 데이터를 초기화할까요?',
      message: '모든 장부와 그 안의 거래·카테고리가 전부 삭제되고\n'
          '빈 기본 가계부 하나만 남습니다.\n'
          '이 작업은 되돌릴 수 없습니다.\n\n'
          '계속하려면 아래에 "삭제"를 입력하세요.',
      confirmWord: '삭제',
      confirmLabel: '전체 삭제',
    );
    if (confirmed != true) return;
    setState(() => _loading = true);
    await widget.ledgers.resetAll();
    await _load();
    _toast('전체 데이터가 초기화되었습니다.');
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
                            // 좌우 슬라이드 전환 대상에 포함할지 체크.
                            Tooltip(
                              message: '좌우 슬라이드 전환에 포함',
                              child: Checkbox(
                                visualDensity: VisualDensity.compact,
                                value: ledger.swipeEnabled,
                                onChanged: (v) =>
                                    _setSwipeEnabled(ledger, v ?? false),
                              ),
                            ),
                            // 문자 자동 등록 설정은 Android에서만 의미가 있다.
                            // 자동 등록이 켜져 있으면 채운 아이콘 + 강조색으로 표시한다.
                            if (_isAndroid)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  _smsConfigs[ledger.id]?.enabled == true
                                      ? Icons.sms
                                      : Icons.sms_outlined,
                                  color: _smsConfigs[ledger.id]?.enabled == true
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                ),
                                tooltip: '문자 자동 등록 설정',
                                onPressed: () => _openSmsSettings(ledger),
                              ),
                            // 이름수정·비밀번호·삭제는 버튼이 많아 메뉴로 모았다.
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert),
                              tooltip: '장부 메뉴',
                              onSelected: (value) {
                                switch (value) {
                                  case 'rename':
                                    _renameLedger(ledger);
                                    break;
                                  case 'password':
                                    _changePassword(ledger);
                                    break;
                                  case 'delete':
                                    _deleteLedger(ledger);
                                    break;
                                }
                              },
                              itemBuilder: (context) => [
                                const PopupMenuItem<String>(
                                  value: 'rename',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    leading: Icon(Icons.edit_outlined),
                                    title: Text('이름 수정'),
                                  ),
                                ),
                                PopupMenuItem<String>(
                                  value: 'password',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    leading: Icon(
                                      ledger.hasPassword
                                          ? Icons.lock_reset
                                          : Icons.lock_outline,
                                    ),
                                    title: Text(
                                      ledger.hasPassword ? '비밀번호 변경' : '비밀번호 설정',
                                    ),
                                  ),
                                ),
                                PopupMenuItem<String>(
                                  value: 'delete',
                                  enabled: _all.length > 1,
                                  child: const ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    leading: Icon(Icons.delete_outline,
                                        color: Colors.red),
                                    title: Text('삭제',
                                        style: TextStyle(color: Colors.red)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 32),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: OutlinedButton.icon(
                        onPressed: _resetAllData,
                        icon: const Icon(Icons.delete_forever_outlined),
                        label: const Text('전체 데이터 초기화'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                          side: const BorderSide(color: Colors.red),
                          minimumSize: const Size.fromHeight(48),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Text(
                        '모든 장부와 거래·카테고리를 삭제하고 빈 기본 가계부만 남깁니다. '
                        '되돌릴 수 없습니다.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
