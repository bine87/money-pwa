import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 앱 데이터가 저장되는 로컬 파일 경로를 모아둔 헬퍼.
///
/// 모든 데이터는 플랫폼별 "앱 문서 디렉토리" 아래 `money_data/`에 저장한다.
/// 서버/DB 없이 CSV + JSON 파일만 사용한다.
///
/// ```
/// <documents>/money_data/
/// ├── transactions/<year>.csv
/// ├── categories.json
/// └── settings.json
/// ```
class AppPaths {
  AppPaths._(this.root);

  /// money_data 디렉토리.
  final Directory root;

  /// 앱 문서 디렉토리를 찾아 money_data 구조를 준비한다.
  /// 필요한 디렉토리는 없으면 생성한다.
  static Future<AppPaths> create() async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory('${docs.path}/money_data');
    final paths = AppPaths._(root);
    await paths.ensureDirectories();
    return paths;
  }

  /// 테스트나 특수한 경우를 위해 루트 디렉토리를 직접 지정한다.
  static Future<AppPaths> forRoot(Directory root) async {
    final paths = AppPaths._(root);
    await paths.ensureDirectories();
    return paths;
  }

  Directory get transactionsDir => Directory('${root.path}/transactions');

  File get categoriesFile => File('${root.path}/categories.json');

  File get settingsFile => File('${root.path}/settings.json');

  /// 특정 연도의 거래 CSV 파일.
  File transactionsFile(int year) {
    return File('${transactionsDir.path}/$year.csv');
  }

  /// 필요한 디렉토리(root, transactions)를 생성한다.
  Future<void> ensureDirectories() async {
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    if (!await transactionsDir.exists()) {
      await transactionsDir.create(recursive: true);
    }
  }
}
