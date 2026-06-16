import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money/data/app_paths.dart';
import 'package:money/data/transaction_repository.dart';
import 'package:money/models/transaction.dart';

void main() {
  late Directory tempDir;
  late TransactionRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('money_tx_test');
    final paths = await AppPaths.forRoot(tempDir.path);
    repo = TransactionRepository(paths);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Transaction draft({
    String id = '',
    DateTime? date,
    String type = 'expense',
    int amount = 12000,
    String categoryId = 'food',
    String memo = '점심',
    String item = '김밥',
  }) {
    return Transaction(
      id: id,
      date: date ?? DateTime(2026, 6, 8),
      type: type,
      amount: amount,
      categoryId: categoryId,
      memo: memo,
      item: item,
    );
  }

  group('TransactionRepository', () {
    test('파일이 없으면 빈 리스트', () async {
      expect(await repo.load(2026), isEmpty);
    });

    test('add는 날짜 기준 id(yyyyMMdd-NNN)를 생성한다', () async {
      final a = await repo.add(draft());
      final b = await repo.add(draft(memo: '저녁'));
      expect(a.id, '20260608-001');
      expect(b.id, '20260608-002');

      final loaded = await repo.load(2026);
      expect(loaded.length, 2);
    });

    test('날짜가 다르면 순번이 따로 매겨진다', () async {
      final a = await repo.add(draft(date: DateTime(2026, 6, 8)));
      final b = await repo.add(draft(date: DateTime(2026, 6, 9)));
      expect(a.id, '20260608-001');
      expect(b.id, '20260609-001');
    });

    test('연도가 다르면 파일이 분리된다', () async {
      await repo.add(draft(date: DateTime(2026, 1, 1)));
      await repo.add(draft(date: DateTime(2027, 1, 1)));
      expect((await repo.load(2026)).length, 1);
      expect((await repo.load(2027)).length, 1);
    });

    test('저장/로드 왕복에서 값이 보존된다(콤마 포함 메모)', () async {
      final saved = await repo.add(draft(memo: '점심, 커피'));
      final loaded = await repo.load(2026);
      expect(loaded.single.id, saved.id);
      expect(loaded.single.memo, '점심, 커피');
      expect(loaded.single.amount, 12000);
    });

    test('update는 같은 id 거래를 교체한다', () async {
      final a = await repo.add(draft());
      await repo.update(a.copyWith(amount: 99000, memo: '수정됨'));
      final loaded = await repo.load(2026);
      expect(loaded.single.amount, 99000);
      expect(loaded.single.memo, '수정됨');
    });

    test('tags가 저장/로드 왕복에서 보존된다', () async {
      final a = await repo.add(
        draft().copyWith(tags: ['미수금생활카드', '술사회']),
      );
      final loaded = await repo.load(2026);
      expect(loaded.single.id, a.id);
      expect(loaded.single.tags, ['미수금생활카드', '술사회']);
    });

    test('update로 tags를 일괄 변경한다(미수금→생활카드)', () async {
      final a = await repo.add(draft().copyWith(tags: ['미수금생활카드', '술사회']));
      // (tags - 제거) + 추가
      final next =
          ({...a.tags}..remove('미수금생활카드')..add('생활카드')).toList();
      await repo.update(a.copyWith(tags: next));
      final loaded = await repo.load(2026);
      expect(loaded.single.tags, containsAll(['술사회', '생활카드']));
      expect(loaded.single.tags, isNot(contains('미수금생활카드')));
    });

    test('없는 거래 update는 예외', () async {
      expect(() => repo.update(draft(id: '20260608-999')), throwsStateError);
    });

    test('delete는 id로 삭제한다', () async {
      final a = await repo.add(draft());
      final b = await repo.add(draft(memo: '저녁'));
      await repo.delete(2026, a.id);
      final loaded = await repo.load(2026);
      expect(loaded.single.id, b.id);
    });

    test('deleteMany는 한 해에서 여러 id를 한 번에 지운다', () async {
      final a = await repo.add(draft());
      final b = await repo.add(draft(memo: '저녁'));
      final c = await repo.add(draft(memo: '간식'));
      await repo.deleteMany(2026, {a.id, c.id});
      final loaded = await repo.load(2026);
      expect(loaded.single.id, b.id);
    });

    test('deleteMany는 빈 집합이면 아무것도 안 한다', () async {
      await repo.add(draft());
      await repo.deleteMany(2026, {});
      expect((await repo.load(2026)).length, 1);
    });

    test('updateMany는 여러 거래를 한 번에 교체한다', () async {
      final a = await repo.add(draft());
      final b = await repo.add(draft(memo: '저녁'));
      await repo.updateMany(2026, [
        a.copyWith(amount: 5000),
        b.copyWith(amount: 7000),
      ]);
      final loaded = await repo.load(2026);
      final byId = {for (final t in loaded) t.id: t};
      expect(byId[a.id]!.amount, 5000);
      expect(byId[b.id]!.amount, 7000);
    });

    test('updateMany는 그 해에 없는 id는 무시한다', () async {
      final a = await repo.add(draft());
      await repo.updateMany(2026, [
        a.copyWith(amount: 5000),
        draft(id: '20260608-999', amount: 999),
      ]);
      final loaded = await repo.load(2026);
      expect(loaded.single.amount, 5000);
    });

    test('addMany는 같은 날짜에 이어지는 순번을 매긴다', () async {
      final existing = await repo.add(draft());
      final saved = await repo.addMany(2026, [
        draft(memo: '저녁'),
        draft(memo: '간식'),
      ]);
      expect(existing.id, '20260608-001');
      expect(saved.map((t) => t.id), ['20260608-002', '20260608-003']);
      expect((await repo.load(2026)).length, 3);
    });

    test('years는 파일이 있는 연도를 오름차순으로 돌려준다', () async {
      await repo.add(draft(date: DateTime(2027, 1, 1)));
      await repo.add(draft(date: DateTime(2025, 1, 1)));
      await repo.add(draft(date: DateTime(2026, 1, 1)));
      expect(await repo.years(), [2025, 2026, 2027]);
    });

    test('replaceCategory는 모든 연도에서 categoryId를 바꾼다', () async {
      await repo.add(draft(date: DateTime(2026, 1, 1), categoryId: 'taxi'));
      await repo.add(draft(date: DateTime(2027, 1, 1), categoryId: 'taxi'));
      await repo.add(draft(date: DateTime(2026, 2, 1), categoryId: 'food'));

      final moved = await repo.replaceCategory({'taxi'}, 'uncategorized_expense');

      expect(moved, 2);
      final y2026 = await repo.load(2026);
      final y2027 = await repo.load(2027);
      expect(
        y2026.where((t) => t.categoryId == 'uncategorized_expense').length,
        1,
      );
      expect(y2026.where((t) => t.categoryId == 'food').length, 1);
      expect(y2027.single.categoryId, 'uncategorized_expense');
    });

    test('replaceCategory는 여러 id를 한 번에 옮기고 빈 집합이면 0', () async {
      await repo.add(draft(categoryId: 'taxi'));
      await repo.add(draft(categoryId: 'bus'));
      expect(await repo.replaceCategory({}, 'x'), 0);
      final moved = await repo.replaceCategory({'taxi', 'bus'}, 'uncat');
      expect(moved, 2);
      expect((await repo.load(2026)).every((t) => t.categoryId == 'uncat'), true);
    });

    test('balanceUntil은 연도를 가로질러 수입−지출 누적을 구한다', () async {
      await repo.add(
        draft(date: DateTime(2025, 5, 1), type: 'income', amount: 100000),
      );
      await repo.add(
        draft(date: DateTime(2025, 6, 1), type: 'expense', amount: 30000),
      );
      await repo.add(
        draft(date: DateTime(2026, 3, 1), type: 'expense', amount: 20000),
      );

      // 2025년 말까지: 100000 - 30000 = 70000
      expect(await repo.balanceUntil(DateTime(2025, 12, 31)), 70000);
      // 2026년 3월까지: 위에서 20000 더 지출 = 50000
      expect(await repo.balanceUntil(DateTime(2026, 3, 31)), 50000);
    });

    test('loadRange는 구간 안 거래만 연도를 가로질러 모은다', () async {
      await repo.add(draft(date: DateTime(2024, 12, 31)));
      await repo.add(draft(date: DateTime(2025, 1, 1)));
      await repo.add(draft(date: DateTime(2025, 6, 15)));
      await repo.add(draft(date: DateTime(2025, 12, 31)));
      await repo.add(draft(date: DateTime(2026, 1, 2)));

      final inRange =
          await repo.loadRange(DateTime(2025, 1, 1), DateTime(2025, 12, 31));
      final dates = inRange.map((t) => t.date).toList()..sort();
      expect(dates, [
        DateTime(2025, 1, 1),
        DateTime(2025, 6, 15),
        DateTime(2025, 12, 31),
      ]);
    });

    test('loadRange는 양끝 날짜를 포함한다', () async {
      await repo.add(draft(date: DateTime(2026, 3, 1)));
      await repo.add(draft(date: DateTime(2026, 3, 31)));
      await repo.add(draft(date: DateTime(2026, 4, 1)));
      final inRange =
          await repo.loadRange(DateTime(2026, 3, 1), DateTime(2026, 3, 31));
      expect(inRange.length, 2);
    });

    test('과거 연도에 지출을 더하면 이후 잔액에도 반영된다', () async {
      await repo.add(
        draft(date: DateTime(2025, 1, 1), type: 'income', amount: 100000),
      );
      final before2026 = await repo.balanceUntil(DateTime(2026, 12, 31));
      expect(before2026, 100000);

      // 작년(2025)에 지출 1만원 추가 → 2026년 잔액도 1만원 줄어야 한다.
      await repo.add(
        draft(date: DateTime(2025, 6, 1), type: 'expense', amount: 10000),
      );
      expect(await repo.balanceUntil(DateTime(2026, 12, 31)), 90000);
      expect(await repo.balanceUntil(DateTime(2025, 12, 31)), 90000);
    });
  });
}
