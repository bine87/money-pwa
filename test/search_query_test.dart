import 'package:flutter_test/flutter_test.dart';
import 'package:money/models/search_query.dart';
import 'package:money/models/transaction.dart';

void main() {
  Transaction txn({
    String item = '스타벅스 커피',
    int amount = 5000,
    String memo = '아침',
    DateTime? date,
  }) {
    return Transaction(
      id: '20260608-001',
      date: date ?? DateTime(2026, 6, 8),
      type: 'expense',
      amount: amount,
      categoryId: 'food',
      memo: memo,
      item: item,
    );
  }

  group('SearchQuery 필드 매칭', () {
    test('조건이 없으면 항상 매칭(기간만 지정한 경우)', () {
      expect(const SearchQuery().matches(txn()), isTrue);
      expect(const SearchQuery().hasCriteria, isFalse);
    });

    test('항목은 부분일치(대소문자 무시)', () {
      expect(const SearchQuery(item: '커피').matches(txn()), isTrue);
      expect(const SearchQuery(item: 'STAR').matches(txn(item: 'Starbucks')),
          isTrue);
      expect(const SearchQuery(item: '택시').matches(txn()), isFalse);
    });

    test('메모도 부분일치', () {
      expect(const SearchQuery(memo: '아침').matches(txn()), isTrue);
      expect(const SearchQuery(memo: '저녁').matches(txn()), isFalse);
    });

    test('금액 범위 — 양끝 포함, 한쪽만 주면 이상/이하', () {
      expect(
        const SearchQuery(amountMin: 1000, amountMax: 5000).matches(txn()),
        isTrue, // 5000은 max 포함
      );
      expect(
        const SearchQuery(amountMin: 6000).matches(txn()),
        isFalse,
      );
      expect(
        const SearchQuery(amountMax: 5000).matches(txn(amount: 5000)),
        isTrue,
      );
      expect(
        const SearchQuery(amountMin: 4000).matches(txn(amount: 4000)),
        isTrue,
      );
    });
  });

  group('SearchQuery AND/OR 결합', () {
    test('AND는 사용 중인 조건을 모두 만족해야 한다', () {
      const q = SearchQuery(item: '커피', amountMin: 6000);
      expect(q.matches(txn()), isFalse); // 항목 O, 금액 X
      expect(q.matches(txn(amount: 7000)), isTrue);
    });

    test('OR는 하나라도 만족하면 된다', () {
      const q = SearchQuery(
        item: '택시',
        amountMin: 1000,
        amountMax: 9000,
        combine: SearchCombine.or,
      );
      expect(q.matches(txn()), isTrue); // 항목 X지만 금액 O
      expect(q.matches(txn(item: '택시', amount: 100)), isTrue); // 항목 O
      expect(q.matches(txn(amount: 100)), isFalse); // 둘 다 X
    });

    test('빈 필드는 결합에서 빠진다', () {
      // 메모는 비었으므로 AND여도 무시되고 항목만 본다.
      const q = SearchQuery(item: '커피', memo: '');
      expect(q.matches(txn(memo: '아무거나')), isTrue);
    });
  });

  group('SearchQuery 기간 구간', () {
    final now = DateTime(2026, 6, 15);

    test('이번달은 그 달 1일~말일', () {
      final (from, to) = const SearchQuery(period: SearchPeriod.thisMonth)
          .range(now);
      expect(from, DateTime(2026, 6, 1));
      expect(to, DateTime(2026, 6, 30));
    });

    test('최근 1년은 1년 전 같은 날~오늘', () {
      final (from, to) =
          const SearchQuery(period: SearchPeriod.lastYear).range(now);
      expect(from, DateTime(2025, 6, 15));
      expect(to, DateTime(2026, 6, 15));
    });

    test('전체는 아주 넓은 구간', () {
      final (from, to) =
          const SearchQuery(period: SearchPeriod.all).range(now);
      expect(from.isBefore(DateTime(1900)), isTrue);
      expect(to.isAfter(DateTime(9000)), isTrue);
    });
  });
}
