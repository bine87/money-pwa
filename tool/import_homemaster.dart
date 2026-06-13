// 일회성 이관 도구: 홈마스터 가계부(.mdb)에서 mdb-export로 뽑은 CSV들을
// 새 앱의 money_data 구조(장부별 categories.json + 연도별 거래 CSV)로 변환하고,
// 복원용 zip까지 만든다.
//
// 사용법:
//   dart run tool/import_homemaster.dart [<dump_dir>] [<out_dir>]
//   기본값: dump=/tmp/hm_dump  out=/tmp/new_ledger
//
// 입력(각 파일별로): <dump>/<file>__계정분류.csv, __계정과목.csv, __내역.csv
// 출력:
//   <out>/money_data/ledgers.json, settings.json,
//   <out>/money_data/ledgers/<id>/categories.json, transactions/<year>.csv
//   <out>/money_backup_imported.zip   (money_data 내용을 상대경로로 담은 복원 zip)
//
// 설계:
//   - 소스 .mdb 파일 하나 = 독립 장부 하나. 파일 간 중복 제거(dedup) 안 한다.
//   - 계정분류(설명) → 대분류, 계정과목 → 소분류. 타입은 계정코드 첫 글자(0=수입, 그외=지출).
//     카테고리는 (장부 안에서) 이름 기준 병합: 대분류=(type,name), 소분류=(type,대분류id,name).
//   - 거래: 날짜 MM/dd/yy → 20yy년. 금액은 수입/지출 컬럼 중 채워진 쪽의 절댓값 정수.
//     날짜 오름차순 정렬 후 연도별로 yyyyMMdd-NNN id 부여.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:money/data/csv.dart';
import 'package:money/data/default_categories.dart';
import 'package:money/data/secret.dart';
import 'package:money/models/category.dart';
import 'package:money/models/ledger.dart';
import 'package:money/models/transaction.dart';

/// 소스 파일 → 장부 매핑. 순서가 곧 ledgers.json 정렬 순서(sortOrder 10단위).
/// active(기본) 장부는 [LedgerSpec.active]가 true인 항목.
class LedgerSpec {
  final String file; // 덤프 파일 prefix
  final String id; // 장부 id
  final String name; // 장부 이름(한글)
  final String password; // 평문 비밀번호('' = 없음)
  final bool active; // 기본/활성 장부 여부
  const LedgerSpec(this.file, this.id, this.name,
      {this.password = '', this.active = false});
}

const specs = <LedgerSpec>[
  // 아저씨 가계부 = 기본/활성 장부 (id 'default' — 앱의 기본 장부 자리).
  LedgerSpec('homemaster5', 'default', '아저씨 가계부', active: true),
  LedgerSpec('homemaster4', 'ledger_hm4', '총각가계부'),
  LedgerSpec('homemaster2', 'ledger_hm2', '알바', password: '00'),
];

void main(List<String> args) {
  final dumpDir = args.isNotEmpty ? args[0] : '/tmp/hm_dump';
  final outDir = args.length > 1 ? args[1] : '/tmp/new_ledger';

  final dataRoot = Directory('$outDir/money_data');
  if (dataRoot.existsSync()) dataRoot.deleteSync(recursive: true);
  dataRoot.createSync(recursive: true);

  final ledgers = <Ledger>[];
  final reports = <String>[];
  var order = 10;

  for (final spec in specs) {
    final built = _buildLedger(dumpDir, spec.file);
    final ledgerDir = Directory('${dataRoot.path}/ledgers/${spec.id}');
    Directory('${ledgerDir.path}/transactions').createSync(recursive: true);

    const encoder = JsonEncoder.withIndent('  ');
    File('${ledgerDir.path}/categories.json').writeAsStringSync(
      encoder.convert(built.categories.map((c) => c.toJson()).toList()),
    );
    for (final year in built.byYear.keys.toList()..sort()) {
      final rows = <List<String>>[Transaction.csvHeader];
      rows.addAll(built.byYear[year]!.map((t) => t.toCells()));
      File('${ledgerDir.path}/transactions/$year.csv')
          .writeAsStringSync(Csv.encode(rows));
    }

    ledgers.add(Ledger(
      id: spec.id,
      name: spec.name,
      sortOrder: order,
      password: Secret.obfuscate(spec.password),
    ));
    order += 10;
    reports.add(_report(spec, built));
  }

  // ── ledgers.json / settings.json ──
  const encoder = JsonEncoder.withIndent('  ');
  File('${dataRoot.path}/ledgers.json')
      .writeAsStringSync(encoder.convert(ledgers.map((l) => l.toJson()).toList()));
  final active = specs.firstWhere((s) => s.active).id;
  File('${dataRoot.path}/settings.json')
      .writeAsStringSync(encoder.convert({'activeLedgerId': active}));

  // ── 복원 zip (money_data 내용을 상대경로로) ──
  final zipPath = '$outDir/money_backup_imported.zip';
  _zipDir(dataRoot, zipPath);

  // ── 검수 로그 ──
  for (final r in reports) {
    stdout.writeln(r);
  }
  stdout.writeln('기본(활성) 장부: $active');
  stdout.writeln('money_data: ${dataRoot.path}');
  stdout.writeln('복원 zip: $zipPath');
}

class _Built {
  final List<Category> categories;
  final Map<int, List<Transaction>> byYear;
  final int unmapped;
  _Built(this.categories, this.byYear, this.unmapped);
}

/// 파일 하나 → 독립 장부(카테고리 + 연도별 거래). 파일 간 dedup 없음.
_Built _buildLedger(String dumpDir, String file) {
  // 카테고리 빌드
  final builder = _Builder();
  final classes = _readKv('$dumpDir/${file}__계정분류.csv', '계정분류', '설명');
  final subjects = _readKv('$dumpDir/${file}__계정과목.csv', '계정코드', '계정과목');
  for (final entry in subjects.entries) {
    final code = entry.key;
    final groupKey = code.isEmpty ? '?' : code[0];
    final type = groupKey == '0' ? 'income' : 'expense';
    final topName = classes[groupKey] ?? (type == 'income' ? '수입' : '기타');
    builder.registerCategory(
      code: code,
      type: type,
      topName: topName,
      subName: entry.value,
    );
  }

  // 거래 빌드 (날짜순, 연도별 yyyyMMdd-NNN)
  final rows = _readTxns('$dumpDir/${file}__내역.csv')
    ..sort((a, b) => a.date.compareTo(b.date));
  final byYear = <int, List<Transaction>>{};
  var unmapped = 0;
  final dailyCounter = <String, int>{};
  for (final r in rows) {
    final mapped = builder.categoryIdFor(r.code);
    final categoryId = mapped ?? uncategorizedIdFor(r.type);
    if (mapped == null) unmapped++;
    final dayKey = Transaction.formatDate(r.date).replaceAll('-', '');
    final n = (dailyCounter[dayKey] ?? 0) + 1;
    dailyCounter[dayKey] = n;
    byYear.putIfAbsent(r.date.year, () => []).add(Transaction(
          id: '$dayKey-${n.toString().padLeft(3, '0')}',
          date: r.date,
          type: r.type,
          amount: r.amount,
          categoryId: categoryId,
          memo: r.memo,
          item: r.item,
        ));
  }
  return _Built(builder.categories(), byYear, unmapped);
}

/// 한 장부 안에서 카테고리 트리를 이름 기준 병합하며 code→소분류 id 매핑 유지.
class _Builder {
  final _topId = <String, String>{}; // 'type|name' -> id
  final _subId = <String, String>{}; // 'type|topId|name' -> id
  final _byCode = <String, String>{}; // code -> subId
  final _cats = <String, Category>{}; // id -> Category
  var _seq = 0;

  void registerCategory({
    required String code,
    required String type,
    required String topName,
    required String subName,
  }) {
    final topId = _topId.putIfAbsent('$type|$topName', () {
      final id = 'hm_${++_seq}';
      _cats[id] = Category(
        id: id,
        name: topName,
        type: type,
        sortOrder: (_topId.length + 1) * 10,
      );
      return id;
    });
    final subId = _subId.putIfAbsent('$type|$topId|$subName', () {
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
    _byCode[code] = subId;
  }

  String? categoryIdFor(String code) => _byCode[code];

  List<Category> categories() => [
        ..._cats.values,
        uncategorizedCategory('expense'),
        uncategorizedCategory('income'),
      ];
}

class _Row {
  final DateTime date;
  final String type;
  final int amount;
  final String item;
  final String memo;
  final String code;
  _Row(this.date, this.type, this.amount, this.item, this.memo, this.code);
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
List<_Row> _readTxns(String path) {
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
    ));
  }
  return out;
}

/// "MM/dd/yy 00:00:00" → DateTime(20yy, MM, dd). 실패하면 null.
DateTime? _parseDate(String s) {
  final p = s.trim().split(' ').first.split('/');
  if (p.length != 3) return null;
  final mm = int.tryParse(p[0]);
  final dd = int.tryParse(p[1]);
  final yy = int.tryParse(p[2]);
  if (mm == null || dd == null || yy == null) return null;
  return DateTime(2000 + yy, mm, dd);
}

/// 디렉토리 내용을 상대경로 그대로 zip으로 묶는다(backup_service와 동일 포맷).
void _zipDir(Directory dir, String zipPath) {
  final archive = Archive();
  final rootPath = dir.path;
  for (final entity in dir.listSync(recursive: true)) {
    if (entity is! File) continue;
    var rel = entity.path.substring(rootPath.length);
    if (rel.startsWith('/') || rel.startsWith('\\')) rel = rel.substring(1);
    rel = rel.replaceAll('\\', '/');
    final bytes = entity.readAsBytesSync();
    archive.addFile(ArchiveFile(rel, bytes.length, bytes));
  }
  final encoded = ZipEncoder().encode(archive);
  File(zipPath).writeAsBytesSync(encoded);
}

String _report(LedgerSpec spec, _Built built) {
  var totalTxns = 0, incomeSum = 0, expenseSum = 0, incomeCnt = 0, expenseCnt = 0;
  final years = built.byYear.keys.toList()..sort();
  for (final y in years) {
    for (final t in built.byYear[y]!) {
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
  final tops = built.categories.where((c) => c.isTopLevel).length;
  final subs = built.categories.length - tops;
  String won(int v) {
    final s = v.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  final b = StringBuffer();
  b.writeln('━━━━━━ ${spec.name} (${spec.file}'
      '${spec.password.isNotEmpty ? ', 비번 ${spec.password}' : ''}'
      '${spec.active ? ', 기본' : ''}) ━━━━━━');
  b.writeln('  카테고리: ${built.categories.length} (대 $tops / 소 $subs)');
  b.writeln('  거래: $totalTxns건 (수입 $incomeCnt / 지출 $expenseCnt)');
  b.writeln('  수입 합계: ${won(incomeSum)}원');
  b.writeln('  지출 합계: ${won(expenseSum)}원');
  b.writeln('  미매핑(미분류): ${built.unmapped}건');
  b.write('  연도별: ${years.map((y) => '$y(${built.byYear[y]!.length})').join(', ')}');
  return b.toString();
}
