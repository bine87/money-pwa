import 'package:flutter_test/flutter_test.dart';
import 'package:money/data/secret.dart';

void main() {
  test('obfuscate→deobfuscate 왕복하면 원래 값', () {
    for (final s in ['1234', '비밀!@#', 'a', 'long password with spaces']) {
      expect(Secret.deobfuscate(Secret.obfuscate(s)), s);
    }
  });

  test('빈 문자열은 그대로 빈 문자열', () {
    expect(Secret.obfuscate(''), '');
    expect(Secret.deobfuscate(''), '');
  });

  test('저장형은 평문을 그대로 노출하지 않는다', () {
    const plain = 'secret';
    final stored = Secret.obfuscate(plain);
    expect(stored, isNot(plain));
    expect(stored, isNot(contains(plain)));
  });
}
