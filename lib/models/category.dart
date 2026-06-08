/// 거래 분류(카테고리). categories.json 한 항목과 1:1로 대응한다.
///
/// 내부 데이터는 영어(id/type)를 사용하고, UI에는 [name]을 한글로 보여준다.
class Category {
  final String id;
  final String name;
  final String type; // 'income' 또는 'expense'
  final int sortOrder;

  const Category({
    required this.id,
    required this.name,
    required this.type,
    required this.sortOrder,
  });

  bool get isIncome => type == 'income';
  bool get isExpense => type == 'expense';

  factory Category.fromJson(Map<String, dynamic> json) {
    return Category(
      id: json['id'] as String,
      name: json['name'] as String,
      type: json['type'] as String,
      sortOrder: (json['sortOrder'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'sortOrder': sortOrder,
    };
  }
}
