/// 하나의 장부(가계부). `ledgers.json`의 한 항목과 1:1로 대응한다.
///
/// 한 앱에서 여러 장부("생활비", "용돈" 등)를 나눠 쓸 수 있고, 각 장부의
/// 거래·카테고리는 `money_data/ledgers/<id>/` 아래에 독립적으로 저장된다.
///
/// 내부 데이터는 영어(id)를 쓰고, UI에는 [name]을 한글로 보여준다.
class Ledger {
  final String id;
  final String name;

  /// 장부 목록에서의 정렬 순서(10 단위 간격 — 사이 삽입 용이).
  final int sortOrder;

  /// 비밀번호의 **난독화 저장형**(`Secret.obfuscate` 결과). 빈 문자열이면 비번 없음.
  /// 평문 비밀번호를 그대로 들고 있지 않는다 — 비교는 [LedgerRepository.verify]가 한다.
  final String password;

  const Ledger({
    required this.id,
    required this.name,
    required this.sortOrder,
    this.password = '',
  });

  /// 이 장부가 비밀번호로 잠겨 있는지.
  bool get hasPassword => password.isNotEmpty;

  factory Ledger.fromJson(Map<String, dynamic> json) {
    return Ledger(
      id: json['id'] as String,
      name: json['name'] as String,
      sortOrder: (json['sortOrder'] as num).toInt(),
      // password는 후속 추가 필드 → 옛 ledgers.json엔 없을 수 있다.
      password: json['password'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'sortOrder': sortOrder,
      'password': password,
    };
  }

  Ledger copyWith({String? id, String? name, int? sortOrder, String? password}) {
    return Ledger(
      id: id ?? this.id,
      name: name ?? this.name,
      sortOrder: sortOrder ?? this.sortOrder,
      password: password ?? this.password,
    );
  }
}
