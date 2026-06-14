import 'package:flutter_test/flutter_test.dart';
import 'package:money/models/sms_config.dart';

void main() {
  group('accepts', () {
    test('화이트리스트가 비면 본문 조건 없이 통과', () {
      const cfg = SmsLedgerConfig(enabled: true);
      expect(cfg.accepts('1588', '아무 문자'), isTrue);
    });

    test('화이트리스트 중 하나라도 포함되면 통과, 없으면 거부', () {
      const cfg = SmsLedgerConfig(whitelist: ['현대카드 the Red 승인']);
      expect(cfg.accepts('1577', '현대카드 the Red 승인\n13,200원'), isTrue);
      expect(cfg.accepts('1577', '신한카드 승인\n13,200원'), isFalse);
    });

    test('블랙리스트가 포함되면 화이트리스트와 무관하게 거부', () {
      const cfg = SmsLedgerConfig(
        whitelist: ['승인'],
        blacklist: ['해외'],
      );
      expect(cfg.accepts('1577', '현대카드 승인 해외 13,200원'), isFalse);
      expect(cfg.accepts('1577', '현대카드 승인 13,200원'), isTrue);
    });

    test('발신자 필터가 있으면 발신자에 포함되어야 통과', () {
      const cfg = SmsLedgerConfig(senderFilters: ['1577']);
      expect(cfg.accepts('15771234', '승인'), isTrue);
      expect(cfg.accepts('0212345678', '승인'), isFalse);
    });

    test('빈 항목/공백은 무시한다', () {
      const cfg = SmsLedgerConfig(whitelist: ['', '   ']);
      expect(cfg.accepts('1577', '아무거나'), isTrue);
    });
  });

  test('fromJson/toJson 왕복', () {
    const cfg = SmsLedgerConfig(
      enabled: true,
      whitelist: ['a', 'b'],
      blacklist: ['c'],
      senderFilters: ['1577'],
    );
    final back = SmsLedgerConfig.fromJson(cfg.toJson());
    expect(back.enabled, true);
    expect(back.whitelist, ['a', 'b']);
    expect(back.blacklist, ['c']);
    expect(back.senderFilters, ['1577']);
  });

  test('빈 json은 기본값(비활성, 빈 필터)', () {
    final cfg = SmsLedgerConfig.fromJson(const {});
    expect(cfg.enabled, false);
    expect(cfg.whitelist, isEmpty);
  });
}
