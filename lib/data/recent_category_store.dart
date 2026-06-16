import 'dart:convert';

import 'app_paths.dart';
import 'fs/fs.dart';

/// 장부별·구분별 "최근 사용한 카테고리"를 기억하는 로컬 전용 저장소.
///
/// money_data 바깥의 작은 JSON 파일에 보관하므로 백업/복원·데이터 초기화의
/// 영향을 받지 않는다. 거래 추가 화면에서 카테고리 기본 선택을 채우는 용도라
/// 값이 부정확하거나 없어도 동작에는 지장이 없다(읽기/쓰기 실패는 무시).
///
/// 구조: `{ "<ledgerId>": { "expense": "<catId>", "income": "<catId>" } }`
class RecentCategoryStore {
  RecentCategoryStore(this.paths);

  final AppPaths paths;

  String get _ledgerKey => paths.ledgerId ?? '_root';

  Future<Map<String, dynamic>> _readAll() async {
    final text = await fs.readString(paths.recentCategoryFile);
    if (text == null) return {};
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {}; // 손상돼도 무시하고 빈 기록으로 시작
    }
  }

  /// 현재 장부의 `{구분: 카테고리id}` 기록을 읽는다.
  Future<Map<String, String>> load() async {
    final entry = (await _readAll())[_ledgerKey];
    if (entry is! Map) return {};
    return {
      for (final e in entry.entries)
        if (e.value is String) e.key.toString(): e.value as String,
    };
  }

  /// 현재 장부에서 [type] 구분의 최근 카테고리를 [categoryId]로 기록한다.
  Future<void> save(String type, String categoryId) async {
    try {
      final all = await _readAll();
      final entry = all[_ledgerKey] is Map
          ? Map<String, dynamic>.from(all[_ledgerKey] as Map)
          : <String, dynamic>{};
      entry[type] = categoryId;
      all[_ledgerKey] = entry;
      await fs.writeString(paths.recentCategoryFile, jsonEncode(all));
    } catch (_) {
      // 기록 실패는 무시 — 다음 저장 때 다시 시도된다.
    }
  }
}
