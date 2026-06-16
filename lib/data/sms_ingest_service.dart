import '../format.dart';
import '../sms/card_sms_parser.dart';
import 'app_paths.dart';
import 'ledger_repository.dart';
import 'sms_bridge.dart';
import 'sms_config_repository.dart';
import 'transaction_repository.dart';

/// 네이티브 큐에 쌓인 수신 SMS를 파싱해 장부에 자동 등록하는 오케스트레이터.
///
/// 앱 실행/포그라운드 복귀 시 [processPending]을 부른다. 흐름:
/// 1. 큐를 비워(drain) 원시 SMS 목록을 얻는다.
/// 2. 장부 목록 + 장부별 SMS 설정을 읽는다.
/// 3. 각 SMS를 카드 파서로 거래 초안화한다(실패는 건너뜀).
/// 4. `enabled`이고 필터를 통과하는 **모든** 장부에 거래를 등록한다.
class SmsIngestService {
  SmsIngestService({
    required this.paths,
    required this.ledgers,
    required this.config,
    required this.bridge,
  });

  final AppPaths paths;
  final LedgerRepository ledgers;
  final SmsConfigRepository config;
  final SmsBridge bridge;

  /// 쌓인 SMS를 처리하고 **등록된 거래별 안내 문구 목록**을 돌려준다(없으면 빈 리스트).
  /// 한 SMS가 여러 장부에 등록되면 장부 수만큼 문구가 생긴다.
  Future<List<String>> processPending() async {
    final pending = await bridge.drainPending();
    if (pending.isEmpty) return const [];

    final configs = await config.loadAll();
    // enabled인 장부만 추려 매칭 대상으로 둔다.
    final ledgerList = await ledgers.load();
    final targets = [
      for (final l in ledgerList)
        if (configs[l.id]?.enabled == true)
          (id: l.id, name: l.name, cfg: configs[l.id]!),
    ];
    if (targets.isEmpty) return const [];

    final messages = <String>[];
    for (final sms in pending) {
      final parsed = CardSmsParser.parse(sms.body, sms.receivedAt);
      if (parsed == null) continue;
      final draft = parsed.toDraft();
      for (final t in targets) {
        if (!t.cfg.accepts(sms.sender, sms.body)) continue;
        final ledgerPaths = paths.forLedger(t.id);
        await ledgerPaths.ensureDirectories();
        await TransactionRepository(ledgerPaths).add(draft);
        messages.add(_summary(t.name, parsed));
      }
    }
    return messages;
  }

  /// 등록된 거래 한 건을 알림용 문구로 만든다.
  /// 예) "생활비 가계부\n6/13 버거킹성복역 13,200원"
  static String _summary(String ledgerName, ParsedSms p) {
    final item = p.item.isEmpty ? '' : ' ${p.item}';
    return '$ledgerName\n${p.date.month}/${p.date.day}$item ${formatAmount(p.amount)}';
  }
}
