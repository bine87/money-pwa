// 일회성 이관 도구: 홈마스터 가계부(.mdb)에서 mdb-export로 뽑은 CSV들을
// 새 앱의 categories.json + 연도별 거래 CSV로 변환한다.
//
// 사용법:
//   dart run tool/import_homemaster.dart [<dump_dir>] [<out_dir>]
//   기본값: dump=/tmp/hm_dump  out=/tmp/new_ledger
//
// 입력(각 파일별로): <dump>/<file>__계정분류.csv, __계정과목.csv, __내역.csv
//   - 대상 파일: homemaster2 / homemaster4 / homemaster5 (homemaster는 빈 DB)
// 출력: <out>/categories.json, <out>/transactions/<year>.csv
//
// 설계(docs/plan/ImportOld.md):
//   - 계정분류(설명) → 대분류, 계정과목 → 소분류. 타입은 계정코드 첫 글자(0=수입, 그외=지출).
//   - 카테고리는 이름 기준 병합: 대분류=(type,name), 소분류=(type,대분류id,name).
//   - 거래는 H5→H4→H2 순으로 합치고, H2의 (날짜,타입,금액,품목) 중복만 제거.
//   - 날짜 MM/dd/yy → 20yy년. 금액은 수입/지출 컬럼 중 채워진 쪽의 절댓값 정수.

import 'dart:convert';
import 'dart:io';

import 'package:money/data/csv.dart';
import 'package:money/data/default_categories.dart';
import 'package:money/models/category.dart';
import 'package:money/models/transaction.dart';

const sourceFiles = ['homemaster2', 'homemaster4', 'homemaster5'];

void main(List<String> args) {
  final dumpDir = args.isNotEmpty ? args[0] : '/tmp/hm_dump';
  final outDir = args.length > 1 ? args[1] : '/tmp/new_ledger';

  final builder = _Builder();

  // ── 1) 카테고리 빌드 (모든 파일의 계정분류/계정과목을 이름 기준 병합) ──
  // 거래에서 실제로 쓰인 코드의 타입을 신뢰원으로 삼고, 정의는 계정분류/계정과목에서 읽는다.
  for (final f in sourceFiles) {
    final classes = _readKv('$dumpDir/${f}__계정분류.csv', '계정분류', '설명');
    final subjects = _readKv('$dumpDir/${f}__계정과목.csv', '계정코드', '계정과목');
    for (final entry in subjects.entries) {
      final code = entry.key;
      final subName = entry.value;
      final groupKey = code.isEmpty ? '?' : code[0];
      final type = groupKey == '0' ? 'income' : 'expense';
      final topName = classes[groupKey] ?? (type == 'income' ? '수입' : '기타');
      builder.registerCategory(
        file: f,
        code: code,
        type: type,
        topName: topName,
        subName: subName,
      );
    }
  }

  // ── 2) 거래 빌드 ──
  final rows = <_Row>[];
  for (final f in ['homemaster5', 'homemaster4', 'homemaster2']) {
    rows.addAll(_readTxns('$dumpDir/${f}__내역.csv', f));
  }
  // dedup: H5+H4 의 키를 먼저 채우고, H2 행 중 키가 겹치는 것만 제거.
  final seen = <String>{};
  var dropped = 0;
  final kept = <_Row>[];
  for (final r in rows) {
    if (r.file == 'homemaster2' && seen.contains(r.dupKey)) {
      dropped++;
      continue;
    }
    seen.add(r.dupKey);
    kept.add(r);
  }

  // 날짜 오름차순 정렬(안정 정렬). 같은 날짜 안에서는 원래(파일) 순서 유지.
  kept.sort((a, b) => a.date.compareTo(b.date));

  // 연도별로 모으고 yyyyMMdd-NNN id 부여.
  final byYear = <int, List<Transaction>>{};
  var unmapped = 0;
  final dailyCounter = <String, int>{};
  for (final r in kept) {
    final categoryId = builder.categoryIdFor(r.file, r.code) ??
        uncategorizedIdFor(r.type);
    if (builder.categoryIdFor(r.file, r.code) == null) unmapped++;
    final dayKey = Transaction.formatDate(r.date).replaceAll('-', '');
    final n = (dailyCounter[dayKey] ?? 0) + 1;
    dailyCounter[dayKey] = n;
    final id = '$dayKey-${n.toString().padLeft(3, '0')}';
    final txn = Transaction(
      id: id,
      date: r.date,
      type: r.type,
      amount: r.amount,
      categoryId: categoryId,
      memo: r.memo,
      item: r.item,
    );
    byYear.putIfAbsent(r.date.year, () => []).add(txn);
  }

  // ── 3) 출력 ──
  final categories = builder.categories();
  final out = Directory(outDir);
  if (out.existsSync()) out.deleteSync(recursive: true);
  Directory('${out.path}/transactions').createSync(recursive: true);

  const encoder = JsonEncoder.withIndent('  ');
  File('${out.path}/categories.json').writeAsStringSync(
    encoder.convert(categories.map((c) => c.toJson()).toList()),
  );

  for (final year in byYear.keys.toList()..sort()) {
    final txns = byYear[year]!;
    final rows = <List<String>>[Transaction.csvHeader];
    rows.addAll(txns.map((t) => t.toCells()));
    File('${out.path}/transactions/$year.csv').writeAsStringSync(
      Csv.encode(rows),
    );
  }

  // ── 4) 검수 로그 ──
  _report(categories, byYear, dropped: dropped, unmapped: unmapped);
}

/// 카테고리 트리를 이름 기준으로 병합하며 (file,code)→소분류 id 매핑을 유지한다.
class _Builder {
  final _topId = <String, String>{}; // 'type|name' -> id
  final _subId = <String, String>{}; // 'type|topId|name' -> id
  final _byCode = <String, String>{}; // 'file|code' -> subId
  final _cats = <String, Category>{}; // id -> Category
  var _seq = 0;

  void registerCategory({
    required String file,
    required String code,
    required String type,
    required String topName,
    required String subName,
  }) {
    final topKey = '$type|$topName';
    final topId = _topId.putIfAbsent(topKey, () {
      final id = 'hm_${++_seq}';
      _cats[id] = Category(
        id: id,
        name: topName,
        type: type,
        sortOrder: (_topId.length + 1) * 10,
      );
      return id;
    });
    final subKey = '$type|$topId|$subName';
    final subId = _subId.putIfAbsent(subKey, () {
      final id = 'hm_${++_seq}';
      final siblings = _subId.keys.where((k) => k.startsWith('$type|$topId|'));
      _cats[id] = Category(
        id: id,
        name: subName,
        type: type,
        parentId: topId,
        sortOrder: (siblings.length + 1) * 10,
      );
      return id;
    });
    _byCode['$file|$code'] = subId;
  }

  String? categoryIdFor(String file, String code) => _byCode['$file|$code'];

  List<Category> categories() {
    final list = _cats.values.toList();
    // 미분류(type별) 추가 — 매핑 실패 거래의 안전망.
    list.add(uncategorizedCategory('expense'));
    list.add(uncategorizedCategory('income'));
    return list;
  }
}

class _Row {
  final DateTime date;
  final String type;
  final int amount;
  final String item;
  final String memo;
  final String code;
  final String file;
  _Row(this.date, this.type, this.amount, this.item, this.memo, this.code,
      this.file);

  String get dupKey => '${Transaction.formatDate(date)}|$type|$amount|$item';
}

/// 2컬럼 매핑 CSV(헤더 포함)를 Map으로 읽는다.
Map<String, String> _readKv(String path, String keyCol, String valCol) {
  final rows = Csv.decode(File(path).readAsStringSync());
  if (rows.isEmpty) return {};
  final header = rows.first;
  final ki = header.indexOf(keyCol);
  final vi = header.indexOf(valCol);
  final map = <String, String>{};
  for (final r in rows.skip(1)) {
    if (r.length <= ki || r.length <= vi) continue;
    map[r[ki]] = r[vi];
  }
  return map;
}

/// 내역 CSV → _Row 목록.
List<_Row> _readTxns(String path, String file) {
  final rows = Csv.decode(File(path).readAsStringSync());
  if (rows.isEmpty) return [];
  final h = rows.first;
  final di = h.indexOf('날짜');
  final ii = h.indexOf('품목');
  final inc = h.indexOf('수입');
  final exp = h.indexOf('지출');
  final ci = h.indexOf('계정코드');
  final mi = h.indexOf('메모');
  final out = <_Row>[];
  for (final r in rows.skip(1)) {
    if (r.length <= ci) continue;
    final date = _parseDate(r[di]);
    if (date == null) continue;
    final incStr = inc >= 0 && inc < r.length ? r[inc].trim() : '';
    final expStr = exp >= 0 && exp < r.length ? r[exp].trim() : '';
    final isIncome = incStr.isNotEmpty;
    final raw = isIncome ? incStr : expStr;
    final amount = double.tryParse(raw)?.round().abs() ?? 0;
    out.add(_Row(
      date,
      isIncome ? 'income' : 'expense',
      amount,
      ii >= 0 && ii < r.length ? r[ii].trim() : '',
      mi >= 0 && mi < r.length ? r[mi] : '',
      r[ci],
      file,
    ));
  }
  return out;
}

/// "MM/dd/yy 00:00:00" → DateTime(20yy, MM, dd). 실패하면 null.
DateTime? _parseDate(String s) {
  final datePart = s.trim().split(' ').first;
  final p = datePart.split('/');
  if (p.length != 3) return null;
  final mm = int.tryParse(p[0]);
  final dd = int.tryParse(p[1]);
  final yy = int.tryParse(p[2]);
  if (mm == null || dd == null || yy == null) return null;
  return DateTime(2000 + yy, mm, dd);
}

void _report(
  List<Category> categories,
  Map<int, List<Transaction>> byYear, {
  required int dropped,
  required int unmapped,
}) {
  var totalTxns = 0;
  var incomeSum = 0;
  var expenseSum = 0;
  var incomeCnt = 0;
  var expenseCnt = 0;
  final years = byYear.keys.toList()..sort();
  for (final y in years) {
    for (final t in byYear[y]!) {
      totalTxns++;
      if (t.isIncome) {
        incomeSum += t.amount;
        incomeCnt++;
      } else {
        expenseSum += t.amount;
        expenseCnt++;
      }
    }
  }
  final tops = categories.where((c) => c.isTopLevel).length;
  final subs = categories.length - tops;
  String won(int v) {
    final s = v.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  stdout.writeln('━━━━━━━━━━ 변환 결과 ━━━━━━━━━━');
  stdout.writeln('카테고리: 총 ${categories.length} (대분류 $tops, 소분류 $subs)');
  stdout.writeln('거래: 총 $totalTxns건 '
      '(수입 $incomeCnt / 지출 $expenseCnt)');
  stdout.writeln('  수입 합계: ${won(incomeSum)}원');
  stdout.writeln('  지출 합계: ${won(expenseSum)}원');
  stdout.writeln('  순액(수입-지출): ${won(incomeSum - expenseSum)}원');
  stdout.writeln('H2 중복 제거: $dropped건');
  stdout.writeln('카테고리 미매핑(미분류 처리): $unmapped건');
  stdout.writeln('── 연도별 건수 ──');
  for (final y in years) {
    stdout.writeln('  $y: ${byYear[y]!.length}');
  }
  stdout.writeln('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
}
