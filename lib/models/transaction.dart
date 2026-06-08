/// 거래 내역 한 건. 연도별 CSV 파일의 한 행과 1:1로 대응한다.
///
/// CSV 컬럼 순서: id,date,type,amount,categoryId,memo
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

  const Transaction({
    required this.id,
    required this.date,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.memo,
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
  ];

  /// CSV 한 행(셀 리스트)으로부터 거래를 만든다.
  /// 셀은 CSV 디코더가 이미 따옴표를 해제한 상태라고 가정한다.
  factory Transaction.fromCells(List<String> cells) {
    if (cells.length != csvHeader.length) {
      throw FormatException(
        'CSV 행의 컬럼 수가 ${csvHeader.length}이어야 하는데 ${cells.length}개입니다: $cells',
      );
    }
    return Transaction(
      id: cells[0],
      date: parseDate(cells[1]),
      type: cells[2],
      amount: int.parse(cells[3]),
      categoryId: cells[4],
      memo: cells[5],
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
    ];
  }

  Transaction copyWith({
    String? id,
    DateTime? date,
    String? type,
    int? amount,
    String? categoryId,
    String? memo,
  }) {
    return Transaction(
      id: id ?? this.id,
      date: date ?? this.date,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      categoryId: categoryId ?? this.categoryId,
      memo: memo ?? this.memo,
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
