import 'dart:typed_data';

import 'fs_io.dart' if (dart.library.js_interop) 'fs_web.dart';

/// 플랫폼 독립적인 가상 파일 저장소.
///
/// 네이티브(모바일·데스크톱)에서는 실제 파일 시스템([dart:io])을, 웹(PWA)에서는
/// 브라우저 IndexedDB를 백엔드로 쓴다. 저장소 코드(repository)는 모두 경로
/// 문자열만 다루고, 실제 I/O는 이 인터페이스를 거친다. 덕분에 파싱·정렬·
/// 마이그레이션 같은 로직은 한 벌만 두고 플랫폼마다 백엔드만 바꿀 수 있다.
///
/// 경로는 항상 `/`를 구분자로 쓰는 가상 경로다. **디렉토리는 별도 실체가
/// 아니라 "그 경로를 접두사로 갖는 파일들의 집합"으로 표현된다** — IndexedDB에는
/// 디렉토리 개념이 없기 때문이다. 그래서 [createDir]은 웹에서 no-op이고,
/// [listDir]/[deleteDir]은 접두사 매칭으로 동작한다.
abstract class MoneyFs {
  /// 앱 문서 루트. 네이티브는 OS 문서 디렉토리, 웹은 고정 가상 경로.
  /// 그 아래에 `money_data/`가 만들어진다.
  Future<String> documentsRoot();

  /// 파일이 존재하는지.
  Future<bool> exists(String path);

  /// 파일을 문자열로 읽는다. 없으면 null.
  Future<String?> readString(String path);

  /// 파일을 바이트로 읽는다. 없으면 null.
  Future<Uint8List?> readBytes(String path);

  /// 파일에 문자열을 쓴다(필요한 상위 디렉토리는 자동 생성).
  Future<void> writeString(String path, String contents);

  /// 파일에 바이트를 쓴다(필요한 상위 디렉토리는 자동 생성).
  Future<void> writeBytes(String path, List<int> bytes);

  /// 파일을 지운다. 없으면 무시.
  Future<void> deleteFile(String path);

  /// 파일을 [from]에서 [to]로 옮긴다. [from]이 없으면 무시.
  Future<void> rename(String from, String to);

  /// [dirPath] 바로 아래(또는 [recursive]면 그 하위 전체)의 **파일** 경로 목록.
  /// 없는 디렉토리면 빈 리스트. 반환 경로는 항상 `/` 구분자.
  Future<List<String>> listDir(String dirPath, {bool recursive = false});

  /// [dirPath]와 그 하위 전체를 지운다.
  Future<void> deleteDir(String dirPath);

  /// 디렉토리를 만든다(네이티브 전용). 웹에서는 no-op.
  Future<void> createDir(String dirPath);

  /// 디렉토리에 (하위 전체에 걸쳐) 파일이 하나라도 있는지.
  Future<bool> dirHasContents(String dirPath);
}

/// 플랫폼에 맞는 [MoneyFs] 구현. (조건부 import가 결정한다)
final MoneyFs fs = createMoneyFs();

/// 바이트 변환 유틸(웹 구현이 함께 쓴다).
Uint8List asBytes(List<int> bytes) =>
    bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
