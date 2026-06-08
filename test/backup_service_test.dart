import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money/data/app_paths.dart';
import 'package:money/data/backup_service.dart';

void main() {
  late Directory tempDir;
  late AppPaths paths;
  late BackupService service;

  setUp(() async {
    // root는 임시 디렉토리 하위 money_data로 둔다(안전백업이 그 옆에 생기도록).
    tempDir = await Directory.systemTemp.createTemp('money_backup_test');
    paths = await AppPaths.forRoot(Directory('${tempDir.path}/money_data'));
    service = BackupService(paths);
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  // root 아래에 샘플 data를 채운다.
  Future<void> seedData() async {
    await paths.categoriesFile.writeAsString('[{"id":"food"}]');
    await paths.transactionsFile(2026).writeAsString('id,date\n1,2026-06-09');
  }

  group('파일명', () {
    test('backupFileName은 money_backup_yyyyMMdd_HHmmss.zip', () {
      final name = BackupService.backupFileName(DateTime(2026, 6, 9, 8, 7, 6));
      expect(name, 'money_backup_20260609_080706.zip');
    });

    test('safetyFileName은 safety_backup_yyyyMMdd_HHmmss.zip', () {
      final name = BackupService.safetyFileName(DateTime(2026, 1, 2, 3, 4, 5));
      expect(name, 'safety_backup_20260102_030405.zip');
    });
  });

  test('packData는 data 폴더 전체를 상대경로로 zip에 담는다', () async {
    await seedData();
    final bytes = await service.packData();
    final archive = ZipDecoder().decodeBytes(bytes);
    final names = archive.files.map((f) => f.name).toSet();
    expect(names, contains('categories.json'));
    expect(names, contains('transactions/2026.csv'));
  });

  test('restore는 안전백업을 남기고 data를 zip 내용으로 교체한다', () async {
    // 1. 원본 data를 만들고 백업 zip 생성.
    await seedData();
    final backupBytes = await service.packData();

    // 2. data를 다른 내용으로 바꾼다(복원이 이걸 덮어써야 함).
    await paths.categoriesFile.writeAsString('[{"id":"changed"}]');
    final stale = paths.transactionsFile(2026);
    expect(await stale.exists(), isTrue);

    // 3. 복원.
    final safety = await service.restoreFromBytes(
      backupBytes,
      DateTime(2026, 6, 9, 12, 0, 0),
    );

    // 안전백업이 root 바깥에 생겼다.
    expect(await safety.exists(), isTrue);
    expect(safety.path, contains('safety_backup_20260609_120000.zip'));
    expect(safety.path.startsWith(paths.root.path), isFalse);

    // data가 백업 시점 내용으로 되돌아갔다.
    expect(await paths.categoriesFile.readAsString(), '[{"id":"food"}]');
    expect(await stale.readAsString(), 'id,date\n1,2026-06-09');
  });

  test('restore는 백업에 없던 기존 파일을 제거한다', () async {
    await seedData();
    final backupBytes = await service.packData();

    // 백업 이후 새 파일을 추가 → 복원하면 사라져야 한다.
    final extra = paths.transactionsFile(2099);
    await extra.writeAsString('id,date\n9,2099-01-01');

    await service.restoreFromBytes(backupBytes, DateTime(2026, 6, 9, 12, 0, 0));

    expect(await extra.exists(), isFalse);
    expect(await paths.transactionsFile(2026).exists(), isTrue);
  });

  test('깨진 zip이면 throw하고 data를 건드리지 않는다', () async {
    await seedData();
    final before = await paths.categoriesFile.readAsString();

    await expectLater(
      service.restoreFromBytes(const [1, 2, 3, 4], DateTime(2026, 6, 9)),
      throwsA(anything),
    );

    // 데이터 그대로, 안전백업 디렉토리도 안 생김.
    expect(await paths.categoriesFile.readAsString(), before);
    expect(await service.safetyBackupDir.exists(), isFalse);
  });
}
