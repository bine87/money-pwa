import 'fs/fs.dart';

/// 앱 데이터가 저장되는 경로를 모아둔 헬퍼.
///
/// 모든 데이터는 문서 루트 아래 `money_data/`에 저장한다. 서버/DB 없이 CSV +
/// JSON "파일"만 사용하며, 실제 저장 백엔드(네이티브 파일 시스템 / 웹 IndexedDB)는
/// [fs]가 추상화한다. 이 클래스는 **경로 문자열만** 만들고, 읽기/쓰기는 각
/// repository가 [fs]를 통해 수행한다.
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
/// [rootPath]는 ledgerId와 무관하게 항상 money_data를 가리키므로,
/// 백업 서비스는 root 전체를 묶어 모든 장부를 한 백업에 담는다.
class AppPaths {
  AppPaths._(this.rootPath, [this.ledgerId]);

  /// money_data 디렉토리 경로. (장부와 무관하게 전체 데이터 루트)
  final String rootPath;

  /// 활성 장부 id. null이면 root를 데이터 디렉토리로 본다(레거시/마이그레이션).
  final String? ledgerId;

  /// 문서 루트 아래 money_data 경로를 준비한다.
  static Future<AppPaths> create() async {
    final docs = await fs.documentsRoot();
    final paths = AppPaths._('$docs/money_data');
    await paths.ensureBaseDirectories();
    return paths;
  }

  /// 테스트나 특수한 경우를 위해 루트 경로를 직접 지정한다.
  static Future<AppPaths> forRoot(String root) async {
    final paths = AppPaths._(root);
    await paths.ensureDirectories();
    return paths;
  }

  /// 특정 장부의 데이터 경로를 가리키는 새 [AppPaths]를 만든다(root는 그대로).
  AppPaths forLedger(String ledgerId) => AppPaths._(rootPath, ledgerId);

  /// money_data의 상위 경로. 백업·초기화에 포함되지 않는 로컬 전용 파일을 둔다.
  String get rootParent {
    final i = rootPath.lastIndexOf('/');
    return i < 0 ? '' : rootPath.substring(0, i);
  }

  /// 장부 목록을 담는 파일.
  String get ledgersFile => '$rootPath/ledgers.json';

  /// 모든 장부 폴더가 모이는 디렉토리.
  String get ledgersDir => '$rootPath/ledgers';

  /// 활성 장부의 데이터 디렉토리. ledgerId가 없으면 root 자체(레거시).
  String get dataDir => ledgerId == null ? rootPath : '$ledgersDir/$ledgerId';

  String get settingsFile => '$rootPath/settings.json';

  /// 장부별 SMS 자동 등록 설정 파일. root 하위라 백업·복원에 함께 포함된다.
  String get smsConfigFile => '$rootPath/sms_config.json';

  /// 최근 사용한 카테고리 기록 파일(로컬 전용).
  /// money_data 바깥에 둬서 백업·데이터 초기화에 포함되지 않는다.
  String get recentCategoryFile => '$rootParent/money_recent_category.json';

  /// 로컬 전용 UI 환경설정 파일(만원 단위 보기 등).
  /// money_data 바깥에 둬서 백업·복원·데이터 초기화에 포함되지 않는다.
  String get prefsFile => '$rootParent/money_prefs.json';

  String get transactionsDir => '$dataDir/transactions';

  String get categoriesFile => '$dataDir/categories.json';

  /// 장부별 즐겨찾기 태그 파일. dataDir 하위라 백업·복원에 함께 포함된다.
  String get tagsFile => '$dataDir/tags.json';

  /// 특정 연도의 거래 CSV 파일.
  String transactionsFile(int year) => '$transactionsDir/$year.csv';

  /// money_data 루트만 보장한다(장부 폴더는 제외).
  Future<void> ensureBaseDirectories() async {
    await fs.createDir(rootPath);
  }

  /// 활성 장부의 데이터 디렉토리(dataDir, transactions)를 생성한다.
  Future<void> ensureDirectories() async {
    await fs.createDir(rootPath);
    await fs.createDir(dataDir);
    await fs.createDir(transactionsDir);
  }
}
