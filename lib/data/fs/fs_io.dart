import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'fs.dart';

/// 조건부 import가 부르는 팩토리. (네이티브 기본 구현)
MoneyFs createMoneyFs() => IoFs();

/// `dart:io` 파일 시스템을 쓰는 네이티브/데스크톱용 [MoneyFs].
///
/// 경로는 가상 경로와 실제 OS 경로가 동일하다(문서 디렉토리 절대경로 기반).
/// 반환 경로는 항상 `/` 구분자로 정규화해 다른 플랫폼과 동작을 맞춘다.
class IoFs implements MoneyFs {
  @override
  Future<String> documentsRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    return docs.path.replaceAll('\\', '/');
  }

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<String?> readString(String path) async {
    final f = File(path);
    if (!await f.exists()) return null;
    return f.readAsString();
  }

  @override
  Future<Uint8List?> readBytes(String path) async {
    final f = File(path);
    if (!await f.exists()) return null;
    return f.readAsBytes();
  }

  @override
  Future<void> writeString(String path, String contents) async {
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsString(contents);
  }

  @override
  Future<void> writeBytes(String path, List<int> bytes) async {
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes);
  }

  @override
  Future<void> deleteFile(String path) async {
    final f = File(path);
    if (await f.exists()) await f.delete();
  }

  @override
  Future<void> rename(String from, String to) async {
    final f = File(from);
    if (!await f.exists()) return;
    await File(to).parent.create(recursive: true);
    await f.rename(to);
  }

  @override
  Future<List<String>> listDir(String dirPath, {bool recursive = false}) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return [];
    final result = <String>[];
    await for (final e in dir.list(recursive: recursive, followLinks: false)) {
      if (e is File) result.add(e.path.replaceAll('\\', '/'));
    }
    return result;
  }

  @override
  Future<void> deleteDir(String dirPath) async {
    final dir = Directory(dirPath);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  Future<void> createDir(String dirPath) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) await dir.create(recursive: true);
  }

  @override
  Future<bool> dirHasContents(String dirPath) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return false;
    return !await dir.list().isEmpty;
  }
}
