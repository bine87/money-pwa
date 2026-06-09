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
