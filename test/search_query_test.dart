import 'package:flutter_test/flutter_test.dart';
import 'package:money/models/search_query.dart';
import 'package:money/models/transaction.dart';

void main() {
  Transaction txn({
    String item = '스타벅스 커피',
    int amount = 5000,
    String memo = '아침',
    DateTime? date,
    List<String> tags = const [],
  }) {
    return Transaction(
      id: '20260608-001',
      date: date ?? DateTime(2026, 6, 8),
      type: 'expense',
      amount: amount,
      categoryId: 'food',
      memo: memo,
      item: item,
      tags: tags,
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

  group('SearchQuery 카테고리 매칭', () {
    test('지정한 카테고리 id만 통과한다', () {
      const q = SearchQuery(categoryIds: {'food'});
      expect(q.hasCriteria, isTrue);
      expect(q.matches(txn()), isTrue); // txn의 categoryId = food
      expect(q.matches(txn(item: '아무거나')), isTrue);
    });

    test('카테고리 미지정이면 조건에서 빠진다(모든 카테고리 대상)', () {
      const q = SearchQuery();
      expect(q.hasCriteria, isFalse);
      expect(q.matches(txn()), isTrue);
    });

    test('여러 카테고리 id 중 하나라도 들면 통과', () {
      const q = SearchQuery(categoryIds: {'food', 'transport'});
      expect(q.matches(txn()), isTrue); // food 포함
    });

    test('AND면 카테고리와 항목을 함께 만족해야 한다', () {
      const q = SearchQuery(categoryIds: {'transport'}, item: '커피');
      // 카테고리 X(food) → AND 실패
      expect(q.matches(txn()), isFalse);
      // 카테고리 O + 항목 O
      const q2 = SearchQuery(categoryIds: {'food'}, item: '커피');
      expect(q2.matches(txn()), isTrue);
    });

    test('OR면 카테고리 거래는 항목이 달라도 모두 통과', () {
      const q = SearchQuery(
        categoryIds: {'food'},
        item: '택시',
        combine: SearchCombine.or,
      );
      // 항목은 안 맞지만 카테고리(food)가 맞으므로 통과
      expect(q.matches(txn()), isTrue);
    });
  });

  group('SearchQuery 태그 매칭', () {
    test('태그 미지정이면 조건에서 빠진다', () {
      const q = SearchQuery();
      expect(q.hasCriteria, isFalse);
      expect(q.matches(txn(tags: ['생활카드'])), isTrue);
    });

    test('거래 태그 중 하나라도 들면 통과(any-match)', () {
      const q = SearchQuery(tags: {'미수금생활카드'});
      expect(q.hasCriteria, isTrue);
      expect(q.matches(txn(tags: ['미수금생활카드', '술사회'])), isTrue);
      expect(q.matches(txn(tags: ['생활카드'])), isFalse);
      expect(q.matches(txn()), isFalse); // 태그 없는 거래
    });

    test('여러 태그 중 하나라도 거래에 들면 통과', () {
      const q = SearchQuery(tags: {'생활카드', '세금카드'});
      expect(q.matches(txn(tags: ['세금카드'])), isTrue);
      expect(q.matches(txn(tags: ['술사회'])), isFalse);
    });

    test('AND면 태그와 다른 조건을 함께 만족해야 한다', () {
      const q = SearchQuery(tags: {'생활카드'}, item: '커피');
      expect(q.matches(txn(tags: ['생활카드'])), isTrue); // 항목 O + 태그 O
      expect(q.matches(txn(item: '택시', tags: ['생활카드'])), isFalse); // 항목 X
      expect(q.matches(txn(tags: ['술사회'])), isFalse); // 태그 X
    });

    test('OR면 태그만 맞아도 통과', () {
      const q = SearchQuery(
        tags: {'생활카드'},
        item: '택시',
        combine: SearchCombine.or,
      );
      expect(q.matches(txn(tags: ['생활카드'])), isTrue); // 항목 X지만 태그 O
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

    test('최근 2개월은 지난달 1일~이번 달 말일', () {
      final (from, to) =
          const SearchQuery(period: SearchPeriod.recentTwoMonths).range(now);
      expect(from, DateTime(2026, 5, 1));
      expect(to, DateTime(2026, 6, 30));
    });

    test('최근 2개월: 1월이면 작년 12월로 넘어간다(연도 경계)', () {
      final (from, to) = const SearchQuery(period: SearchPeriod.recentTwoMonths)
          .range(DateTime(2026, 1, 15));
      // from이 작년(2025)으로 넘어가 loadRange가 작년 파일도 읽게 된다.
      expect(from, DateTime(2025, 12, 1));
      expect(to, DateTime(2026, 1, 31));
    });

    test('전체는 아주 넓은 구간', () {
      final (from, to) =
          const SearchQuery(period: SearchPeriod.all).range(now);
      expect(from.isBefore(DateTime(1900)), isTrue);
      expect(to.isAfter(DateTime(9000)), isTrue);
    });
  });
}
