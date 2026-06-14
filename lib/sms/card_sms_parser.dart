import '../data/default_categories.dart';
import '../models/transaction.dart';

/// 카드 승인 SMS에서 뽑아낸 거래 정보.
class ParsedSms {
  final int amount;
  final DateTime date;

  /// 가맹점명(거래 항목). 못 찾으면 빈 문자열.
  final String item;

  const ParsedSms({required this.amount, required this.date, this.item = ''});

  /// 저장용 거래 초안으로 바꾼다(id는 저장소가 채우므로 빈 값).
  /// 카드 승인은 지출로 보고 미분류 지출 카테고리에 넣는다.
  Transaction toDraft() => Transaction(
    id: '',
    date: date,
    type: 'expense',
    amount: amount,
    categoryId: uncategorizedIdFor('expense'),
    memo: 'SMS 자동등록',
    item: item,
  );
}

/// 카드 승인 SMS 본문을 파싱하는 순수 함수 모음.
///
/// 현대카드 승인 문자(예시)를 기준으로 만든 휴리스틱이며, 같은 구조의 다른 카드사
/// 문자도 대체로 동작한다. 어떤 문자를 처리할지(라우팅)는 화이트리스트가 정하고,
/// 여기서는 "금액·날짜·가맹점"만 뽑는다.
///
/// ```
/// [Web발신]
/// 현대카드 the Red 승인
/// 박*주
/// 13,200원 일시불
/// 06/13 20:08
/// 버거킹성복역
/// 누적3,747,530원
/// ```
class CardSmsParser {
  CardSmsParser._();

  static final RegExp _amount = RegExp(r'([\d,]+)\s*원');
  static final RegExp _dateTime = RegExp(r'(\d{1,2})/(\d{1,2})\s+\d{1,2}:\d{1,2}');
  static final RegExp _dateOnly = RegExp(r'(\d{1,2})/(\d{1,2})');

  /// 본문을 파싱한다. 금액을 못 찾거나 취소 문자면 `null`.
  /// [receivedAt]은 연도 보정과 날짜 폴백에 쓴다.
  static ParsedSms? parse(String body, DateTime receivedAt) {
    if (body.contains('취소')) return null; // 승인취소/취소는 건너뛴다.

    final amount = _extractAmount(body);
    if (amount == null) return null;

    return ParsedSms(
      amount: amount,
      date: _extractDate(body, receivedAt),
      item: _extractItem(body),
    );
  }

  /// 첫 유효 금액(원). `누적…원`(잔액)은 제외한다.
  static int? _extractAmount(String body) {
    for (final m in _amount.allMatches(body)) {
      final before = body.substring(0, m.start).trimRight();
      if (before.endsWith('누적')) continue; // 누적 잔액은 거래 금액이 아니다.
      final digits = m.group(1)!.replaceAll(',', '');
      final value = int.tryParse(digits);
      if (value != null && value > 0) return value;
    }
    return null;
  }

  /// `MM/DD`를 찾아 [receivedAt]의 연도로 보정한다. 없거나 비정상이면 수신일.
  static DateTime _extractDate(String body, DateTime receivedAt) {
    final m = _dateOnly.firstMatch(body);
    if (m != null) {
      final mm = int.parse(m.group(1)!);
      final dd = int.parse(m.group(2)!);
      if (mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31) {
        return DateTime(receivedAt.year, mm, dd);
      }
    }
    return DateTime(receivedAt.year, receivedAt.month, receivedAt.day);
  }

  /// 가맹점명: `MM/DD HH:mm` 줄 바로 다음 줄. 없으면 의미 없는 줄을 걸러 폴백.
  static String _extractItem(String body) {
    final lines = body
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    for (var i = 0; i < lines.length - 1; i++) {
      if (_dateTime.hasMatch(lines[i])) return lines[i + 1];
    }

    // 폴백: 아래에서 위로, 금액/누적/승인/날짜/마스킹된 이름/대괄호 줄을 제외한 첫 줄.
    for (var i = lines.length - 1; i >= 0; i--) {
      final l = lines[i];
      if (l.contains('원') ||
          l.contains('누적') ||
          l.contains('승인') ||
          l.contains('*') ||
          l.startsWith('[') ||
          _dateOnly.hasMatch(l)) {
        continue;
      }
      return l;
    }
    return '';
  }
}
