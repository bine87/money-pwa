import 'package:flutter/material.dart';

import '../data/sms_bridge.dart';
import '../data/sms_config_repository.dart';
import '../models/ledger.dart';
import '../models/sms_config.dart';

/// 처음 SMS 자동 등록을 켤 때 화이트리스트에 미리 채워두는 기준 문구(현대카드).
const String _defaultWhitelistEntry = '현대카드 the Red 승인';

/// 한 장부의 SMS 자동 등록 설정 화면(Android 전용).
///
/// 수신 on/off, 본문 화이트/블랙리스트, 발신번호 필터를 편집한다. 켤 때
/// RECEIVE_SMS 권한이 없으면 요청한다. 저장은 장부별로 [SmsConfigRepository]에 한다.
class SmsSettingsScreen extends StatefulWidget {
  const SmsSettingsScreen({
    super.key,
    required this.ledger,
    required this.config,
    required this.bridge,
  });

  final Ledger ledger;
  final SmsConfigRepository config;
  final SmsBridge bridge;

  @override
  State<SmsSettingsScreen> createState() => _SmsSettingsScreenState();
}

class _SmsSettingsScreenState extends State<SmsSettingsScreen> {
  bool _loading = true;
  bool _enabled = false;
  final _whitelist = TextEditingController();
  final _blacklist = TextEditingController();
  final _senders = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _whitelist.dispose();
    _blacklist.dispose();
    _senders.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final cfg = await widget.config.configFor(widget.ledger.id);
    if (!mounted) return;
    setState(() {
      _enabled = cfg.enabled;
      _whitelist.text = cfg.whitelist.join('\n');
      _blacklist.text = cfg.blacklist.join('\n');
      _senders.text = cfg.senderFilters.join('\n');
      _loading = false;
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 줄바꿈으로 구분된 입력을 비지 않은 항목 리스트로 만든다.
  List<String> _lines(TextEditingController c) => c.text
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  /// 스위치를 켤 때: 권한 확인/요청 + 화이트리스트가 비어 있으면 기본값 채움.
  Future<void> _onToggle(bool value) async {
    if (value) {
      final granted = await widget.bridge.hasPermission() ||
          await widget.bridge.requestPermission();
      if (!mounted) return;
      if (!granted) {
        _toast('문자 수신 권한이 없어 자동 등록을 켤 수 없습니다.');
        return;
      }
      if (_whitelist.text.trim().isEmpty) {
        _whitelist.text = _defaultWhitelistEntry;
      }
    }
    setState(() => _enabled = value);
  }

  Future<void> _save() async {
    final cfg = SmsLedgerConfig(
      enabled: _enabled,
      whitelist: _lines(_whitelist),
      blacklist: _lines(_blacklist),
      senderFilters: _lines(_senders),
    );
    await widget.config.save(widget.ledger.id, cfg);
    if (!mounted) return;
    _toast('저장했습니다.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.ledger.name} 문자 자동 등록'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _save,
            icon: const Icon(Icons.check),
            tooltip: '저장',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('이 장부에 문자 자동 등록'),
                      subtitle: const Text(
                        '카드 승인 문자를 받으면 앱을 열 때 자동으로 거래에 추가합니다.',
                      ),
                      value: _enabled,
                      onChanged: _onToggle,
                    ),
                    const SizedBox(height: 8),
                    _field(
                      label: '화이트리스트 (본문 포함)',
                      helper: '한 줄에 하나. 이 중 하나라도 본문에 있으면 등록합니다. '
                          '비우면 본문 조건 없음.',
                      controller: _whitelist,
                    ),
                    _field(
                      label: '블랙리스트 (본문 포함 시 제외)',
                      helper: '한 줄에 하나. 이 중 하나라도 본문에 있으면 등록하지 않습니다.',
                      controller: _blacklist,
                    ),
                    _field(
                      label: '발신번호/발신자 필터',
                      helper: '한 줄에 하나. 발신자에 이 중 하나가 포함되어야 등록합니다. '
                          '비우면 발신자 조건 없음.',
                      controller: _senders,
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _field({
    required String label,
    required String helper,
    required TextEditingController controller,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: TextField(
        controller: controller,
        minLines: 2,
        maxLines: 5,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
          alignLabelWithHint: true,
        ),
      ),
    );
  }
}
