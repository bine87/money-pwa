import 'dart:convert';
import 'dart:typed_data';

import 'package:idb_shim/idb_browser.dart';

import 'fs.dart';

/// 조건부 import가 부르는 팩토리. (웹 구현)
MoneyFs createMoneyFs() => WebFs();

/// 브라우저 IndexedDB를 백엔드로 쓰는 웹(PWA)용 [MoneyFs].
///
/// 단일 object store(`files`)에 **경로를 key, 파일 내용을 value**로 저장한다.
/// 디렉토리는 실체가 없고, 경로 접두사로 묶어 목록·삭제를 흉내 낸다.
/// 텍스트는 String으로, 바이너리는 [Uint8List]로 그대로 저장한다(IndexedDB는
/// 구조화 복제로 둘 다 보존한다).
///
/// 가상 문서 루트는 [_root]로 고정한다. 실제 OS 경로가 없으므로 경로는 순전히
/// IndexedDB key를 만드는 용도다.
class WebFs implements MoneyFs {
  static const _dbName = 'money_fs';
  static const _store = 'files';
  static const _root = '/app';

  Database? _db;

  Future<Database> _open() async {
    final existing = _db;
    if (existing != null) return existing;
    final factory = getIdbFactory();
    if (factory == null) {
      throw StateError('이 브라우저에서는 IndexedDB를 사용할 수 없습니다.');
    }
    final db = await factory.open(
      _dbName,
      version: 1,
      onUpgradeNeeded: (e) {
        final db = e.database;
        if (!db.objectStoreNames.contains(_store)) {
          db.createObjectStore(_store);
        }
      },
    );
    return _db = db;
  }

  /// 경로를 IndexedDB key로 정규화한다(`\`→`/`).
  String _key(String path) => path.replaceAll('\\', '/');

  /// 디렉토리 접두사(끝에 `/` 보장).
  String _prefix(String dirPath) {
    final p = _key(dirPath);
    return p.endsWith('/') ? p : '$p/';
  }

  Future<Object?> _get(String key) async {
    final db = await _open();
    final txn = db.transaction(_store, idbModeReadOnly);
    final value = await txn.objectStore(_store).getObject(key);
    await txn.completed;
    return value;
  }

  Future<void> _put(String key, Object value) async {
    final db = await _open();
    final txn = db.transaction(_store, idbModeReadWrite);
    await txn.objectStore(_store).put(value, key);
    await txn.completed;
  }

  Future<void> _delete(String key) async {
    final db = await _open();
    final txn = db.transaction(_store, idbModeReadWrite);
    await txn.objectStore(_store).delete(key);
    await txn.completed;
  }

  Future<List<String>> _allKeys() async {
    final db = await _open();
    final txn = db.transaction(_store, idbModeReadOnly);
    final keys = await txn.objectStore(_store).getAllKeys();
    await txn.completed;
    return keys.map((k) => k.toString()).toList();
  }

  @override
  Future<String> documentsRoot() async => _root;

  @override
  Future<bool> exists(String path) async => (await _get(_key(path))) != null;

  @override
  Future<String?> readString(String path) async {
    final v = await _get(_key(path));
    if (v == null) return null;
    if (v is String) return v;
    if (v is Uint8List) return utf8.decode(v);
    if (v is List<int>) return utf8.decode(v);
    return v.toString();
  }

  @override
  Future<Uint8List?> readBytes(String path) async {
    final v = await _get(_key(path));
    if (v == null) return null;
    if (v is Uint8List) return v;
    if (v is List<int>) return Uint8List.fromList(v);
    if (v is String) return Uint8List.fromList(utf8.encode(v));
    return null;
  }

  @override
  Future<void> writeString(String path, String contents) =>
      _put(_key(path), contents);

  @override
  Future<void> writeBytes(String path, List<int> bytes) =>
      _put(_key(path), asBytes(bytes));

  @override
  Future<void> deleteFile(String path) => _delete(_key(path));

  @override
  Future<void> rename(String from, String to) async {
    final v = await _get(_key(from));
    if (v == null) return;
    await _put(_key(to), v);
    await _delete(_key(from));
  }

  @override
  Future<List<String>> listDir(String dirPath, {bool recursive = false}) async {
    final prefix = _prefix(dirPath);
    final result = <String>[];
    for (final key in await _allKeys()) {
      if (!key.startsWith(prefix)) continue;
      final rest = key.substring(prefix.length);
      if (rest.isEmpty) continue;
      if (!recursive && rest.contains('/')) continue; // 직속 파일만
      result.add(key);
    }
    return result;
  }

  @override
  Future<void> deleteDir(String dirPath) async {
    final prefix = _prefix(dirPath);
    for (final key in await _allKeys()) {
      if (key.startsWith(prefix)) await _delete(key);
    }
  }

  @override
  Future<void> createDir(String dirPath) async {
    // 웹은 디렉토리 실체가 없다 — 파일이 쓰일 때 경로로 표현된다.
  }

  @override
  Future<bool> dirHasContents(String dirPath) async {
    final prefix = _prefix(dirPath);
    for (final key in await _allKeys()) {
      if (key.startsWith(prefix)) return true;
    }
    return false;
  }
}
