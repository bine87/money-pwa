import 'dart:convert';
import 'dart:io';

import '../models/ledger.dart';
import 'app_paths.dart';
import 'secret.dart';

/// 여러 장부(가계부)를 관리하는 저장소.
///
/// - 장부 목록: `money_data/ledgers.json` (id·이름·정렬순서)
/// - 활성 장부 id: `money_data/settings.json`의 `activeLedgerId`
/// - 각 장부 데이터: `money_data/ledgers/<id>/` (거래·카테고리)
///
/// 모든 장부가 root(money_data) 아래에 모여 있으므로, 백업 zip 하나에 전체
/// 장부가 함께 담기고 복원도 전체가 한 번에 이뤄진다.
class LedgerRepository {
  LedgerRepository(this.paths);

  /// money_data 루트를 가리키는 base 경로(특정 장부에 묶이지 않은 것).
  final AppPaths paths;

  /// 마이그레이션/최초 실행 시 만드는 기본 장부.
  static const defaultId = 'default';
  static const defaultName = '기본 가계부';

  /// 장부 목록을 sortOrder 오름차순으로 읽어온다. 파일이 없으면 빈 리스트.
  Future<List<Ledger>> load() async {
    final file = paths.ledgersFile;
    if (!await file.exists()) return [];
    final decoded = jsonDecode(await file.readAsString()) as List<dynamic>;
    final ledgers = decoded
        .map((e) => Ledger.fromJson(e as Map<String, dynamic>))
        .toList();
    ledgers.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return ledgers;
  }

  /// 장부 목록을 ledgers.json에 저장한다.
  Future<void> save(List<Ledger> ledgers) async {
    const encoder = JsonEncoder.withIndent('  ');
    final jsonList = ledgers.map((l) => l.toJson()).toList();
    await paths.ledgersFile.writeAsString(encoder.convert(jsonList));
  }

  /// 앱 시작/복원 직후 호출한다.
  ///
  /// 1. 장부가 하나도 없으면 기본 장부를 만든다. 이때 옛 단일 장부 레이아웃
  ///    (`money_data/transactions`, `money_data/categories.json`)이 있으면
  ///    기본 장부 폴더로 옮겨 하위호환을 지킨다.
  /// 2. 모든 장부의 데이터 디렉토리를 보장한다.
  /// 3. 활성 장부가 목록에 없으면 첫 장부로 맞춘다.
  ///
  /// 정렬된 장부 목록을 돌려준다.
  Future<List<Ledger>> ensureInitialized() async {
    await paths.ensureBaseDirectories();
    var ledgers = await load();
    if (ledgers.isEmpty) {
      await _migrateLegacyOrCreateDefault();
      ledgers = await load();
    }
    for (final l in ledgers) {
      await paths.forLedger(l.id).ensureDirectories();
    }
    final active = await activeId();
    if (!ledgers.any((l) => l.id == active)) {
      await setActive(ledgers.first.id);
    }
    return ledgers;
  }

  /// 옛 레이아웃이 있으면 기본 장부로 옮기고, 없으면 빈 기본 장부를 만든다.
  Future<void> _migrateLegacyOrCreateDefault() async {
    // ledgerId 없는 base paths의 데이터 경로 = 옛 단일 장부 위치.
    final legacyCategories = paths.categoriesFile; // money_data/categories.json
    final legacyTxnsDir = paths.transactionsDir; // money_data/transactions
    final dest = paths.forLedger(defaultId);
    await dest.ensureDirectories();

    if (await legacyCategories.exists()) {
      await legacyCategories.rename(dest.categoriesFile.path);
    }
    if (await legacyTxnsDir.exists()) {
      await for (final entity in legacyTxnsDir.list()) {
        if (entity is File && entity.path.endsWith('.csv')) {
          final name = entity.uri.pathSegments.last;
          await entity.rename('${dest.transactionsDir.path}/$name');
        }
      }
      // 비워진 옛 transactions 디렉토리는 정리한다(ledgers/ 와 헷갈리지 않게).
      if (await legacyTxnsDir.list().isEmpty) {
        await legacyTxnsDir.delete();
      }
    }

    await save(const [Ledger(id: defaultId, name: defaultName, sortOrder: 10)]);
    await setActive(defaultId);
  }

  /// 새 장부를 추가하고 그 데이터 디렉토리를 만든다. 추가된 장부를 돌려준다.
  ///
  /// [password]가 비어있지 않으면 그 장부는 비밀번호로 잠긴다(난독화해 저장).
  Future<Ledger> add(String name, {String password = ''}) async {
    final ledgers = await load();
    final maxOrder = ledgers.fold<int>(
      0,
      (m, l) => l.sortOrder > m ? l.sortOrder : m,
    );
    final ledger = Ledger(
      id: _newId(ledgers.map((l) => l.id).toSet()),
      name: name.trim(),
      sortOrder: maxOrder + 10,
      password: Secret.obfuscate(password),
    );
    await paths.forLedger(ledger.id).ensureDirectories();
    await save([...ledgers, ledger]);
    return ledger;
  }

  /// [ledger]의 비밀번호가 [plain]과 일치하는지. 비번 없는 장부는 항상 true.
  bool verify(Ledger ledger, String plain) {
    if (!ledger.hasPassword) return true;
    return Secret.deobfuscate(ledger.password) == plain;
  }

  /// 장부 순서를 [orderedIds] 순서대로 다시 매긴다(sortOrder를 10 단위로 재할당).
  /// [orderedIds]에 빠진 장부가 있으면 그 뒤에 기존 순서를 유지해 붙인다(안전).
  Future<void> reorder(List<String> orderedIds) async {
    final ledgers = await load();
    final byId = {for (final l in ledgers) l.id: l};
    final reordered = <Ledger>[];
    var order = 10;
    for (final id in orderedIds) {
      final ledger = byId.remove(id);
      if (ledger == null) continue;
      reordered.add(ledger.copyWith(sortOrder: order));
      order += 10;
    }
    // orderedIds에 없던 장부(있다면)는 기존 정렬 순서대로 뒤에 붙인다.
    for (final ledger in byId.values) {
      reordered.add(ledger.copyWith(sortOrder: order));
      order += 10;
    }
    await save(reordered);
  }

  /// 장부 이름을 바꾼다.
  Future<void> rename(String id, String name) async {
    final ledgers = await load();
    final index = ledgers.indexWhere((l) => l.id == id);
    if (index < 0) return;
    ledgers[index] = ledgers[index].copyWith(name: name.trim());
    await save(ledgers);
  }

  /// 메인 화면 좌우 슬라이드 순환에 이 장부를 포함할지 설정한다.
  Future<void> setSwipeEnabled(String id, bool enabled) async {
    final ledgers = await load();
    final index = ledgers.indexWhere((l) => l.id == id);
    if (index < 0) return;
    ledgers[index] = ledgers[index].copyWith(swipeEnabled: enabled);
    await save(ledgers);
  }

  /// 장부의 비밀번호를 [plain]으로 설정한다(난독화해 저장).
  /// 빈 문자열이면 잠금을 해제한다(비밀번호 추가·변경·삭제를 모두 처리).
  Future<void> setPassword(String id, String plain) async {
    final ledgers = await load();
    final index = ledgers.indexWhere((l) => l.id == id);
    if (index < 0) return;
    ledgers[index] = ledgers[index].copyWith(
      password: Secret.obfuscate(plain),
    );
    await save(ledgers);
  }

  /// 장부와 그 데이터 폴더를 통째로 지운다.
  ///
  /// 마지막 한 개 장부는 지울 수 없다(`false` 반환). 활성 장부를 지우면
  /// 남은 첫 장부를 활성으로 맞춘다. 삭제에 성공하면 `true`.
  Future<bool> delete(String id) async {
    final ledgers = await load();
    if (ledgers.length <= 1) return false;
    final remaining = ledgers.where((l) => l.id != id).toList();
    if (remaining.length == ledgers.length) return false; // 없는 id
    await save(remaining);
    final dir = paths.forLedger(id).dataDir;
    if (await dir.exists()) await dir.delete(recursive: true);
    if (await activeId() == id) await setActive(remaining.first.id);
    return true;
  }

  /// 모든 장부·거래·카테고리·설정을 영구 삭제하고 빈 기본 장부 하나만 남긴다.
  ///
  /// money_data 루트 아래의 모든 내용(ledgers.json·settings.json·ledgers/)을
  /// 지운 뒤 [ensureInitialized]로 빈 기본 장부를 새로 만든다.
  /// 되돌릴 수 없다.
  Future<void> resetAll() async {
    if (await paths.root.exists()) {
      await for (final entity in paths.root.list()) {
        await entity.delete(recursive: true);
      }
    }
    await ensureInitialized();
  }

  /// 활성 장부 id. settings.json에 없거나 유효하지 않으면 첫 장부 id로 대체한다.
  Future<String> activeId() async {
    final file = paths.settingsFile;
    if (await file.exists()) {
      try {
        final map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        final id = map['activeLedgerId'];
        if (id is String && id.isNotEmpty) return id;
      } catch (_) {
        // settings.json이 깨졌으면 무시하고 첫 장부로 대체한다.
      }
    }
    final ledgers = await load();
    return ledgers.isEmpty ? defaultId : ledgers.first.id;
  }

  /// 활성 장부 id를 settings.json에 기록한다(다른 설정 키는 보존).
  Future<void> setActive(String id) async {
    final file = paths.settingsFile;
    var map = <String, dynamic>{};
    if (await file.exists()) {
      try {
        map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      } catch (_) {
        map = <String, dynamic>{};
      }
    }
    map['activeLedgerId'] = id;
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString(encoder.convert(map));
  }

  /// 기존 id와 겹치지 않는 새 장부 id를 만든다.
  String _newId(Set<String> used) {
    final base = 'ledger_${DateTime.now().microsecondsSinceEpoch}';
    var id = base;
    var n = 0;
    while (used.contains(id)) {
      n++;
      id = '${base}_$n';
    }
    return id;
  }
}
