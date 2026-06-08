import 'package:flutter_test/flutter_test.dart';
import 'package:money/data/csv.dart';

void main() {
  group('Csv.encodeRow', () {
    test('특수문자 없으면 그대로', () {
      expect(Csv.encodeRow(['a', 'b', 'c']), 'a,b,c');
    });

    test('콤마/따옴표/줄바꿈이 있으면 따옴표로 감싼다', () {
      expect(Csv.encodeRow(['a,b']), '"a,b"');
      expect(Csv.encodeRow(['say "hi"']), '"say ""hi"""');
      expect(Csv.encodeRow(['line1\nline2']), '"line1\nline2"');
    });
  });

  group('Csv.decode', () {
    test('단순 행', () {
      expect(Csv.decode('a,b,c\n'), [
        ['a', 'b', 'c'],
      ]);
    });

    test('따옴표로 감싼 필드의 콤마/따옴표/줄바꿈', () {
      final rows = Csv.decode('"a,b","say ""hi""","x\ny"\n');
      expect(rows, [
        ['a,b', 'say "hi"', 'x\ny'],
      ]);
    });

    test('CRLF와 마지막 줄바꿈 없는 행 처리', () {
      final rows = Csv.decode('a,b\r\nc,d');
      expect(rows, [
        ['a', 'b'],
        ['c', 'd'],
      ]);
    });

    test('빈 셀과 빈 줄', () {
      final rows = Csv.decode('a,,c\n\nd,e,f\n');
      expect(rows, [
        ['a', '', 'c'],
        ['d', 'e', 'f'],
      ]);
    });
  });

  group('encode/decode 왕복', () {
    test('까다로운 값들도 보존된다', () {
      final original = [
        ['id', 'memo'],
        ['1', 'plain'],
        ['2', 'has,comma'],
        ['3', 'has "quote"'],
        ['4', 'has\nnewline'],
        ['5', ''],
      ];
      final restored = Csv.decode(Csv.encode(original));
      expect(restored, original);
    });
  });
}
