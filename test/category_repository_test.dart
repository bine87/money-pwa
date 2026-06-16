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
    final paths = await AppPaths.forRoot(tempDir.path);
    repo = CategoryRepository(paths);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('CategoryRepository', () {
    test('파일이 없으면 기본 카테고리로 생성한다', () async {
      expect(await File(repo.paths.categoriesFile).exists(), false);

      final loaded = await repo.load();

      expect(loaded.length, defaultCategories.length);
      expect(await File(repo.paths.categoriesFile).exists(), true);
    });

    test('기본 카테고리에 type별 미분류 대분류가 있다', () async {
      final loaded = await repo.load();
      final expenseUncat = loaded.firstWhere(
        (c) => c.id == uncategorizedExpenseId,
      );
      final incomeUncat = loaded.firstWhere(
        (c) => c.id == uncategorizedIncomeId,
      );
      expect(expenseUncat.isTopLevel, true);
      expect(incomeUncat.isTopLevel, true);
      expect(expenseUncat.name, '미분류');
    });

    test('기본 카테고리는 2단계(대분류/소분류)를 포함한다', () async {
      final loaded = await repo.load();
      final food = loaded.firstWhere((c) => c.id == 'food');
      final foodChildren = loaded.where((c) => c.parentId == 'food').toList();
      expect(food.isTopLevel, true);
      expect(foodChildren.isNotEmpty, true);
      expect(foodChildren.every((c) => c.type == 'expense'), true);
    });

    test('정렬은 각 대분류 바로 뒤에 그 소분류가 오도록 한다', () async {
      final expense = (await repo.load()).where((c) => c.isExpense).toList();
      // 소분류는 자기 대분류보다 뒤(인덱스가 큼)에 위치해야 한다.
      for (final child in expense.where((c) => !c.isTopLevel)) {
        final parentIndex = expense.indexWhere((c) => c.id == child.parentId);
        final childIndex = expense.indexWhere((c) => c.id == child.id);
        expect(parentIndex >= 0, true, reason: '대분류가 목록에 있어야 한다');
        expect(childIndex > parentIndex, true, reason: '소분류는 대분류 뒤에 와야 한다');
      }
      // 대분류끼리는 sortOrder 오름차순.
      final tops = expense.where((c) => c.isTopLevel).toList();
      for (var i = 1; i < tops.length; i++) {
        expect(tops[i].sortOrder >= tops[i - 1].sortOrder, true);
      }
    });

    test('parentId까지 저장/로드 왕복에서 보존된다', () async {
      const custom = [
        Category(id: 'food', name: '식비', type: 'expense', sortOrder: 10),
        Category(
          id: 'food_dining',
          name: '외식',
          type: 'expense',
          parentId: 'food',
          sortOrder: 10,
        ),
      ];
      await repo.save(custom);

      final loaded = await repo.load();
      final dining = loaded.firstWhere((c) => c.id == 'food_dining');
      expect(dining.parentId, 'food');
      expect(dining.isTopLevel, false);
    });

    test('loadByType은 해당 type만 돌려준다', () async {
      final income = await repo.loadByType('income');
      expect(income.isNotEmpty, true);
      expect(income.every((c) => c.type == 'income'), true);
    });
  });
}
