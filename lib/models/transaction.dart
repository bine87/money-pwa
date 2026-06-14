/// 거래 내역 한 건. 연도별 CSV 파일의 한 행과 1:1로 대응한다.
///
/// CSV 컬럼 순서: id,date,type,amount,categoryId,memo,item,tags
class Transaction {
  /// 거래 고유 ID. 형식: `yyyyMMdd-NNN` (예: `20260608-001`)
  final String id;

  /// 거래 날짜(날짜 단위, 시각 정보는 사용하지 않는다).
  final DateTime date;

  /// 'income'(수입) 또는 'expense'(지출).
  final String type;

  /// 금액. 정수만 사용한다.
  final int amount;

  /// categories.json의 카테고리 id.
  final String categoryId;

  /// 메모(자유 텍스트, 비어 있을 수 있음).
  final String memo;

  /// 항목명(거래 이름. 예: "스타벅스 커피"). 입력 시 필수지만,
  /// 하위호환을 위해 옛 데이터는 빈 값일 수 있다.
  final String item;

  /// 거래에 달린 태그 목록(여러 개 가능). 옛 데이터는 빈 목록.
  /// CSV 한 셀 안에 `|`로 join해 저장한다.
  final List<String> tags;

  const Transaction({
    required this.id,
    required this.date,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.memo,
    this.item = '',
    this.tags = const [],
  });

  bool get isIncome => type == 'income';
  bool get isExpense => type == 'expense';

  /// CSV 헤더 행. 파일 생성 시 첫 줄로 사용한다.
  static const List<String> csvHeader = [
    'id',
    'date',
    'type',
    'amount',
    'categoryId',
    'memo',
    'item',
    'tags',
  ];

  /// 태그 목록을 CSV 한 셀 문자열로 인코딩한다. 공백 trim·빈 항목 제거 후 `|`로 join.
  static String encodeTags(List<String> tags) {
    return tags.map((t) => t.trim()).where((t) => t.isNotEmpty).join('|');
  }

  /// CSV 한 셀 문자열을 태그 목록으로 디코딩한다. `|`로 split, 공백 trim·빈 항목 제거.
  static List<String> decodeTags(String s) {
    return s
        .split('|')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }

  /// CSV 한 행(셀 리스트)으로부터 거래를 만든다.
  /// 셀은 CSV 디코더가 이미 따옴표를 해제한 상태라고 가정한다.
  /// `item`·`tags`는 후속 컬럼이라 옛 CSV(6~7컬럼)엔 없을 수 있다 → 없으면 빈 값으로 둔다.
  factory Transaction.fromCells(List<String> cells) {
    if (cells.length < csvHeader.length - 2 ||
        cells.length > csvHeader.length) {
      throw FormatException(
        'CSV 행의 컬럼 수가 ${csvHeader.length - 2}~${csvHeader.length}이어야 하는데 ${cells.length}개입니다: $cells',
      );
    }
    return Transaction(
      id: cells[0],
      date: parseDate(cells[1]),
      type: cells[2],
      amount: int.parse(cells[3]),
      categoryId: cells[4],
      memo: cells[5],
      item: cells.length > 6 ? cells[6] : '',
      tags: cells.length > 7 ? decodeTags(cells[7]) : const [],
    );
  }

  /// CSV 한 행(셀 리스트)으로 변환한다. 따옴표 처리는 CSV 인코더가 담당한다.
  List<String> toCells() {
    return [
      id,
      formatDate(date),
      type,
      amount.toString(),
      categoryId,
      memo,
      item,
      encodeTags(tags),
    ];
  }

  Transaction copyWith({
    String? id,
    DateTime? date,
    String? type,
    int? amount,
    String? categoryId,
    String? memo,
    String? item,
    List<String>? tags,
  }) {
    return Transaction(
      id: id ?? this.id,
      date: date ?? this.date,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      categoryId: categoryId ?? this.categoryId,
      memo: memo ?? this.memo,
      item: item ?? this.item,
      tags: tags ?? this.tags,
    );
  }

  /// `yyyy-MM-dd` 형식으로 날짜를 만든다. (로컬 시각, 타임존 영향 없음)
  static String formatDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  /// `yyyy-MM-dd` 문자열을 날짜로 파싱한다.
  static DateTime parseDate(String s) {
    final parts = s.split('-');
    if (parts.length != 3) {
      throw FormatException('날짜 형식은 yyyy-MM-dd 이어야 합니다: $s');
    }
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }
}
