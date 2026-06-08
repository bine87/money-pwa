import 'dart:convert';

import '../models/category.dart';
import 'app_paths.dart';
import 'default_categories.dart';

/// categories.json을 읽고 쓰는 저장소.
///
/// 파일이 없으면 [defaultCategories]로 처음 한 번 생성한다.
/// 카테고리는 type → sortOrder 순으로 정렬해 돌려준다.
class CategoryRepository {
  CategoryRepository(this.paths);

  final AppPaths paths;

  /// 카테고리를 읽어온다. 파일이 없으면 기본 카테고리로 생성 후 반환한다.
  Future<List<Category>> load() async {
    final file = paths.categoriesFile;
    if (!await file.exists()) {
      await save(defaultCategories);
      return _sorted(defaultCategories);
    }
    final text = await file.readAsString();
    final decoded = jsonDecode(text) as List<dynamic>;
    final categories = decoded
        .map((e) => Category.fromJson(e as Map<String, dynamic>))
        .toList();
    return _sorted(categories);
  }

  /// 카테고리 목록을 categories.json에 저장한다.
  Future<void> save(List<Category> categories) async {
    final jsonList = categories.map((c) => c.toJson()).toList();
    const encoder = JsonEncoder.withIndent('  ');
    await paths.categoriesFile.writeAsString(encoder.convert(jsonList));
  }

  /// type(income/expense)에 해당하는 카테고리만 정렬해서 돌려준다.
  Future<List<Category>> loadByType(String type) async {
    final all = await load();
    return all.where((c) => c.type == type).toList();
  }

  /// type → 대분류 순 → (각 대분류 바로 뒤에 그 소분류들) 순으로 정렬한다.
  /// 이렇게 두면 `.where(isTopLevel)` / `.where(parentId == x)`가 각각 sortOrder
  /// 오름차순을 그대로 돌려준다(필터는 순서를 보존하므로).
  List<Category> _sorted(List<Category> categories) {
    final byId = {for (final c in categories) c.id: c};
    int groupOrder(Category c) =>
        c.isTopLevel ? c.sortOrder : (byId[c.parentId]?.sortOrder ?? c.sortOrder);
    final sorted = [...categories];
    sorted.sort((a, b) {
      if (a.type != b.type) return a.type.compareTo(b.type);
      final ga = groupOrder(a);
      final gb = groupOrder(b);
      if (ga != gb) return ga.compareTo(gb);
      // 같은 대분류 그룹 안에서는 대분류가 먼저, 그 뒤로 소분류 sortOrder순.
      if (a.isTopLevel != b.isTopLevel) return a.isTopLevel ? -1 : 1;
      return a.sortOrder.compareTo(b.sortOrder);
    });
    return sorted;
  }
}
