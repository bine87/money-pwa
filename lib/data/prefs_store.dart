import 'dart:convert';

import 'app_paths.dart';
import 'fs/fs.dart';

/// 백업·복원에 포함되지 않는 로컬 전용 UI 환경설정 저장소.
///
/// money_data 바깥의 작은 JSON 파일에 둬서, 기기마다 독립적이고 데이터
/// 백업/복원·초기화의 영향을 받지 않는다. 화면 표시 옵션처럼 값이 없거나
/// 부정확해도 동작에 지장 없는 설정만 둔다(읽기/쓰기 실패는 무시).
class PrefsStore {
  PrefsStore(this.paths);

  final AppPaths paths;

  Future<Map<String, dynamic>> _readAll() async {
    final text = await fs.readString(paths.prefsFile);
    if (text == null) return {};
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {}; // 손상돼도 무시하고 기본값으로 시작
    }
  }

  Future<void> _write(String key, Object value) async {
    try {
      final all = await _readAll();
      all[key] = value;
      await fs.writeString(paths.prefsFile, jsonEncode(all));
    } catch (_) {
      // 기록 실패는 무시 — 다음 저장 때 다시 시도된다.
    }
  }

  /// 상단 요약을 만원 단위로 볼지 여부(기본 false).
  Future<bool> loadManWon() async {
    final v = (await _readAll())['manWonUnit'];
    return v is bool ? v : false;
  }

  /// 만원 단위 보기 설정을 저장한다.
  Future<void> saveManWon(bool value) => _write('manWonUnit', value);
}
