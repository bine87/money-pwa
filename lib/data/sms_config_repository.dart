import 'dart:convert';

import '../models/sms_config.dart';
import 'app_paths.dart';
import 'fs/fs.dart';

/// 장부별 SMS 자동 등록 설정을 `sms_config.json`에 저장하는 저장소.
///
/// 파일은 `money_data/` 루트 하위라 백업·복원에 함께 포함된다.
/// 구조: `{ "<ledgerId>": { enabled, whitelist, blacklist, senderFilters } }`.
/// 손상되거나 없으면 빈 설정으로 시작한다(읽기 실패는 무시).
class SmsConfigRepository {
  SmsConfigRepository(this.paths);

  final AppPaths paths;

  /// 모든 장부의 설정을 읽는다(없는 장부는 키가 없을 뿐).
  Future<Map<String, SmsLedgerConfig>> loadAll() async {
    final text = await fs.readString(paths.smsConfigFile);
    if (text == null) return {};
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return {};
      return decoded.map(
        (key, value) => MapEntry(
          key.toString(),
          SmsLedgerConfig.fromJson((value as Map).cast<String, dynamic>()),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  /// 한 장부의 설정. 없으면 기본값(비활성, 빈 필터).
  Future<SmsLedgerConfig> configFor(String ledgerId) async {
    final all = await loadAll();
    return all[ledgerId] ?? const SmsLedgerConfig();
  }

  /// 한 장부의 설정을 저장한다(나머지 장부 설정은 보존).
  Future<void> save(String ledgerId, SmsLedgerConfig config) async {
    final all = await loadAll();
    all[ledgerId] = config;
    final map = all.map((key, value) => MapEntry(key, value.toJson()));
    const encoder = JsonEncoder.withIndent('  ');
    await fs.writeString(paths.smsConfigFile, encoder.convert(map));
  }
}
