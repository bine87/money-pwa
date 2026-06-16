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
    paths = await AppPaths.forRoot('${tempDir.path}/money_data');
    service = BackupService(paths);
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  // root 아래에 샘플 data를 채운다.
  Future<void> seedData() async {
    await File(paths.categoriesFile).writeAsString('[{"id":"food"}]');
    await File(paths.transactionsFile(2026))
        .writeAsString('id,date\n1,2026-06-09');
  }

  group('파일명', () {
    test('backupFileName은 money_yyyyMMdd_HHmmss.zip', () {
      final name = BackupService.backupFileName(DateTime(2026, 6, 9, 8, 7, 6));
      expect(name, 'money_20260609_080706.zip');
    });

    test('safetyFileName은 safety_yyyyMMdd_HHmmss.zip', () {
      final name = BackupService.safetyFileName(DateTime(2026, 1, 2, 3, 4, 5));
      expect(name, 'safety_20260102_030405.zip');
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
    await File(paths.categoriesFile).writeAsString('[{"id":"changed"}]');
    final stale = paths.transactionsFile(2026);
    expect(await File(stale).exists(), isTrue);

    // 3. 복원.
    final safety = await service.restoreFromBytes(
      backupBytes,
      DateTime(2026, 6, 9, 12, 0, 0),
    );

    // 안전백업이 root 바깥에 생겼다.
    expect(await File(safety).exists(), isTrue);
    expect(safety, contains('safety_20260609_120000.zip'));
    expect(safety.startsWith(paths.rootPath), isFalse);

    // data가 백업 시점 내용으로 되돌아갔다.
    expect(await File(paths.categoriesFile).readAsString(), '[{"id":"food"}]');
    expect(await File(stale).readAsString(), 'id,date\n1,2026-06-09');
  });

  test('restore는 백업에 없던 기존 파일을 제거한다', () async {
    await seedData();
    final backupBytes = await service.packData();

    // 백업 이후 새 파일을 추가 → 복원하면 사라져야 한다.
    final extra = paths.transactionsFile(2099);
    await File(extra).writeAsString('id,date\n9,2099-01-01');

    await service.restoreFromBytes(backupBytes, DateTime(2026, 6, 9, 12, 0, 0));

    expect(await File(extra).exists(), isFalse);
    expect(await File(paths.transactionsFile(2026)).exists(), isTrue);
  });

  group('비밀번호 암호화', () {
    test('비밀번호를 주면 평문 백업과 다른(암호화된) zip이 된다', () async {
      await seedData();
      final plain = await service.packData();
      final encrypted = await service.packData(password: 'secret');

      // 같은 내용이라도 암호화하면 항목 바이트가 달라진다(평문 검색 불가).
      expect(encrypted, isNot(equals(plain)));

      // 디렉토리 헤더는 평문이라 파일명은 그대로 보인다.
      final names =
          ZipDecoder().decodeBytes(encrypted).files.map((f) => f.name).toSet();
      expect(names, contains('categories.json'));
    });

    test('빈 비밀번호는 암호화하지 않는다(평문 zip)', () async {
      await seedData();
      final empty = await service.packData(password: '');
      // 비밀번호 없이도 정상 디코드되어야 한다.
      final archive = ZipDecoder().decodeBytes(empty);
      expect(archive.files.where((f) => f.isFile), isNotEmpty);
    });

    test('암호화 백업을 같은 비밀번호로 복원하면 원래 내용으로 돌아온다', () async {
      await seedData();
      final backupBytes = await service.packData(password: 'secret');

      await File(paths.categoriesFile).writeAsString('[{"id":"changed"}]');

      await service.restoreFromBytes(
        backupBytes,
        DateTime(2026, 6, 9, 12, 0, 0),
        password: 'secret',
      );

      expect(await File(paths.categoriesFile).readAsString(), '[{"id":"food"}]');
      expect(
        await File(paths.transactionsFile(2026)).readAsString(),
        'id,date\n1,2026-06-09',
      );
    });

    test('암호화 백업을 비밀번호 없이/틀린 비밀번호로 복원하면 '
        'data를 건드리지 않고 throw한다', () async {
      await seedData();
      final backupBytes = await service.packData(password: 'secret');

      // 복원 대상 data를 바꿔두고, 복원이 실패해도 그대로 남는지 확인.
      await File(paths.categoriesFile).writeAsString('[{"id":"changed"}]');

      // (1) 비밀번호 누락
      await expectLater(
        service.restoreFromBytes(backupBytes, DateTime(2026, 6, 9)),
        throwsA(isA<FormatException>()),
      );
      // (2) 틀린 비밀번호
      await expectLater(
        service.restoreFromBytes(
          backupBytes,
          DateTime(2026, 6, 9),
          password: 'wrong',
        ),
        throwsA(isA<FormatException>()),
      );

      // 두 번 다 실패했으므로 data는 바꿔둔 내용 그대로여야 한다.
      expect(
        await File(paths.categoriesFile).readAsString(),
        '[{"id":"changed"}]',
      );
      // 파괴적 동작(_clearRoot/safety backup) 전에 막혔어야 한다.
      expect(await Directory(service.safetyBackupDir).exists(), isFalse);
    });
  });

  test('안전백업은 maxSafetyBackups개까지만 남기고 오래된 것부터 지운다', () async {
    await seedData();
    final backupBytes = await service.packData();

    // 최대치보다 2번 더 복원 → 매번 안전백업이 1개씩 생긴다.
    final total = BackupService.maxSafetyBackups + 2;
    for (var i = 0; i < total; i++) {
      // 분(minute)을 다르게 줘서 파일명(타임스탬프)이 겹치지 않게 한다.
      await service.restoreFromBytes(
        backupBytes,
        DateTime(2026, 1, 1, 0, i),
      );
    }

    final names = <String>[];
    await for (final e in Directory(service.safetyBackupDir).list()) {
      names.add(e.uri.pathSegments.last);
    }
    names.sort();

    // 정확히 최대 개수만 남는다.
    expect(names.length, BackupService.maxSafetyBackups);
    // 가장 오래된 2개(0분,1분)는 지워지고, 최신 것은 남아있다.
    expect(names, isNot(contains('safety_20260101_000000.zip')));
    expect(names, isNot(contains('safety_20260101_000100.zip')));
    expect(
      names,
      contains('safety_20260101_00${(total - 1).toString().padLeft(2, '0')}00.zip'),
    );
  });

  test('깨진 zip이면 throw하고 data를 건드리지 않는다', () async {
    await seedData();
    final before = await File(paths.categoriesFile).readAsString();

    await expectLater(
      service.restoreFromBytes(const [1, 2, 3, 4], DateTime(2026, 6, 9)),
      throwsA(anything),
    );

    // 데이터 그대로, 안전백업 디렉토리도 안 생김.
    expect(await File(paths.categoriesFile).readAsString(), before);
    expect(await Directory(service.safetyBackupDir).exists(), isFalse);
  });
}
