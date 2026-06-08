import '../models/transaction.dart';
import 'app_paths.dart';
import 'csv.dart';

/// 연도별 CSV 파일(`transactions/<year>.csv`)로 거래를 읽고 쓰는 저장소.
///
/// 각 파일의 첫 줄은 헤더([Transaction.csvHeader]).
/// id는 `yyyyMMdd-NNN` 형식이며, 같은 날짜 안에서 1부터 순번을 매긴다.
class TransactionRepository {
  TransactionRepository(this.paths);

  final AppPaths paths;

  /// 해당 연도의 거래를 모두 읽어온다. 파일이 없으면 빈 리스트.
  Future<List<Transaction>> load(int year) async {
    final file = paths.transactionsFile(year);
    if (!await file.exists()) return [];
    final rows = Csv.decode(await file.readAsString());
    if (rows.isEmpty) return [];
    // 첫 줄은 헤더이므로 건너뛴다.
    return rows.skip(1).map(Transaction.fromCells).toList();
  }

  /// 새 거래를 추가한다. id가 비어 있으면 날짜 기준으로 생성해서 채운다.
  /// 저장된(=id가 확정된) 거래를 돌려준다.
  Future<Transaction> add(Transaction draft) async {
    final year = draft.date.year;
    final existing = await load(year);
    final id = draft.id.isEmpty ? _nextId(existing, draft.date) : draft.id;
    final saved = draft.copyWith(id: id);
    existing.add(saved);
    await _save(year, existing);
    return saved;
  }

  /// 같은 id의 거래를 교체한다. (날짜의 연도가 바뀌지 않는 경우)
  Future<void> update(Transaction transaction) async {
    final year = transaction.date.year;
    final list = await load(year);
    final index = list.indexWhere((e) => e.id == transaction.id);
    if (index < 0) {
      throw StateError('수정할 거래를 찾을 수 없습니다: ${transaction.id}');
    }
    list[index] = transaction;
    await _save(year, list);
  }

  /// 해당 연도 파일에서 id가 일치하는 거래를 삭제한다.
  Future<void> delete(int year, String id) async {
    final list = await load(year);
    list.removeWhere((e) => e.id == id);
    await _save(year, list);
  }

  Future<void> _save(int year, List<Transaction> transactions) async {
    final rows = <List<String>>[
      Transaction.csvHeader,
      ...transactions.map((t) => t.toCells()),
    ];
    await paths.transactionsFile(year).writeAsString(Csv.encode(rows));
  }

  /// 같은 날짜의 기존 거래 중 가장 큰 순번 + 1로 새 id를 만든다.
  String _nextId(List<Transaction> existing, DateTime date) {
    final prefix = Transaction.formatDate(date).replaceAll('-', ''); // yyyyMMdd
    var maxSeq = 0;
    for (final t in existing) {
      if (!t.id.startsWith('$prefix-')) continue;
      final seq = int.tryParse(t.id.substring(prefix.length + 1));
      if (seq != null && seq > maxSeq) maxSeq = seq;
    }
    final next = (maxSeq + 1).toString().padLeft(3, '0');
    return '$prefix-$next';
  }
}
