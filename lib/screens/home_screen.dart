import 'package:flutter/material.dart';

import '../colors.dart';
import '../format.dart';
import '../data/app_paths.dart';
import '../data/backup_service.dart';
import '../data/category_repository.dart';
import '../data/default_categories.dart';
import '../data/google_drive_service.dart';
import '../data/ledger_repository.dart';
import '../data/prefs_store.dart';
import '../data/sms_bridge.dart';
import '../data/sms_config_repository.dart';
import '../data/sms_ingest_service.dart';
import '../data/tag_repository.dart';
import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/ledger.dart';
import '../models/search_query.dart';
import '../models/transaction.dart';
import 'analysis_screen.dart';
import 'backup_screen.dart';
import 'category_screen.dart';
import 'dialogs.dart';
import 'help_screen.dart';
import 'ledger_screen.dart';
import 'search_screen.dart';
import 'transaction_form_screen.dart';

/// 메인 화면: 활성 장부를 골라, 월별 거래 목록과 수입/지출/잔액을 보여준다.
///
/// FAB로 거래를 추가하고, 목록 항목을 탭하면 수정/삭제 화면을 연다.
/// AppBar 제목(장부 이름)을 누르면 다른 장부로 전환하거나 장부를 관리한다.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.paths,
    required this.ledgers,
    required this.backup,
    required this.drive,
  });

  /// money_data 루트 경로(장부에 묶이지 않은 base). 장부별 repo를 만들 때 쓴다.
  final AppPaths paths;
  final LedgerRepository ledgers;
  final BackupService backup;
  final GoogleDriveService drive;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  /// 전체 장부 목록(정렬됨)과 현재 활성 장부.
  List<Ledger> _ledgers = [];
  String _activeLedgerId = '';

  /// 활성 장부에 묶인 저장소. 장부를 전환하면 다시 만든다.
  late CategoryRepository _categoryRepo;
  late TransactionRepository _txnRepo;

  /// 활성 장부의 즐겨찾기 태그 저장소("청구" 단축 시트에 쓴다).
  late TagRepository _tagRepo;

  /// 현재 보고 있는 달(연·월만 의미가 있고 day는 1로 고정).
  late DateTime _month;

  /// 전체 카테고리(정렬된 상태). 거래 추가 화면에 넘긴다.
  List<Category> _categories = [];

  /// id → 카테고리. 한글 이름 표시에 사용한다.
  Map<String, Category> _categoryById = {};

  /// 현재 보고 있는 연도의 모든 거래(월 필터는 표시 단계에서 적용).
  List<Transaction> _yearTransactions = [];

  /// 표시 중인 연도보다 앞선 모든 연도의 잔액 합계(수입−지출).
  /// 연도가 바뀔 때만 디스크에서 다시 읽고, 달 이동 중에는 재사용한다.
  int _priorYearsBalance = 0;

  /// 전 기간 누적 잔액 — 표시 중인 달 말일까지의 (수입−지출).
  /// `_priorYearsBalance + 올해 그 달까지의 합`이라, 달 이동 시 디스크 접근 없이 계산한다.
  int _balance = 0;

  /// 화면에 보여줄 거래(최신순 정렬). `_yearTransactions`/`_month`/`_yearView`가
  /// 바뀔 때만 `_refreshDerived`로 다시 계산해 캐시한다. build·선택 토글마다
  /// where+sort를 다시 돌지 않으려고 getter가 아니라 필드로 둔다.
  List<Transaction> _visible = [];

  bool _loading = true;

  /// 활성 장부가 비밀번호로 잠겨 있고 아직 해제되지 않은 상태.
  /// true면 거래 목록 대신 잠금 화면을 보여준다.
  bool _locked = false;

  /// true면 한 달이 아니라 표시 중인 연도 전체를 한 목록으로 본다.
  /// 화살표는 연 단위로 이동하고, 요약/잔액도 그 해 전체 기준이 된다.
  bool _yearView = false;

  /// true면 상단 요약(수입/지출/잔액)을 만원 단위로 반올림해 표시한다.
  /// 로컬 전용 설정(PrefsStore)에 저장돼 앱을 껐다 켜도 유지된다.
  bool _manWonUnit = false;

  /// 거래 목록 복수 선택 모드. true면 탭이 선택 토글로 바뀌고, 상단/하단 바가
  /// 일괄 작업(태그 변경·다른 장부로 이동)을 제공한다. 길게 눌러 진입한다.
  bool _selectionMode = false;

  /// 선택 모드에서 체크된 거래 id 집합.
  final Set<String> _selectedIds = {};

  /// 백업에 포함되지 않는 로컬 전용 UI 설정 저장소.
  late final PrefsStore _prefs = PrefsStore(widget.paths);

  /// 장부별 SMS 자동 등록 설정/네이티브 다리.
  late final SmsConfigRepository _smsConfig = SmsConfigRepository(widget.paths);
  final SmsBridge _smsBridge = SmsBridge();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    // 앱이 새로 시작될 때(=initState)는 마지막 장부가 아니라 맨 위 장부로 연다.
    // (백그라운드→포그라운드 복귀는 initState를 다시 타지 않으므로 영향받지 않는다.)
    _initLedgers(resetToFirst: true).then((_) => _ingestSms());
    _loadPrefs();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 포그라운드로 돌아오면 백그라운드에서 쌓인 수신 문자를 처리한다.
    if (state == AppLifecycleState.resumed) _ingestSms();
  }

  /// 네이티브 큐에 쌓인 수신 SMS를 파싱해 장부에 등록하고 결과를 팝업으로 안내한다.
  Future<void> _ingestSms() async {
    final messages = await SmsIngestService(
      paths: widget.paths,
      ledgers: widget.ledgers,
      config: _smsConfig,
      bridge: _smsBridge,
    ).processPending();
    if (!mounted || messages.isEmpty) return;
    // 잠금 상태가 아니고 활성 장부가 붙어 있으면 현재 화면을 먼저 새로고침한다.
    if (!_locked) await _load();
    if (!mounted) return;
    _notify(messages);
  }

  /// 사용자에게 한 번에 하나씩 보여줄 알림 문구 큐. '확인'을 누르면 다음으로 넘어간다.
  final List<String> _alertQueue = [];
  bool _alertShowing = false;

  /// 알림 문구를 큐에 넣고, 표시 중이 아니면 순차 표시를 시작한다.
  void _notify(List<String> messages) {
    if (messages.isEmpty) return;
    _alertQueue.addAll(messages);
    if (!_alertShowing) _drainAlerts();
  }

  /// 큐의 알림을 하나씩 팝업(AlertDialog)으로 보여준다.
  /// '확인'을 누르면 닫고, 남은 알림이 있으면 다음을 띄운다(일반적인 알림 방식).
  Future<void> _drainAlerts() async {
    _alertShowing = true;
    while (mounted && _alertQueue.isNotEmpty) {
      final message = _alertQueue.removeAt(0);
      final remaining = _alertQueue.length;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('문자 자동 등록'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(remaining > 0 ? '다음 ($remaining)' : '확인'),
            ),
          ],
        ),
      );
    }
    _alertShowing = false;
  }

  /// 로컬 전용 UI 설정(만원 단위 보기 등)을 읽어 화면에 반영한다.
  Future<void> _loadPrefs() async {
    final manWon = await _prefs.loadManWon();
    if (!mounted) return;
    setState(() => _manWonUnit = manWon);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 장부 목록을 초기화/마이그레이션하고, 활성 장부의 저장소를 붙인 뒤 로드한다.
  /// 앱 시작 시, 그리고 복원/장부 관리 후처럼 장부 구성이 바뀐 뒤에 호출한다.
  /// 활성 장부가 비밀번호로 잠겨 있으면 데이터를 읽지 않고 잠금 화면을 띄운다.
  ///
  /// [resetToFirst]가 true면 마지막 활성 장부를 무시하고 맨 위(정렬 첫째) 장부를
  /// 연다. 앱이 완전히 새로 시작될 때만 쓴다.
  Future<void> _initLedgers({bool resetToFirst = false}) async {
    setState(() => _loading = true);
    final ledgers = await widget.ledgers.ensureInitialized();
    final String active;
    if (resetToFirst && ledgers.isNotEmpty) {
      active = ledgers.first.id;
      await widget.ledgers.setActive(active);
    } else {
      active = await widget.ledgers.activeId();
    }
    await _attachLedger(active);
    if (!mounted) return;
    setState(() => _ledgers = ledgers);
    final activeLedger = _ledgerById(active);
    if (activeLedger != null && activeLedger.hasPassword) {
      // 잠긴 장부는 데이터를 읽지 않고 잠금 화면만 보여준다.
      // 다이얼로그는 사용자가 "비밀번호 입력"을 누를 때(=제스처)만 띄운다.
      // (initState의 async 흐름에서 모달을 자동으로 띄우면 첫 빌드 단계와
      //  엉켜 프레임워크 어서션/행이 발생할 수 있어 자동 표시는 피한다.)
      setState(() {
        _locked = true;
        _loading = false;
      });
    } else {
      setState(() => _locked = false);
      await _load();
    }
  }

  Ledger? _ledgerById(String id) {
    for (final l in _ledgers) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// [id] 장부의 저장소를 만들어 활성 장부로 붙인다(디스크는 읽지 않음).
  Future<void> _attachLedger(String id) async {
    final lp = widget.paths.forLedger(id);
    await lp.ensureDirectories();
    _categoryRepo = CategoryRepository(lp);
    _txnRepo = TransactionRepository(lp);
    _tagRepo = TagRepository(lp);
    _activeLedgerId = id;
  }

  /// 활성 장부를 [id]로 전환한다. 잠긴 장부면 먼저 비밀번호를 확인한다.
  Future<void> _switchLedger(String id) async {
    final ledger = _ledgerById(id);
    if (ledger == null) return;
    // 이미 같은 장부이고 잠겨 있지 않으면 할 일이 없다.
    if (id == _activeLedgerId && !_locked) return;
    if (ledger.hasPassword && !await _askPassword(ledger)) return;
    await widget.ledgers.setActive(id);
    await _attachLedger(id);
    if (!mounted) return;
    setState(() {
      _locked = false;
      _selectionMode = false;
      _selectedIds.clear();
    });
    await _load();
  }

  /// 좌우 슬라이드로 이전/다음 장부로 전환한다([delta]=+1 다음, -1 이전).
  /// 슬라이드 대상(swipeEnabled)만 순환하고, 끝에서 반대편으로 돌아온다.
  /// 잠긴 장부면 _switchLedger가 비밀번호를 확인한다(애니메이션 없음).
  void _swipeLedger(int delta) {
    final swipeable = _ledgers.where((l) => l.swipeEnabled).toList();
    if (swipeable.length < 2) return;
    final cur = swipeable.indexWhere((l) => l.id == _activeLedgerId);
    // 활성 장부가 슬라이드 대상이 아니면 방향에 따라 양 끝에서 시작한다.
    final base = cur < 0 ? (delta > 0 ? -1 : 0) : cur;
    final next = (base + delta) % swipeable.length;
    final target = swipeable[(next + swipeable.length) % swipeable.length];
    if (target.id == _activeLedgerId) return;
    _switchLedger(target.id);
  }

  /// 잠금 화면에서 활성 장부의 비밀번호를 물어 맞으면 잠금을 해제하고 로드한다.
  Future<void> _promptUnlock(Ledger ledger) async {
    if (await _askPassword(ledger)) {
      if (!mounted) return;
      setState(() => _locked = false);
      await _load();
    }
  }

  /// [ledger]의 비밀번호를 입력받아 검증한다.
  /// 맞으면 true, 취소하거나 틀리면 false(틀리면 안내 토스트).
  Future<bool> _askPassword(Ledger ledger) async {
    final input = await showPasswordPrompt(
      context,
      title: '${ledger.name} 잠금 해제',
      message: '이 장부는 비밀번호로 보호되어 있습니다.',
    );
    if (input == null) return false;
    if (widget.ledgers.verify(ledger, input)) return true;
    _toast('비밀번호가 올바르지 않습니다.');
    return false;
  }

  /// 활성 장부 이름. AppBar 제목에 쓴다.
  String get _activeLedgerName {
    for (final l in _ledgers) {
      if (l.id == _activeLedgerId) return l.name;
    }
    return '가계부';
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final categories = await _categoryRepo.load();
    final transactions = await _txnRepo.load(_month.year);
    // 앞선 연도들의 누적 잔액은 작년 말일까지의 balanceUntil로 한 번만 읽는다.
    final priorBalance = await _txnRepo.balanceUntil(
      DateTime(_month.year - 1, 12, 31),
    );
    if (!mounted) return;
    setState(() {
      _categories = categories;
      _categoryById = {for (final c in categories) c.id: c};
      _yearTransactions = transactions;
      _priorYearsBalance = priorBalance;
      _refreshDerived();
      _loading = false;
    });
  }

  /// 잔액을 계산할 기준 달. 올해 보기에서는 12월(연말)까지 누적한다.
  int get _balanceMonth => _yearView ? 12 : _month.month;

  /// 표시 목록(_visible)과 잔액(_balance)을 캐시된 `_yearTransactions`로 다시 계산한다.
  /// 디스크 접근이 필요 없는 달/보기 전환에서 쓴다. (setState 안에서 호출할 것)
  void _refreshDerived() {
    _recomputeVisible();
    _balance =
        _priorYearsBalance + _sumThroughMonth(_yearTransactions, _balanceMonth);
  }

  /// 화면에 보여줄 거래를 최신 날짜순으로 추려 `_visible`에 캐시한다.
  /// 올해 보기면 그 해 전체, 아니면 현재 달만.
  void _recomputeVisible() {
    final list = _yearView
        ? List<Transaction>.of(_yearTransactions)
        : _yearTransactions
            .where(
              (t) => t.date.year == _month.year && t.date.month == _month.month,
            )
            .toList();
    list.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });
    _visible = list;
  }

  /// 올해 거래([_yearTransactions]) 중 [month]월 말일까지의 (수입−지출)을 더한다.
  /// 같은 연도이므로 월만 비교하면 된다.
  int _sumThroughMonth(List<Transaction> yearTransactions, int month) {
    var sum = 0;
    for (final t in yearTransactions) {
      if (t.date.month > month) continue;
      sum += t.isIncome ? t.amount : -t.amount;
    }
    return sum;
  }

  /// 거래 추가 화면을 열고, 추가됐으면 목록을 다시 읽는다.
  /// [initialType]으로 구분(지출/수입)을 미리 선택한 상태로 연다.
  Future<void> _openAddForm([String initialType = 'expense']) async {
    final added = await Navigator.push<bool>(
      context,
      PageRouteBuilder<bool>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => TransactionFormScreen(
          categories: _categories,
          transactions: _txnRepo,
          initialType: initialType,
        ),
      ),
    );
    if (added == true) await _load();
  }

  /// 거래 수정 화면을 열고, 수정·삭제됐으면 목록을 다시 읽는다.
  Future<void> _openEditForm(Transaction transaction) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          categories: _categories,
          transactions: _txnRepo,
          existing: transaction,
          onMoveToLedger: (t) => _promptMoveToLedger([t]),
        ),
      ),
    );
    if (changed == true) await _load();
  }

  // ── 복수 선택 (일괄 태그 변경 · 다른 장부로 이동) ─────────────────────

  /// 현재 화면에서 선택된 거래들(보이는 목록 기준).
  List<Transaction> get _selectedTransactions =>
      _visible.where((t) => _selectedIds.contains(t.id)).toList();

  /// 거래를 길게 누르면 복수 선택 모드로 들어가고 그 거래를 먼저 선택한다.
  void _enterSelection(Transaction t) {
    setState(() {
      _selectionMode = true;
      _selectedIds
        ..clear()
        ..add(t.id);
    });
  }

  /// 선택 모드를 끝내고 선택을 비운다.
  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  /// 선택 모드에서 거래 하나의 선택 여부를 토글한다.
  void _toggleSelected(Transaction t) {
    setState(() {
      if (!_selectedIds.remove(t.id)) _selectedIds.add(t.id);
    });
  }

  /// 선택된 거래들의 태그를 일괄 변경하는 다이얼로그를 연다(검색 화면과 같은 방식).
  /// `제거할 태그`(선택 거래에 실제로 붙은 태그)와 `추가할 태그`(즐겨찾기·직접 입력)를
  /// 고르면 각 거래에 `tags = (tags − 제거) + 추가`를 적용한다.
  Future<void> _openBulkTagChange() async {
    final selected = _selectedTransactions;
    if (selected.isEmpty) return;
    final favorites = await _tagRepo.load();
    if (!mounted) return;
    // 선택 거래에 실제로 붙어 있는 태그(제거 후보).
    final present = <String>{for (final t in selected) ...t.tags}.toList()
      ..sort();
    final toRemove = <String>{};
    final toAdd = <String>{};
    final addController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void addCustom() {
            final t = addController.text.trim();
            if (t.isEmpty) return;
            setLocal(() {
              toAdd.add(t);
              addController.clear();
            });
          }

          return AlertDialog(
            title: Text('${selected.length}건 태그 변경'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (present.isNotEmpty) ...[
                    const Text(
                      '제거할 태그',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in present)
                          FilterChip(
                            label: Text(tag),
                            selected: toRemove.contains(tag),
                            onSelected: (on) => setLocal(() {
                              if (on) {
                                toRemove.add(tag);
                              } else {
                                toRemove.remove(tag);
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  const Text(
                    '추가할 태그',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in favorites)
                        FilterChip(
                          label: Text(tag),
                          selected: toAdd.contains(tag),
                          onSelected: (on) => setLocal(() {
                            if (on) {
                              toAdd.add(tag);
                            } else {
                              toAdd.remove(tag);
                            }
                          }),
                        ),
                      // 즐겨찾기에 없는데 직접 추가한 태그도 칩으로 보여준다.
                      for (final tag in toAdd)
                        if (!favorites.contains(tag))
                          FilterChip(
                            label: Text(tag),
                            selected: true,
                            onSelected: (_) =>
                                setLocal(() => toAdd.remove(tag)),
                          ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: addController,
                          decoration: const InputDecoration(
                            hintText: '직접 입력',
                            isDense: true,
                          ),
                          onSubmitted: (_) => addCustom(),
                        ),
                      ),
                      TextButton(
                        onPressed: addCustom,
                        child: const Text('추가'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: (toRemove.isEmpty && toAdd.isEmpty)
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('적용'),
              ),
            ],
          );
        },
      ),
    );
    addController.dispose();
    if (confirmed != true) return;
    await _applyBulkTagChange(selected, toRemove, toAdd);
  }

  /// 선택된 각 거래에 `tags = (tags − toRemove) + toAdd`를 적용해 저장한다.
  /// 기존 태그 순서를 보존하고 중복은 무시하며, 변경이 없으면 건너뛴다.
  Future<void> _applyBulkTagChange(
    List<Transaction> selected,
    Set<String> toRemove,
    Set<String> toAdd,
  ) async {
    // 연도별로 모아 한 번에 교체한다(파일을 연도당 한 번만 읽고 쓴다).
    final byYear = <int, List<Transaction>>{};
    var changed = 0;
    for (final t in selected) {
      final next = t.tags.where((x) => !toRemove.contains(x)).toList();
      for (final add in toAdd) {
        if (!next.contains(add)) next.add(add);
      }
      // 변경이 없으면(제거·추가 결과가 원래와 같으면) 저장을 건너뛴다.
      if (next.length == t.tags.length && next.every(t.tags.contains)) {
        continue;
      }
      (byYear[t.date.year] ??= []).add(t.copyWith(tags: next));
      changed++;
    }
    for (final entry in byYear.entries) {
      await _txnRepo.updateMany(entry.key, entry.value);
    }
    if (!mounted) return;
    _exitSelection();
    await _load();
    _toast('$changed건의 태그를 변경했습니다.');
  }

  /// 복수 선택한 거래들을 삭제한다(하단 작업 바). 정말 삭제할지 확인한 뒤
  /// 각 거래를 원본 장부에서 지우고, 선택 모드를 빠져나와 목록을 다시 읽는다.
  Future<void> _openBulkDelete() async {
    final selected = _selectedTransactions;
    if (selected.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('거래 삭제'),
        content: Text(
          '선택한 ${selected.length}건의 거래를 삭제할까요?\n'
          '이 작업은 되돌릴 수 없습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // 연도별로 모아 한 번에 삭제한다(파일을 연도당 한 번만 읽고 쓴다).
    final byYear = <int, Set<String>>{};
    for (final t in selected) {
      (byYear[t.date.year] ??= {}).add(t.id);
    }
    for (final entry in byYear.entries) {
      await _txnRepo.deleteMany(entry.key, entry.value);
    }
    if (!mounted) return;
    _exitSelection();
    await _load();
    _toast('${selected.length}건을 삭제했습니다.');
  }

  /// 복수 선택한 거래들을 다른 장부로 이동한다(하단 작업 바). 이동했으면
  /// 선택 모드를 빠져나오고 목록을 다시 읽는다.
  Future<void> _openMoveToLedger() async {
    if (await _promptMoveToLedger(_selectedTransactions)) {
      if (!mounted) return;
      _exitSelection();
      await _load();
    }
  }

  /// [selected] 거래들을 옮길 대상 장부를 고르고(잠겨 있으면 비번 확인) 이동한다.
  /// 각 거래를 대상 장부에 새 id로 추가한 뒤 원본 장부에서 삭제한다(이동).
  /// 실제 이동이 일어났으면 true, 대상 장부가 없거나 취소했으면 false.
  /// 목록 갱신은 호출자가 책임진다(거래 수정 화면에서도 재사용).
  Future<bool> _promptMoveToLedger(List<Transaction> selected) async {
    if (selected.isEmpty) return false;
    final targets = _ledgers.where((l) => l.id != _activeLedgerId).toList();
    if (targets.isEmpty) {
      _toast('이동할 다른 장부가 없습니다.');
      return false;
    }
    final targetId = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${selected.length}건을 이동할 장부',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final l in targets)
                    ListTile(
                      leading: Icon(l.hasPassword
                          ? Icons.lock_outline
                          : Icons.book_outlined),
                      title: Text(l.name),
                      onTap: () => Navigator.pop(ctx, l.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (targetId == null) return false;
    final target = _ledgerById(targetId);
    if (target == null) return false;
    if (target.hasPassword && !await _askPassword(target)) return false;
    await _moveTransactionsTo(target, selected);
    return true;
  }

  /// [selected] 거래들을 [target] 장부로 이동한다(대상에 추가 후 원본에서 삭제).
  /// 카테고리는 대상 장부에 같은 id가 있으면 그대로, 없으면 같은 종류의 '미분류'로.
  /// id는 비워서 대상 장부가 날짜 기준으로 새로 매기게 한다(충돌 방지).
  Future<void> _moveTransactionsTo(
    Ledger target,
    List<Transaction> selected,
  ) async {
    final lp = widget.paths.forLedger(target.id);
    await lp.ensureDirectories();
    final targetTxns = TransactionRepository(lp);
    final targetCatIds =
        (await CategoryRepository(lp).load()).map((c) => c.id).toSet();

    // 대상 장부에 연도별로 한 번에 추가한다(파일을 연도당 한 번만 읽고 쓴다).
    final addByYear = <int, List<Transaction>>{};
    for (final t in selected) {
      final categoryId = targetCatIds.contains(t.categoryId)
          ? t.categoryId
          : uncategorizedIdFor(t.type);
      // id는 비워서 대상 장부가 날짜 기준으로 새로 매기게 한다(충돌 방지).
      (addByYear[t.date.year] ??= [])
          .add(t.copyWith(id: '', categoryId: categoryId));
    }
    for (final entry in addByYear.entries) {
      await targetTxns.addMany(entry.key, entry.value);
    }

    // 원본 장부에서 연도별로 한 번에 삭제한다.
    final delByYear = <int, Set<String>>{};
    for (final t in selected) {
      (delByYear[t.date.year] ??= {}).add(t.id);
    }
    for (final entry in delByYear.entries) {
      await _txnRepo.deleteMany(entry.key, entry.value);
    }
    _toast('${selected.length}건을 "${target.name}" 장부로 이동했습니다.');
  }

  /// 검색 화면을 연다(활성 장부 한정). 검색 중 거래를 수정·삭제했을 수 있으므로
  /// 돌아오면 현재 달 목록을 다시 읽는다.
  Future<void> _openSearch() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          categories: _categories,
          transactions: _txnRepo,
          categoryLabel: _categoryLabel,
        ),
      ),
    );
    await _load();
  }

  /// "청구" 단축: 즐겨찾기 태그 시트를 띄우고, 고른 태그로 최근 두 달 거래를 검색한다.
  /// (미수금생활카드 등으로 생활비를 청구할 때 검색 화면을 일일이 거치지 않게 한다.)
  Future<void> _openTagBilling() async {
    final tags = await _tagRepo.load();
    if (!mounted) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('태그로 검색',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            if (tags.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('즐겨찾기 태그가 없습니다.',
                      style: TextStyle(color: Colors.grey)),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final tag in tags)
                      ListTile(
                        leading: const Icon(Icons.label_outline),
                        title: Text(tag),
                        onTap: () => Navigator.pop(ctx, tag),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await _openTagSearch(selected);
  }

  /// [tag]로 최근 두 달 거래를 자동 검색한 결과 화면을 연다.
  /// 검색 화면에서 거래를 수정·일괄변경했을 수 있으므로 돌아오면 목록을 다시 읽는다.
  Future<void> _openTagSearch(String tag) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          categories: _categories,
          transactions: _txnRepo,
          categoryLabel: _categoryLabel,
          initialTags: {tag},
          initialPeriod: SearchPeriod.recentTwoMonths,
        ),
      ),
    );
    await _load();
  }

  /// 카테고리 관리 화면을 열고, 돌아오면 카테고리·목록을 다시 읽는다.
  Future<void> _openCategories() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CategoryScreen(
          categories: _categoryRepo,
          transactions: _txnRepo,
        ),
      ),
    );
    await _load();
  }

  /// 분석 화면을 연다(활성 장부 한정, 읽기 전용이라 돌아와도 새로고침 불필요).
  Future<void> _openAnalysis() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AnalysisScreen(
          transactions: _txnRepo,
          categories: _categories,
        ),
      ),
    );
  }

  /// 백업/불러오기 화면을 열고, 복원됐으면(=pop(true)) 전체를 다시 초기화한다.
  /// 복원으로 장부 구성·활성 장부가 통째로 바뀔 수 있으므로 _initLedgers로 재구성한다.
  Future<void> _openBackup() async {
    final restored = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => BackupScreen(
          service: widget.backup,
          drive: widget.drive,
        ),
      ),
    );
    if (restored == true) await _initLedgers();
  }

  /// 도움말 화면을 연다(읽기 전용이라 돌아와도 새로고침 불필요).
  Future<void> _openHelp() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const HelpScreen()),
    );
  }

  /// 장부 관리 화면을 열고, 돌아오면 장부 구성을 다시 초기화한다.
  /// (활성 장부가 삭제됐을 수도 있으므로 _initLedgers로 안전하게 재구성)
  Future<void> _openLedgers() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => LedgerScreen(
          ledgers: widget.ledgers,
          smsConfig: _smsConfig,
          smsBridge: _smsBridge,
        ),
      ),
    );
    await _initLedgers();
  }

  /// 장부 전환/관리 메뉴(바텀시트)를 연다.
  /// 항목을 길게 잡아(드래그 핸들) 순서를 바꿀 수 있다. 새 장부 추가는
  /// "장부 관리…" 안에서 한다.
  Future<void> _openLedgerMenu() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: StatefulBuilder(
          builder: (ctx, setSheetState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('장부 선택',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              Flexible(
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  itemCount: _ledgers.length,
                  onReorderItem: (oldIndex, newIndex) =>
                      _reorderLedgers(oldIndex, newIndex, setSheetState),
                  itemBuilder: (context, index) {
                    final l = _ledgers[index];
                    return ListTile(
                      key: ValueKey(l.id),
                      leading: Icon(
                        l.id == _activeLedgerId
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: l.id == _activeLedgerId
                            ? Theme.of(ctx).colorScheme.primary
                            : null,
                      ),
                      title: Text(l.name),
                      trailing: ReorderableDragStartListener(
                        index: index,
                        child: const Icon(Icons.drag_handle),
                      ),
                      onTap: () => Navigator.pop(ctx, l.id),
                    );
                  },
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('장부 관리…'),
                onTap: () => Navigator.pop(ctx, '__manage__'),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null) return;
    if (selected == '__manage__') {
      await _openLedgers();
    } else {
      await _switchLedger(selected);
    }
  }

  /// 장부 선택 시트에서 항목을 드래그해 순서를 바꿨을 때.
  /// 화면(시트·홈)에 즉시 반영하고 ledgers.json에 새 순서를 저장한다.
  /// (onReorderItem은 [newIndex]를 이미 제거 후 기준으로 보정해 넘긴다.)
  void _reorderLedgers(
    int oldIndex,
    int newIndex,
    void Function(VoidCallback) setSheetState,
  ) {
    setSheetState(() {
      final ledger = _ledgers.removeAt(oldIndex);
      _ledgers.insert(newIndex, ledger);
    });
    setState(() {}); // 홈 화면도 같은 _ledgers를 참조하므로 함께 갱신.
    widget.ledgers.reorder(_ledgers.map((l) => l.id).toList());
  }

  /// 이전/다음 버튼: 월 보기면 한 달씩, 올해 보기면 한 해씩 이동한다.
  void _step(int delta) {
    _goToMonth(DateTime(_month.year + (_yearView ? delta : 0),
        _month.month + (_yearView ? 0 : delta)));
  }

  /// 올해 보기 토글. 잔액 기준 달(월 ↔ 연말)이 바뀌므로 잔액을 다시 계산한다.
  void _toggleYearView(bool value) {
    setState(() {
      _yearView = value;
      _selectionMode = false;
      _selectedIds.clear();
      _refreshDerived();
    });
  }

  /// 표시 중인 달을 [target]의 연·월로 옮긴다(day는 무시).
  /// 연도가 바뀌면 목록을 새로 읽고(잔액도 함께), 같은 연도면 잔액만 갱신한다.
  void _goToMonth(DateTime target) {
    final next = DateTime(target.year, target.month);
    if (next == _month) return;
    final yearChanged = next.year != _month.year;
    setState(() {
      _month = next;
      _selectionMode = false;
      _selectedIds.clear();
    });
    if (yearChanged) {
      _load();
    } else {
      setState(_refreshDerived);
    }
  }

  /// 달력을 띄워 특정 날짜를 고르면 그 달로 바로 이동한다.
  Future<void> _pickMonth() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _month,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) _goToMonth(picked);
  }

  /// 거래 목록에 보여줄 카테고리 라벨. 소분류면 "대분류 · 소분류"로 표시한다.
  String _categoryLabel(String id) {
    final category = _categoryById[id];
    if (category == null) return id;
    if (category.isTopLevel) return category.name;
    final parent = _categoryById[category.parentId];
    return parent == null ? category.name : '${parent.name} · ${category.name}';
  }

  @override
  Widget build(BuildContext context) {
    // 잠금/로딩 중이 아닐 때만 상단 날짜 선택을 보여준다(데이터가 있을 때만 의미).
    final showDate = !_loading && !_locked;
    return PopScope(
      // 선택 모드에서 뒤로가기는 앱을 닫지 않고 선택 모드를 빠져나간다.
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) _exitSelection();
      },
      child: Scaffold(
      appBar: _selectionMode
          ? _selectionAppBar()
          : AppBar(
        // leading/actions의 폭이 좌우 비대칭이라 centerTitle은 화면 정중앙을 보장하지
        // 못한다. 그래서 좌(장부)·중(날짜)·우(메뉴)를 한 Stack에 직접 배치해
        // 날짜를 화면 정중앙에 고정한다.
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: Stack(
          alignment: Alignment.center,
          children: [
            // 가운데(절대 중앙 고정): 날짜 선택(이전/다음 + 라벨 탭→달력).
            if (showDate)
              _MonthSelector(
                month: _month,
                yearView: _yearView,
                onPrev: () => _step(-1),
                onNext: () => _step(1),
                onPickDate: _pickMonth,
              ),
            // 왼쪽: 장부 선택. 가운데 날짜를 침범하지 않도록 폭을 제한한다.
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: InkWell(
                  onTap: _loading ? null : _openLedgerMenu,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _activeLedgerName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 오른쪽: 메뉴(검색·카테고리·분석·백업·보기 옵션을 한데 모음).
            // 잠긴 상태에선 그 장부의 데이터 접근을 막되, 백업/불러오기는 허용.
            Align(
              alignment: Alignment.centerRight,
              child: PopupMenuButton<String>(
                tooltip: '메뉴',
                icon: const Icon(Icons.more_vert),
                enabled: !_loading,
                onSelected: (value) {
                  switch (value) {
                    case 'today':
                      _goToMonth(DateTime.now());
                      break;
                    case 'year':
                      _toggleYearView(!_yearView);
                      break;
                    case 'manwon':
                      setState(() => _manWonUnit = !_manWonUnit);
                      _prefs.saveManWon(_manWonUnit);
                      break;
                    case 'analysis':
                      _openAnalysis();
                      break;
                    case 'search':
                      _openSearch();
                      break;
                    case 'categories':
                      _openCategories();
                      break;
                    case 'backup':
                      _openBackup();
                      break;
                    case 'help':
                      _openHelp();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem<String>(
                    value: 'today',
                    enabled: !_locked,
                    child: const ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(Icons.today_outlined),
                      title: Text('오늘로 이동'),
                    ),
                  ),
                  const PopupMenuDivider(),
                  CheckedPopupMenuItem<String>(
                    value: 'year',
                    checked: _yearView,
                    enabled: !_locked,
                    child: const Text('올해 보기'),
                  ),
                  CheckedPopupMenuItem<String>(
                    value: 'manwon',
                    checked: _manWonUnit,
                    enabled: !_locked,
                    child: const Text('만원 단위'),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(
                    value: 'search',
                    enabled: !_locked,
                    child: const ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(Icons.search),
                      title: Text('검색'),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'categories',
                    enabled: !_locked,
                    child: const ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(Icons.category_outlined),
                      title: Text('카테고리 관리'),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'analysis',
                    enabled: !_locked,
                    child: const ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(Icons.bar_chart_outlined),
                      title: Text('분석'),
                    ),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem<String>(
                    value: 'backup',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(Icons.backup_outlined),
                      title: Text('백업 / 불러오기'),
                    ),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem<String>(
                    value: 'help',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(Icons.help_outline),
                      title: Text('도움말'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      // 오른쪽 아래 버튼 묶음: 즐겨찾기 태그로 바로 검색하는 "청구"와 지출·수입 추가.
      // 추가 둘은 색(빨강/녹청)으로 구분하고, 청구는 보조 동작이라 다른 색으로 둔다.
      // 좁은 화면에서 행이 넘치지 않도록 FittedBox로 폭에 맞춰 함께 줄인다.
      floatingActionButton: (showDate && !_selectionMode)
          ? FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FloatingActionButton.extended(
                    heroTag: 'tagBilling',
                    backgroundColor:
                        Theme.of(context).colorScheme.secondaryContainer,
                    foregroundColor:
                        Theme.of(context).colorScheme.onSecondaryContainer,
                    onPressed: _openTagBilling,
                    icon: const Icon(Icons.request_quote_outlined),
                    label: const Text('청구'),
                  ),
                  const SizedBox(width: 12),
                  FloatingActionButton.extended(
                    heroTag: 'addExpense',
                    backgroundColor: AppColors.expense,
                    foregroundColor: Colors.white,
                    onPressed: () => _openAddForm('expense'),
                    icon: const Icon(Icons.add),
                    label: const Text('지출'),
                  ),
                  const SizedBox(width: 12),
                  FloatingActionButton.extended(
                    heroTag: 'addIncome',
                    backgroundColor: AppColors.income,
                    foregroundColor: Colors.white,
                    onPressed: () => _openAddForm('income'),
                    icon: const Icon(Icons.add),
                    label: const Text('수입'),
                  ),
                ],
              ),
            )
          : null,
      // 청구·지출·수입 버튼이 나타날 때 기본 스케일 애니메이션을 끈다(즉시 표시).
      floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _locked
              ? _buildLocked()
              : GestureDetector(
                  // 좌우로 휙 밀면 이전/다음 장부로 전환한다(애니메이션 없음).
                  // 선택 모드에서는 슬라이드 전환을 막는다.
                  // 목록이 비어 빈 공간이어도 드래그를 받도록 opaque로 둔다
                  // (기본 deferToChild면 자식이 그려진 영역에서만 제스처가 잡힌다).
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragEnd: _selectionMode
                      ? null
                      : (details) {
                          final v = details.primaryVelocity ?? 0;
                          if (v < -200) {
                            _swipeLedger(1); // 왼쪽으로 밀기 → 다음 장부
                          } else if (v > 200) {
                            _swipeLedger(-1); // 오른쪽으로 밀기 → 이전 장부
                          }
                        },
                  child: Center(
                  // 데스크톱 등 넓은 창에서 내용이 과하게 늘어나지 않도록 폭을 제한한다.
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      children: [
                        // 상단 메뉴와 요약(수입/지출/잔액)을 또렷이 가르는 구분선.
                        Container(
                          height: 3,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Theme.of(context).colorScheme.primary,
                                Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.15),
                              ],
                            ),
                          ),
                        ),
                        _SummaryBar(
                          transactions: _visible,
                          balance: _balance,
                          manWon: _manWonUnit,
                        ),
                        const Divider(height: 1),
                        Expanded(child: _buildList()),
                        if (_selectionMode) _buildSelectionActionBar(),
                      ],
                    ),
                  ),
                  ),
                ),
      ),
    );
  }

  /// 복수 선택 모드의 AppBar: 닫기 · 선택 건수 · 전체 선택/해제.
  PreferredSizeWidget _selectionAppBar() {
    final visible = _visible;
    final allSelected =
        visible.isNotEmpty && _selectedIds.length == visible.length;
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: '선택 취소',
        onPressed: _exitSelection,
      ),
      title: Text('${_selectedIds.length}건 선택'),
      actions: [
        TextButton(
          onPressed: visible.isEmpty
              ? null
              : () => setState(() {
                    if (allSelected) {
                      _selectedIds.clear();
                    } else {
                      _selectedIds
                        ..clear()
                        ..addAll(visible.map((t) => t.id));
                    }
                  }),
          child: Text(allSelected ? '전체 해제' : '전체 선택'),
        ),
      ],
    );
  }

  /// 복수 선택 모드 하단 작업 바: 삭제 · 태그 변경 · 다른 장부로 이동.
  Widget _buildSelectionActionBar() {
    final enabled = _selectedIds.isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Row(
          children: [
            OutlinedButton(
              onPressed: enabled ? _openBulkDelete : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.red,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: const Icon(Icons.delete_outline),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: enabled ? _openBulkTagChange : null,
                icon: const Icon(Icons.label_outline),
                label: const Text('태그 변경'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: enabled ? _openMoveToLedger : null,
                icon: const Icon(Icons.drive_file_move_outlined),
                label: const Text('장부 이동'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 잠긴 장부일 때 거래 목록 대신 보여주는 잠금 화면.
  Widget _buildLocked() {
    final ledger = _ledgerById(_activeLedgerId);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.lock_outline, size: 56, color: Colors.grey),
          const SizedBox(height: 16),
          Text(
            '"$_activeLedgerName" 장부가 잠겨 있습니다.',
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 4),
          const Text(
            '비밀번호를 입력하면 열 수 있습니다.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: ledger == null ? null : () => _promptUnlock(ledger),
            icon: const Icon(Icons.lock_open_outlined),
            label: const Text('비밀번호 입력'),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    final transactions = _visible;
    if (transactions.isEmpty) {
      return Center(
        child: Text(_yearView ? '올해 거래가 없습니다.' : '이 달의 거래가 없습니다.',
            style: const TextStyle(color: Colors.grey)),
      );
    }
    // 날짜별로 묶는다. _monthTransactions가 이미 최신 날짜순이라 순서대로 그룹이 쌓인다.
    final groups = <_DayGroup>[];
    for (final t in transactions) {
      if (groups.isEmpty || groups.last.date != t.date) {
        groups.add(_DayGroup(t.date, [t]));
      } else {
        groups.last.items.add(t);
      }
    }
    return ListView.builder(
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final group = groups[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DateHeader(
              date: group.date,
              income: group.income,
              expense: group.expense,
            ),
            for (final t in group.items)
              _TransactionTile(
                transaction: t,
                categoryName: _categoryLabel(t.categoryId),
                selectionMode: _selectionMode,
                selected: _selectedIds.contains(t.id),
                onTap: _selectionMode
                    ? () => _toggleSelected(t)
                    : () => _openEditForm(t),
                onLongPress: () => _enterSelection(t),
              ),
          ],
        );
      },
    );
  }
}

/// 같은 날짜의 거래 묶음. (목록을 날짜별로 그룹핑할 때 사용)
class _DayGroup {
  _DayGroup(this.date, this.items);

  final DateTime date;
  final List<Transaction> items;

  /// 그날 수입/지출 합계 (날짜 머리글에 표시).
  int get income =>
      items.where((t) => t.isIncome).fold(0, (s, t) => s + t.amount);
  int get expense =>
      items.where((t) => t.isExpense).fold(0, (s, t) => s + t.amount);
}

/// 날짜 그룹의 머리글. 왼쪽 `M월 d일`, 오른쪽에 그날 지출/수입 합계.
/// (한 화면 정보량을 늘리려고 비어 있던 머리글 오른쪽 공간을 합계로 채웠다)
class _DateHeader extends StatelessWidget {
  const _DateHeader({
    required this.date,
    required this.income,
    required this.expense,
  });

  final DateTime date;
  final int income;
  final int expense;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Text(
            '${date.month}월 ${date.day}일',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          const Spacer(),
          if (expense > 0)
            Text(
              '지출 ${formatThousands(expense)}',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.expense,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          if (expense > 0 && income > 0) const SizedBox(width: 8),
          if (income > 0)
            Text(
              '수입 ${formatThousands(income)}',
              style: TextStyle(
                fontSize: 11,
                color: Colors.teal.shade400,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

/// 이전/다음 화살표와 기간 표시(`yyyy년 M월`, 올해 보기면 `yyyy년`).
/// AppBar 가운데(장부선택과 메뉴 사이)에 놓여, 라벨을 누르면 달력이 떠서
/// 특정 날짜의 달로 바로 이동한다. "올해 보기" 토글은 메뉴에 있다.
class _MonthSelector extends StatelessWidget {
  const _MonthSelector({
    required this.month,
    required this.yearView,
    required this.onPrev,
    required this.onNext,
    required this.onPickDate,
  });

  final DateTime month;
  final bool yearView;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onPickDate;

  @override
  Widget build(BuildContext context) {
    final label =
        yearView ? '${month.year}년' : '${month.year}년 ${month.month}월';
    // AppBar 안 Stack의 정중앙에 놓이므로, 콘텐츠 폭만 차지하도록 min으로 둔다.
    // (max로 두면 화살표가 양끝으로 벌어져 좌우 위젯과 겹친다.)
    // 화살표 폭은 좁혀(36dp) 좌우 위젯과 함께 들어가게 한다.
    const compact = BoxConstraints(minWidth: 36, minHeight: 44);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          onPressed: onPrev,
          icon: const Icon(Icons.chevron_left),
          visualDensity: VisualDensity.compact,
          constraints: compact,
          padding: EdgeInsets.zero,
        ),
        InkWell(
          onTap: onPickDate,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              label,
              maxLines: 1,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        IconButton(
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right),
          visualDensity: VisualDensity.compact,
          constraints: compact,
          padding: EdgeInsets.zero,
        ),
      ],
    );
  }
}

/// 수입 / 지출(이번 달) / 잔액(전 기간 누적) 요약.
/// 각 항목을 옅은 색 카드로 묶어 한눈에 종류가 구분되도록 한다.
class _SummaryBar extends StatelessWidget {
  const _SummaryBar({
    required this.transactions,
    required this.balance,
    required this.manWon,
  });

  /// 이번 달 거래(수입·지출 합계 계산용).
  final List<Transaction> transactions;

  /// 표시 중인 달 말일까지의 전 기간 누적 잔액.
  final int balance;

  /// true면 금액을 만원 단위로 반올림해 표시한다.
  final bool manWon;

  /// 잔액 카드 색: 마이너스면 지출색(경고), 아니면 차분한 청색.
  static const Color _balancePositive = Color(0xFF4A6FA5);

  @override
  Widget build(BuildContext context) {
    var income = 0;
    var expense = 0;
    for (final t in transactions) {
      if (t.isIncome) {
        income += t.amount;
      } else {
        expense += t.amount;
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: _SummaryItem(
              icon: Icons.south_west,
              label: '수입',
              amount: income,
              color: AppColors.income,
              manWon: manWon,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _SummaryItem(
              icon: Icons.north_east,
              label: '지출',
              amount: expense,
              color: AppColors.expense,
              manWon: manWon,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _SummaryItem(
              icon: Icons.account_balance_wallet_outlined,
              label: '잔액',
              amount: balance,
              color: balance < 0 ? AppColors.expense : _balancePositive,
              manWon: manWon,
            ),
          ),
        ],
      ),
    );
  }
}

/// 요약 카드 한 칸: 옅은 색 배경 위에 [아이콘+라벨]과 금액.
class _SummaryItem extends StatelessWidget {
  const _SummaryItem({
    required this.icon,
    required this.label,
    required this.amount,
    required this.color,
    required this.manWon,
  });

  final IconData icon;
  final String label;
  final int amount;
  final Color color;
  final bool manWon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          // 금액이 길어도 카드를 넘지 않도록 폭에 맞춰 줄인다.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              manWon ? formatManWon(amount) : formatAmount(amount),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 16,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 거래 한 줄(고밀도): [카테고리 첫 글자 배지] 항목 ─ 금액.
/// 한 줄에 담아 한 화면에 더 많은 거래가 보이도록 했다. 카테고리는 가변이라
/// 아이콘 대신 (대분류) 첫 글자를 색 배지로 둔다. (날짜는 그룹 머리글이 보여준다)
class _TransactionTile extends StatelessWidget {
  const _TransactionTile({
    required this.transaction,
    required this.categoryName,
    required this.onTap,
    this.onLongPress,
    this.selectionMode = false,
    this.selected = false,
  });

  final Transaction transaction;
  final String categoryName;
  final VoidCallback onTap;

  /// 길게 누르면 복수 선택 모드로 진입한다.
  final VoidCallback? onLongPress;

  /// 선택 모드면 앞에 체크 표시를 두고, 선택된 줄은 옅게 강조한다.
  final bool selectionMode;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final income = transaction.isIncome;
    final color = income ? AppColors.income : AppColors.expense;
    final item = transaction.item.trim();
    // 항목이 비어 있는 옛 거래는 카테고리를 본문으로 둔다.
    final title = item.isEmpty ? categoryName : item;
    final badge = categoryName.isEmpty ? '·' : categoryName.substring(0, 1);
    // 배지 색은 (대분류) 카테고리에서 결정 → 같은 카테고리를 색으로 묶어 본다.
    final swatch = _badgeColor(categoryName);
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        color: selected ? primary.withValues(alpha: 0.08) : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Row(
          children: [
            if (selectionMode) ...[
              Icon(
                selected ? Icons.check_box : Icons.check_box_outline_blank,
                size: 20,
                color: selected ? primary : Colors.grey,
              ),
              const SizedBox(width: 10),
            ],
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: swatch?.shade100 ?? Colors.grey.shade200,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: swatch?.shade800 ?? Colors.grey.shade700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5),
                  ),
                  if (transaction.tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _TagChips(tags: transaction.tags),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatAmount(transaction.amount),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 13.5,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 카테고리 배지 색 팔레트. 차분한 톤으로 골라 한꺼번에 봐도 산만하지 않게 둔다.
const _badgePalette = <MaterialColor>[
  Colors.blue,
  Colors.green,
  Colors.deepOrange,
  Colors.purple,
  Colors.teal,
  Colors.pink,
  Colors.indigo,
  Colors.brown,
  Colors.cyan,
  Colors.amber,
  Colors.lightGreen,
  Colors.deepPurple,
];

/// 카테고리 라벨(`대분류 · 소분류`)의 대분류로 색을 정한다.
/// 같은 대분류의 거래는 늘 같은 색 배지를 받아 목록에서 시각적으로 묶인다.
MaterialColor? _badgeColor(String categoryLabel) {
  final key = categoryLabel.split(' · ').first;
  if (key.isEmpty) return null;
  var h = 0;
  for (final c in key.codeUnits) {
    h = h * 31 + c;
  }
  return _badgePalette[h.abs() % _badgePalette.length];
}

/// 거래에 붙은 태그를 작은 칩 줄로 보여준다(고밀도 목록을 해치지 않는 컴팩트 스타일).
class _TagChips extends StatelessWidget {
  const _TagChips({required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Wrap(
      spacing: 4,
      runSpacing: 2,
      children: [
        for (final tag in tags)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              tag,
              style: TextStyle(
                fontSize: 10,
                color: color,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
      ],
    );
  }
}
