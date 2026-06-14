import 'package:flutter_test/flutter_test.dart';
import 'package:money/models/category.dart';
import 'package:money/models/transaction.dart';

void main() {
  group('Category', () {
    test('JSON 직렬화/역직렬화 왕복', () {
      const c = Category(
        id: 'food_dining',
        name: '외식',
        type: 'expense',
        parentId: 'food',
        sortOrder: 10,
      );
      final restored = Category.fromJson(c.toJson());
      expect(restored.id, 'food_dining');
      expect(restored.name, '외식');
      expect(restored.type, 'expense');
      expect(restored.parentId, 'food');
      expect(restored.isTopLevel, false);
      expect(restored.sortOrder, 10);
      expect(restored.isExpense, true);
      expect(restored.isIncome, false);
    });

    test('parentId가 없는 옛 JSON은 대분류로 본다', () {
      final c = Category.fromJson({
        'id': 'food',
        'name': '식비',
        'type': 'expense',
        'sortOrder': 10,
      });
      expect(c.parentId, '');
      expect(c.isTopLevel, true);
    });

    test('sortOrder가 정수(num)로 들어와도 파싱된다', () {
      final c = Category.fromJson({
        'id': 'salary',
        'name': '급여',
        'type': 'income',
        'sortOrder': 20,
      });
      expect(c.sortOrder, 20);
      expect(c.isIncome, true);
    });
  });

  group('Transaction', () {
    test('CSV 셀 변환 왕복', () {
      final t = Transaction(
        id: '20260608-001',
        date: DateTime(2026, 6, 8),
        type: 'expense',
        amount: 12000,
        categoryId: 'food',
        memo: '점심',
        item: '김밥',
      );
      final cells = t.toCells();
      expect(cells, [
        '20260608-001',
        '2026-06-08',
        'expense',
        '12000',
        'food',
        '점심',
        '김밥',
        '',
      ]);

      final restored = Transaction.fromCells(cells);
      expect(restored.id, t.id);
      expect(restored.date, t.date);
      expect(restored.type, t.type);
      expect(restored.amount, t.amount);
      expect(restored.categoryId, t.categoryId);
      expect(restored.memo, t.memo);
      expect(restored.item, t.item);
      expect(restored.tags, isEmpty);
    });

    test('tags 포함 8컬럼 변환 왕복', () {
      final t = Transaction(
        id: '20260608-001',
        date: DateTime(2026, 6, 8),
        type: 'expense',
        amount: 12000,
        categoryId: 'food',
        memo: '점심',
        item: '김밥',
        tags: ['미수금생활카드', '술사회'],
      );
      final cells = t.toCells();
      expect(cells, [
        '20260608-001',
        '2026-06-08',
        'expense',
        '12000',
        'food',
        '점심',
        '김밥',
        '미수금생활카드|술사회',
      ]);

      final restored = Transaction.fromCells(cells);
      expect(restored.tags, ['미수금생활카드', '술사회']);
      expect(restored.item, '김밥');
    });

    test('item 컬럼이 없는 옛 6컬럼 행도 읽는다(하위호환)', () {
      final restored = Transaction.fromCells([
        '20260608-001',
        '2026-06-08',
        'expense',
        '12000',
        'food',
        '점심',
      ]);
      expect(restored.memo, '점심');
      expect(restored.item, '');
      expect(restored.tags, isEmpty);
    });

    test('tags 컬럼이 없는 7컬럼 행도 읽는다(하위호환)', () {
      final restored = Transaction.fromCells([
        '20260608-001',
        '2026-06-08',
        'expense',
        '12000',
        'food',
        '점심',
        '김밥',
      ]);
      expect(restored.item, '김밥');
      expect(restored.tags, isEmpty);
    });

    test('encodeTags는 공백 trim·빈 항목 제거 후 | 로 join', () {
      expect(Transaction.encodeTags(['a', ' b ', '', '  ']), 'a|b');
      expect(Transaction.encodeTags([]), '');
    });

    test('decodeTags는 | 로 split·공백 trim·빈 항목 제거', () {
      expect(Transaction.decodeTags('a|b'), ['a', 'b']);
      expect(Transaction.decodeTags(' a | | b '), ['a', 'b']);
      expect(Transaction.decodeTags(''), isEmpty);
    });

    test('날짜 포맷은 0을 채워 yyyy-MM-dd로 만든다', () {
      expect(Transaction.formatDate(DateTime(2026, 1, 5)), '2026-01-05');
    });

    test('날짜 파싱', () {
      final d = Transaction.parseDate('2027-12-31');
      expect(d.year, 2027);
      expect(d.month, 12);
      expect(d.day, 31);
    });

    test('컬럼 수가 맞지 않으면 예외', () {
      expect(
        () => Transaction.fromCells(['a', 'b', 'c']),
        throwsFormatException,
      );
    });

    test('잘못된 날짜 형식은 예외', () {
      expect(() => Transaction.parseDate('2026/06/08'), throwsFormatException);
    });

    test('copyWith는 지정한 필드만 바꾼다', () {
      final t = Transaction(
        id: '20260608-001',
        date: DateTime(2026, 6, 8),
        type: 'expense',
        amount: 12000,
        categoryId: 'food',
        memo: '점심',
      );
      final updated = t.copyWith(amount: 15000, memo: '저녁');
      expect(updated.amount, 15000);
      expect(updated.memo, '저녁');
      expect(updated.id, t.id);
      expect(updated.categoryId, t.categoryId);
    });
  });
}
