// 숫자/금액 표시용 포맷 헬퍼. intl 의존성 없이 수동으로 처리한다.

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
