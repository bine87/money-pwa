// 숫자/금액 표시용 포맷 헬퍼. intl 의존성 없이 수동으로 처리한다.

import 'package:flutter/services.dart';

/// 정수에 천단위 콤마를 넣는다. 음수 부호는 그대로 유지한다.
/// 예) 1234567 → "1,234,567", -5000 → "-5,000"
String formatThousands(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return negative ? '-$buffer' : buffer.toString();
}

/// 금액을 `1,234원` 형태로 만든다. [sign]이 주어지면 앞에 붙인다(예: '+', '-').
String formatAmount(int value, {String sign = ''}) =>
    '$sign${formatThousands(value)}원';

/// 금액을 만원 단위로 반올림해 `123만원` 형태로 만든다.
/// 만원 미만은 반올림되며, 0(또는 만원 미만)은 `0만원`이 된다.
/// 예) 1,234,567 → "123만원", 567,000 → "57만원", -5,000 → "-1만원"
String formatManWon(int value) => '${formatThousands((value / 10000).round())}만원';

/// 차트 막대 라벨처럼 좁은 공간에 쓰는 축약 금액. 만/억 단위로 줄인다.
/// 예) 0 → "", 1234 → "1,234", 123000 → "12.3만", 150000000 → "1.5억"
/// 끝자리가 딱 떨어지면 소수점을 생략한다(20000 → "2만").
String formatCompactAmount(int value) {
  final a = value.abs();
  if (a == 0) return '';
  final String body;
  if (a >= 100000000) {
    body = '${_trim(a / 100000000)}억';
  } else if (a >= 10000) {
    body = '${_trim(a / 10000)}만';
  } else {
    body = formatThousands(a);
  }
  return value < 0 ? '-$body' : body;
}

/// 소수 첫째 자리까지 두되, 정수면 소수점을 떼어 짧게 만든다.
String _trim(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// 콤마가 섞인 금액 입력 문자열을 정수로 되돌린다. 숫자가 없으면 null.
/// 예) "1,234" → 1234, "" / "abc" → null
int? parseAmount(String text) {
  final digits = text.replaceAll(',', '').trim();
  if (digits.isEmpty) return null;
  return int.tryParse(digits);
}

/// 금액 입력 중 천단위 콤마를 자동으로 넣는 포맷터.
/// 숫자가 아닌 문자는 버리고, 커서는 항상 끝으로 둔다.
class ThousandsInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final formatted = formatThousands(int.parse(digits));
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
