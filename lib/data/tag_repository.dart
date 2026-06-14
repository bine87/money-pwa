import 'dart:convert';

import 'app_paths.dart';

/// 장부별 기본 즐겨찾기 태그.
const List<String> defaultTags = [
  '미수금생활카드',
  '생활카드',
  '미수금세금카드',
  '세금카드',
  '술사회',
];

/// tags.json을 읽고 쓰는 장부별 즐겨찾기 태그 저장소.
///
/// 파일이 없으면 [defaultTags]로 처음 한 번 생성한다.
/// JSON은 단순 문자열 배열이다.
class TagRepository {
  TagRepository(this.paths);

  final AppPaths paths;

  /// 즐겨찾기 태그를 읽어온다. 파일이 없으면 기본 태그로 생성 후 반환한다.
  Future<List<String>> load() async {
    final file = paths.tagsFile;
    if (!await file.exists()) {
      await save(defaultTags);
      return List.of(defaultTags);
    }
    final text = await file.readAsString();
    final decoded = jsonDecode(text) as List<dynamic>;
    return decoded.map((e) => e as String).toList();
  }

  /// 즐겨찾기 태그 목록을 tags.json에 저장한다.
  Future<void> save(List<String> tags) async {
    const encoder = JsonEncoder.withIndent('  ');
    await paths.tagsFile.writeAsString(encoder.convert(tags));
  }

  /// 태그를 추가한다(공백·중복 무시). 변경된 목록을 돌려준다.
  Future<List<String>> add(String tag) async {
    final trimmed = tag.trim();
    final tags = await load();
    if (trimmed.isEmpty || tags.contains(trimmed)) return tags;
    tags.add(trimmed);
    await save(tags);
    return tags;
  }

  /// 태그를 삭제한다. 변경된 목록을 돌려준다.
  Future<List<String>> remove(String tag) async {
    final tags = await load();
    tags.remove(tag);
    await save(tags);
    return tags;
  }
}
