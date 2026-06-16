import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money/data/app_paths.dart';
import 'package:money/data/sms_config_repository.dart';
import 'package:money/models/sms_config.dart';

void main() {
  late Directory tempDir;
  late SmsConfigRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('money_sms_config_test');
    final paths = await AppPaths.forRoot(tempDir.path);
    repo = SmsConfigRepository(paths);
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('파일이 없으면 기본 설정을 돌려준다', () async {
    final cfg = await repo.configFor('default');
    expect(cfg.enabled, false);
    expect(cfg.whitelist, isEmpty);
  });

  test('저장/로드 왕복', () async {
    const cfg = SmsLedgerConfig(
      enabled: true,
      whitelist: ['현대카드 the Red 승인'],
      senderFilters: ['1577'],
    );
    await repo.save('home', cfg);

    final loaded = await repo.configFor('home');
    expect(loaded.enabled, true);
    expect(loaded.whitelist, ['현대카드 the Red 승인']);
    expect(loaded.senderFilters, ['1577']);
  });

  test('한 장부 저장이 다른 장부 설정을 보존한다', () async {
    await repo.save('a', const SmsLedgerConfig(enabled: true));
    await repo.save('b', const SmsLedgerConfig(blacklist: ['해외']));

    final all = await repo.loadAll();
    expect(all['a']!.enabled, true);
    expect(all['b']!.blacklist, ['해외']);
  });
}
