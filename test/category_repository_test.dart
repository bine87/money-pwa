import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money/data/app_paths.dart';
import 'package:money/data/category_repository.dart';
import 'package:money/data/default_categories.dart';
import 'package:money/models/category.dart';

void main() {
  late Directory tempDir;
  late CategoryRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('money_cat_test');
    final paths = await AppPaths.forRoot(tempDir);
    repo = CategoryRepository(paths);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('CategoryRepository', () {
    test('파일이 없으면 기본 카테고리로 생성한다', () async {
      expect(await repo.paths.categoriesFile.exists(), false);

      final loaded = await repo.load();

      expect(loaded.length, defaultCategories.length);
      expect(await repo.paths.categoriesFile.exists(), true);
    });

    test('기본 카테고리는 지출 9 + 수입 4', () async {
      final loaded = await repo.load();
      final expense = loaded.where((c) => c.isExpense).length;
      final income = loaded.where((c) => c.isIncome).length;
      expect(expense, 9);
      expect(income, 4);
    });

    test('저장한 카테고리를 그대로 다시 읽는다', () async {
      const custom = [
        Category(id: 'food', name: '식비', type: 'expense', sortOrder: 10),
        Category(id: 'salary', name: '급여', type: 'income', sortOrder: 10),
      ];
      await repo.save(custom);

      final loaded = await repo.load();
      // 정렬은 type 알파벳순(expense < income) → 같은 type 안에서 sortOrder순.
      expect(loaded.map((c) => c.id), ['food', 'salary']);
    });

    test('type별 sortOrder 순으로 정렬된다', () async {
      final loaded = await repo.load();
      final expense = loaded.where((c) => c.isExpense).toList();
      for (var i = 1; i < expense.length; i++) {
        expect(
          expense[i].sortOrder >= expense[i - 1].sortOrder,
          true,
          reason: 'expense는 sortOrder 오름차순이어야 한다',
        );
      }
    });

    test('loadByType은 해당 type만 돌려준다', () async {
      final income = await repo.loadByType('income');
      expect(income.isNotEmpty, true);
      expect(income.every((c) => c.type == 'income'), true);
    });
  });
}
