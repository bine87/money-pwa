import 'package:flutter_test/flutter_test.dart';
import 'package:money/format.dart';

void main() {
  group('formatThousands', () {
    test('적은 자릿수는 콤마 없이', () {
      expect(formatThousands(0), '0');
      expect(formatThousands(5), '5');
      expect(formatThousands(999), '999');
    });

    test('천 단위마다 콤마', () {
      expect(formatThousands(1000), '1,000');
      expect(formatThousands(12345), '12,345');
      expect(formatThousands(1234567), '1,234,567');
    });

    test('음수는 부호를 유지', () {
      expect(formatThousands(-5000), '-5,000');
      expect(formatThousands(-1234567), '-1,234,567');
    });
  });

  group('formatAmount', () {
    test('원 단위를 붙인다', () {
      expect(formatAmount(1000), '1,000원');
    });

    test('부호를 앞에 붙인다', () {
      expect(formatAmount(1000, sign: '+'), '+1,000원');
      expect(formatAmount(2500, sign: '-'), '-2,500원');
    });
  });
}
