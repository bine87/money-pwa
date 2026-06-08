/// 거래 분류(카테고리). categories.json 한 항목과 1:1로 대응한다.
///
/// 카테고리는 2단계 트리다.
/// - **대분류**(top-level): [parentId]가 비어 있다. 예: 교통.
/// - **소분류**(child): [parentId]가 대분류의 id를 가리킨다. 예: 교통 > 택시.
///
/// 내부 데이터는 영어(id/type/parentId)를 사용하고, UI에는 [name]을 한글로 보여준다.
class Category {
  final String id;
  final String name;
  final String type; // 'income' 또는 'expense'

  /// 상위 대분류 id. 비어 있으면 이 카테고리 자체가 대분류다.
  final String parentId;

  /// 같은 (type, parentId) 형제 그룹 안에서의 정렬 순서.
  final int sortOrder;

  const Category({
    required this.id,
    required this.name,
    required this.type,
    this.parentId = '',
    required this.sortOrder,
  });

  bool get isIncome => type == 'income';
  bool get isExpense => type == 'expense';

  /// 대분류(상위가 없는 카테고리)인지.
  bool get isTopLevel => parentId.isEmpty;

  factory Category.fromJson(Map<String, dynamic> json) {
    return Category(
      id: json['id'] as String,
      name: json['name'] as String,
      type: json['type'] as String,
      // parentId는 후속 추가 필드라 옛 파일에는 없을 수 있다 → 없으면 대분류로 본다.
      parentId: json['parentId'] as String? ?? '',
      sortOrder: (json['sortOrder'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'parentId': parentId,
      'sortOrder': sortOrder,
    };
  }

  Category copyWith({
    String? id,
    String? name,
    String? type,
    String? parentId,
    int? sortOrder,
  }) {
    return Category(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      parentId: parentId ?? this.parentId,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}
