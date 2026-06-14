import 'dart:io';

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

  /// 거래 CSV 파일이 존재하는 연도 목록(오름차순).
  Future<List<int>> years() async {
    final dir = paths.transactionsDir;
    if (!await dir.exists()) return [];
    final years = <int>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.csv')) continue;
      final name = entity.uri.pathSegments.last;
      final year = int.tryParse(name.substring(0, name.length - 4));
      if (year != null) years.add(year);
    }
    years.sort();
    return years;
  }

  /// 모든 연도에 걸쳐 categoryId가 [oldIds]에 속한 거래를 [newId]로 바꾼다.
  /// 카테고리 삭제 시 기존 거래를 "미분류"로 일괄 이동하는 데 쓴다.
  /// 변경된 거래 수를 돌려준다.
  Future<int> replaceCategory(Set<String> oldIds, String newId) async {
    if (oldIds.isEmpty) return 0;
    var changed = 0;
    for (final year in await years()) {
      final list = await load(year);
      var dirty = false;
      for (var i = 0; i < list.length; i++) {
        if (oldIds.contains(list[i].categoryId)) {
          list[i] = list[i].copyWith(categoryId: newId);
          changed++;
          dirty = true;
        }
      }
      if (dirty) await _save(year, list);
    }
    return changed;
  }

  /// 모든 연도 파일을 통틀어 [until](그 날짜 포함)까지의 잔액을 구한다.
  /// 잔액 = 수입 합계 − 지출 합계. 가계부 전체가 공유하는 누적 값이며,
  /// 특정 달을 볼 때 그 달 말일까지의 잔액을 보여주는 데 쓴다.
  /// 따라서 과거 연도에 거래를 더하면 그 이후 모든 달의 잔액에 함께 반영된다.
  Future<int> balanceUntil(DateTime until) async {
    var balance = 0;
    for (final year in await years()) {
      if (year > until.year) continue; // 이후 연도는 잔액에 영향 없음
      for (final t in await load(year)) {
        if (t.date.isAfter(until)) continue;
        balance += t.isIncome ? t.amount : -t.amount;
      }
    }
    return balance;
  }

  /// [from]..[to] (양끝 포함) 구간에 드는 거래를 모든 연도 파일에서 모아 돌려준다.
  /// 검색에 쓴다. 구간 밖 연도 파일은 아예 읽지 않는다. 정렬은 호출 측 책임.
  Future<List<Transaction>> loadRange(DateTime from, DateTime to) async {
    final result = <Transaction>[];
    for (final year in await years()) {
      if (year < from.year || year > to.year) continue;
      for (final t in await load(year)) {
        if (t.date.isBefore(from) || t.date.isAfter(to)) continue;
        result.add(t);
      }
    }
    return result;
  }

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

  /// 같은 해의 거래 여러 건을 한 번에 삭제한다.
  /// 단건 delete를 반복하면 건마다 파일을 다시 읽고 쓰지만, 이 메서드는
  /// 연도 파일을 **한 번만 읽고 한 번만 쓴다**(일괄 삭제용).
  Future<void> deleteMany(int year, Set<String> ids) async {
    if (ids.isEmpty) return;
    final list = await load(year);
    final before = list.length;
    list.removeWhere((e) => ids.contains(e.id));
    if (list.length != before) await _save(year, list);
  }

  /// 같은 해의 거래 여러 건을 한 번에 교체한다(파일을 한 번만 읽고 한 번만 쓴다).
  /// [updated]의 각 거래는 연도가 [year]와 같고 같은 id가 이미 그 해에 있어야 한다.
  /// 일괄 태그 변경 등에 쓴다.
  Future<void> updateMany(int year, List<Transaction> updated) async {
    if (updated.isEmpty) return;
    final list = await load(year);
    final indexById = {for (var i = 0; i < list.length; i++) list[i].id: i};
    var dirty = false;
    for (final t in updated) {
      final index = indexById[t.id];
      if (index != null) {
        list[index] = t;
        dirty = true;
      }
    }
    if (dirty) await _save(year, list);
  }

  /// 여러 거래를 한 해 파일에 한 번에 추가한다(파일을 한 번만 읽고 한 번만 쓴다).
  /// id가 빈 거래는 날짜 기준으로 순번을 새로 매긴다. 같은 날짜가 여럿이면
  /// 방금 매긴 순번까지 반영해 이어지는 순번을 부여한다.
  /// 모든 거래의 연도는 [year]와 같아야 한다. 저장된(=id 확정) 거래들을 돌려준다.
  Future<List<Transaction>> addMany(int year, List<Transaction> drafts) async {
    if (drafts.isEmpty) return const [];
    final existing = await load(year);
    final saved = <Transaction>[];
    for (final draft in drafts) {
      final id = draft.id.isEmpty ? _nextId(existing, draft.date) : draft.id;
      final t = draft.copyWith(id: id);
      existing.add(t); // 다음 _nextId가 방금 부여한 순번을 보도록 즉시 반영
      saved.add(t);
    }
    await _save(year, existing);
    return saved;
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
