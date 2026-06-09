import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money/data/app_paths.dart';
import 'package:money/data/ledger_repository.dart';

void main() {
  late Directory tempDir;
  late AppPaths paths;
  late LedgerRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('money_ledger_test');
    // forRoot는 ledgerId 없는 base paths(= money_data 루트)를 만든다.
    paths = await AppPaths.forRoot(tempDir);
    repo = LedgerRepository(paths);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('빈 상태에서 ensureInitialized하면 기본 장부 한 개를 만든다', () async {
    final ledgers = await repo.ensureInitialized();
    expect(ledgers, hasLength(1));
    expect(ledgers.single.id, LedgerRepository.defaultId);
    expect(ledgers.single.name, LedgerRepository.defaultName);
    expect(await repo.activeId(), LedgerRepository.defaultId);
    // 기본 장부 데이터 디렉토리가 생성됐다.
    expect(
      await Directory('${tempDir.path}/ledgers/default/transactions').exists(),
      isTrue,
    );
  });

  test('옛 단일 장부 레이아웃을 기본 장부 폴더로 마이그레이션한다', () async {
    // 옛 레이아웃: money_data/categories.json + transactions/2024.csv
    await File('${tempDir.path}/categories.json').writeAsString('[]');
    final txnsDir = Directory('${tempDir.path}/transactions');
    await txnsDir.create(recursive: true);
    await File('${txnsDir.path}/2024.csv').writeAsString('id,date\n');

    await repo.ensureInitialized();

    final dest = '${tempDir.path}/ledgers/default';
    expect(await File('$dest/categories.json').exists(), isTrue);
    expect(await File('$dest/transactions/2024.csv').exists(), isTrue);
    // 옛 위치는 정리됐다.
    expect(await File('${tempDir.path}/categories.json').exists(), isFalse);
    expect(await txnsDir.exists(), isFalse);
  });

  test('add는 새 장부와 데이터 디렉토리를 만든다', () async {
    await repo.ensureInitialized();
    final added = await repo.add('용돈 가계부');
    final ledgers = await repo.load();
    expect(ledgers, hasLength(2));
    expect(ledgers.any((l) => l.id == added.id && l.name == '용돈 가계부'), isTrue);
    expect(
      await paths.forLedger(added.id).transactionsDir.exists(),
      isTrue,
    );
  });

  test('rename은 이름만 바꾼다', () async {
    await repo.ensureInitialized();
    await repo.rename(LedgerRepository.defaultId, '생활비');
    final ledgers = await repo.load();
    expect(ledgers.single.name, '생활비');
  });

  test('delete는 장부와 데이터 폴더를 지우고, 마지막 한 개는 못 지운다', () async {
    await repo.ensureInitialized();
    final extra = await repo.add('용돈');
    final dir = paths.forLedger(extra.id).dataDir;
    expect(await dir.exists(), isTrue);

    expect(await repo.delete(extra.id), isTrue);
    expect(await dir.exists(), isFalse);
    expect((await repo.load()), hasLength(1));

    // 마지막 한 개는 삭제 불가.
    expect(await repo.delete(LedgerRepository.defaultId), isFalse);
    expect((await repo.load()), hasLength(1));
  });

  test('활성 장부를 지우면 남은 첫 장부로 활성이 바뀐다', () async {
    await repo.ensureInitialized();
    final extra = await repo.add('용돈');
    await repo.setActive(extra.id);
    expect(await repo.activeId(), extra.id);

    await repo.delete(extra.id);
    expect(await repo.activeId(), LedgerRepository.defaultId);
  });

  test('비밀번호 있는 장부는 hasPassword=true, verify로만 검증된다', () async {
    await repo.ensureInitialized();
    final locked = await repo.add('비밀 장부', password: '1234');
    expect(locked.hasPassword, isTrue);
    // 저장 파일에 평문이 그대로 들어가지 않는다.
    expect(locked.password, isNot('1234'));

    final reloaded = (await repo.load()).firstWhere((l) => l.id == locked.id);
    expect(repo.verify(reloaded, '1234'), isTrue);
    expect(repo.verify(reloaded, 'wrong'), isFalse);
  });

  test('비밀번호 없는 장부는 verify가 항상 true', () async {
    await repo.ensureInitialized();
    final open = await repo.add('공개 장부');
    expect(open.hasPassword, isFalse);
    expect(repo.verify(open, ''), isTrue);
    expect(repo.verify(open, 'anything'), isTrue);
  });
}
