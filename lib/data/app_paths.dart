import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 앱 데이터가 저장되는 로컬 파일 경로를 모아둔 헬퍼.
///
/// 모든 데이터는 플랫폼별 "앱 문서 디렉토리" 아래 `money_data/`에 저장한다.
/// 서버/DB 없이 CSV + JSON 파일만 사용한다.
///
/// 하나의 앱에서 여러 **장부**(가계부)를 관리한다. 각 장부의 거래·카테고리는
/// `money_data/ledgers/<ledgerId>/` 아래에 독립적으로 저장되고, 장부 목록과
/// 활성 장부는 root의 `ledgers.json` / `settings.json`에 둔다.
///
/// ```
/// <documents>/money_data/
/// ├── ledgers/
/// │   └── <ledgerId>/
/// │       ├── transactions/<year>.csv
/// │       └── categories.json
/// ├── ledgers.json     장부 목록
/// └── settings.json    활성 장부 id 등
/// ```
///
/// [ledgerId]가 지정되면 거래·카테고리 경로가 그 장부 폴더 안을 가리킨다.
/// 지정되지 않으면(null) root를 직접 데이터 디렉토리로 본다 —
/// 옛 단일 장부 레이아웃 및 마이그레이션 시점에 쓰인다.
/// [root]는 ledgerId와 무관하게 항상 money_data를 가리키므로,
/// 백업 서비스는 root 전체를 묶어 모든 장부를 한 zip에 담는다.
class AppPaths {
  AppPaths._(this.root, [this.ledgerId]);

  /// money_data 디렉토리. (장부와 무관하게 전체 데이터 루트)
  final Directory root;

  /// 활성 장부 id. null이면 root를 데이터 디렉토리로 본다(레거시/마이그레이션).
  final String? ledgerId;

  /// 앱 문서 디렉토리를 찾아 money_data 루트를 준비한다.
  static Future<AppPaths> create() async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory('${docs.path}/money_data');
    final paths = AppPaths._(root);
    await paths.ensureBaseDirectories();
    return paths;
  }

  /// 테스트나 특수한 경우를 위해 루트 디렉토리를 직접 지정한다.
  static Future<AppPaths> forRoot(Directory root) async {
    final paths = AppPaths._(root);
    await paths.ensureDirectories();
    return paths;
  }

  /// 특정 장부의 데이터 경로를 가리키는 새 [AppPaths]를 만든다(root는 그대로).
  AppPaths forLedger(String ledgerId) => AppPaths._(root, ledgerId);

  /// 장부 목록을 담는 파일.
  File get ledgersFile => File('${root.path}/ledgers.json');

  /// 모든 장부 폴더가 모이는 디렉토리.
  Directory get ledgersDir => Directory('${root.path}/ledgers');

  /// 활성 장부의 데이터 디렉토리. ledgerId가 없으면 root 자체(레거시).
  Directory get dataDir =>
      ledgerId == null ? root : Directory('${ledgersDir.path}/$ledgerId');

  File get settingsFile => File('${root.path}/settings.json');

  /// 장부별 SMS 자동 등록 설정 파일. root 하위라 백업·복원에 함께 포함된다.
  File get smsConfigFile => File('${root.path}/sms_config.json');

  /// 최근 사용한 카테고리 기록 파일(로컬 전용).
  /// money_data 바깥에 둬서 백업·데이터 초기화에 포함되지 않는다.
  File get recentCategoryFile =>
      File('${root.parent.path}/money_recent_category.json');

  /// 로컬 전용 UI 환경설정 파일(만원 단위 보기 등).
  /// money_data 바깥에 둬서 백업·복원·데이터 초기화에 포함되지 않는다.
  File get prefsFile => File('${root.parent.path}/money_prefs.json');

  Directory get transactionsDir => Directory('${dataDir.path}/transactions');

  File get categoriesFile => File('${dataDir.path}/categories.json');

  /// 장부별 즐겨찾기 태그 파일. dataDir 하위라 백업·복원에 함께 포함된다.
  File get tagsFile => File('${dataDir.path}/tags.json');

  /// 특정 연도의 거래 CSV 파일.
  File transactionsFile(int year) {
    return File('${transactionsDir.path}/$year.csv');
  }

  /// money_data 루트만 보장한다(장부 폴더는 제외).
  Future<void> ensureBaseDirectories() async {
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
  }

  /// 활성 장부의 데이터 디렉토리(dataDir, transactions)를 생성한다.
  Future<void> ensureDirectories() async {
    await ensureBaseDirectories();
    if (!await dataDir.exists()) {
      await dataDir.create(recursive: true);
    }
    if (!await transactionsDir.exists()) {
      await transactionsDir.create(recursive: true);
    }
  }
}
