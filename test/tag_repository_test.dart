import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money/data/app_paths.dart';
import 'package:money/data/tag_repository.dart';

void main() {
  late Directory tempDir;
  late TagRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('money_tag_test');
    final paths = await AppPaths.forRoot(tempDir.path);
    repo = TagRepository(paths);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('TagRepository', () {
    test('파일이 없으면 기본 태그로 생성한다', () async {
      expect(await File(repo.paths.tagsFile).exists(), false);

      final loaded = await repo.load();

      expect(loaded, defaultTags);
      expect(await File(repo.paths.tagsFile).exists(), true);
    });

    test('add는 새 태그를 추가한다', () async {
      final tags = await repo.add('새태그');
      expect(tags.contains('새태그'), true);

      final reloaded = await repo.load();
      expect(reloaded.contains('새태그'), true);
    });

    test('add는 중복·공백을 무시한다', () async {
      final base = await repo.load();
      final dup = await repo.add('생활카드');
      expect(dup.length, base.length);

      final blank = await repo.add('   ');
      expect(blank.length, base.length);
    });

    test('add는 앞뒤 공백을 제거한다', () async {
      final tags = await repo.add('  공백태그  ');
      expect(tags.contains('공백태그'), true);
    });

    test('remove는 태그를 삭제한다', () async {
      final tags = await repo.remove('생활카드');
      expect(tags.contains('생활카드'), false);

      final reloaded = await repo.load();
      expect(reloaded.contains('생활카드'), false);
    });
  });
}
