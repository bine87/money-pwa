import 'package:flutter_test/flutter_test.dart';
import 'package:money/sms/card_sms_parser.dart';

void main() {
  final received = DateTime(2026, 6, 13, 20, 8);

  const sample = '[Web발신]\n'
      '현대카드 the Red 승인\n'
      '박*주\n'
      '13,200원 일시불\n'
      '06/13 20:08\n'
      '버거킹성복역\n'
      '누적3,747,530원';

  test('현대카드 승인 문자에서 금액·날짜·가맹점을 뽑는다', () {
    final parsed = CardSmsParser.parse(sample, received);
    expect(parsed, isNotNull);
    expect(parsed!.amount, 13200); // 누적 잔액(3,747,530)이 아니라 승인 금액
    expect(parsed.date, DateTime(2026, 6, 13));
    expect(parsed.item, '버거킹성복역');
  });

  test('누적 잔액만 금액으로 잡지 않는다', () {
    // 승인 금액이 먼저 나오고 누적이 뒤따른다 → 누적은 무시.
    final parsed = CardSmsParser.parse(sample, received);
    expect(parsed!.amount, isNot(3747530));
  });

  test('취소 문자는 건너뛴다(null)', () {
    const cancel = '현대카드 the Red 승인취소\n13,200원\n버거킹성복역';
    expect(CardSmsParser.parse(cancel, received), isNull);
  });

  test('금액이 없으면 카드 문자가 아니므로 null', () {
    const noise = '[Web발신] 인증번호 [123456]를 입력하세요.';
    expect(CardSmsParser.parse(noise, received), isNull);
  });

  test('날짜가 없으면 수신일을 쓴다', () {
    const noDate = '현대카드 승인\n9,900원 일시불\n스타벅스';
    final parsed = CardSmsParser.parse(noDate, DateTime(2026, 3, 2, 9));
    expect(parsed!.date, DateTime(2026, 3, 2));
    expect(parsed.amount, 9900);
  });

  test('거래 초안은 지출·미분류로 만들어진다', () {
    final draft = CardSmsParser.parse(sample, received)!.toDraft();
    expect(draft.id, '');
    expect(draft.type, 'expense');
    expect(draft.categoryId, 'uncategorized_expense');
    expect(draft.amount, 13200);
    expect(draft.item, '버거킹성복역');
  });
}
