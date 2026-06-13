import 'package:flutter/material.dart';

import '../colors.dart';
import '../format.dart';
import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/transaction.dart';

/// 가계부 분석 화면.
///
/// 날짜(월별/연별)와 카테고리(대분류→소분류) 두 축으로 지출·수입을 분석한다.
/// - **추이 차트**: 선택한 해의 12개월(월 보기) 또는 데이터가 있는 모든 연도(연 보기)의
///   막대 차트. 막대를 누르면 그 기간으로 바로 이동한다.
/// - **카테고리별**: 선택 기간 안에서 고른 타입(지출/수입)을 대분류별로 묶어
///   금액·비율·막대로 보여주고, 펼치면 소분류 내역을 본다.
///
/// 외부 차트 패키지 없이 기본 위젯으로만 그린다(앱 전반 정책: intl·차트 의존성 없음).
class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({
    super.key,
    required this.transactions,
    required this.categories,
  });

  final TransactionRepository transactions;

  /// 전체 카테고리(정렬됨). 라벨/트리 구성에 쓴다.
  final List<Category> categories;

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

/// 기간 묶음 단위.
enum _Grain { month, year }

class _AnalysisScreenState extends State<AnalysisScreen> {
  /// 분석할 거래 타입. 'expense'(지출) 또는 'income'(수입).
  String _type = 'expense';

  /// 기간 묶음 단위(월/연).
  _Grain _grain = _Grain.month;

  /// 선택 기준점. 월 보기는 연·월, 연 보기는 연도만 의미가 있다.
  late DateTime _anchor;

  /// 데이터 CSV가 있는 연도(오름차순). 연 보기 추이/이동 범위에 쓴다.
  List<int> _availableYears = [];

  /// 이미 디스크에서 읽어 온 연도별 거래 캐시. 같은 연도를 다시 읽지 않는다.
  final Map<int, List<Transaction>> _cache = {};

  /// id → 카테고리. 라벨·부모 조회에 쓴다.
  late Map<String, Category> _byId;

  bool _loading = true;

  // ── 계산 결과(_recompute가 채우고, build는 이 값만 읽는다) ──────────────

  /// 선택 기간의 수입/지출 합계.
  int _periodIncome = 0;
  int _periodExpense = 0;

  /// 추이 차트 막대들.
  List<_Bucket> _buckets = [];

  /// 선택 타입 기준 카테고리별 합계(대분류 그룹, 금액 내림차순).
  List<_Group> _groups = [];

  /// 선택 타입의 기간 총액(비율 분모).
  int _typeTotal = 0;

  /// 펼쳐 둔 대분류 그룹 id.
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    _byId = {for (final c in widget.categories) c.id: c};
    final now = DateTime.now();
    _anchor = DateTime(now.year, now.month);
    _init();
  }

  Future<void> _init() async {
    final years = await widget.transactions.years();
    if (!mounted) return;
    // 데이터가 있는데 기준 연도에 파일이 없으면, 가장 최근 데이터 연도로 맞춘다.
    if (years.isNotEmpty && !years.contains(_anchor.year)) {
      final latest = years.last;
      _anchor = DateTime(latest, _anchor.month);
    }
    setState(() => _availableYears = years);
    await _refresh();
  }

  /// 현재 보기에 필요한 연도를 캐시에 채운 뒤 집계를 다시 계산한다.
  Future<void> _refresh() async {
    setState(() => _loading = true);
    // 월 보기는 기준 연도 하나, 연 보기는 추이를 위해 모든 연도가 필요하다.
    final needed = _grain == _Grain.month
        ? <int>{_anchor.year}
        : _availableYears.toSet();
    for (final y in needed) {
      if (!_cache.containsKey(y)) {
        _cache[y] = await widget.transactions.load(y);
      }
    }
    if (!mounted) return;
    _recompute();
    setState(() => _loading = false);
  }

  /// 캐시된 거래로 요약·추이·카테고리 집계를 모두 다시 만든다(동기).
  void _recompute() {
    _computeSummaryAndTrend();
    _computeCategoryGroups();
  }

  /// 선택 기간의 거래(타입 무관). 요약·카테고리 집계의 공통 입력.
  List<Transaction> get _periodTxns {
    final year = _cache[_anchor.year] ?? const <Transaction>[];
    if (_grain == _Grain.year) return year;
    return year.where((t) => t.date.month == _anchor.month).toList();
  }

  void _computeSummaryAndTrend() {
    // 요약: 선택 기간의 수입/지출.
    var income = 0, expense = 0;
    for (final t in _periodTxns) {
      if (t.isIncome) {
        income += t.amount;
      } else {
        expense += t.amount;
      }
    }
    _periodIncome = income;
    _periodExpense = expense;

    // 추이: 월 보기는 기준 연도의 1~12월, 연 보기는 데이터 연도별.
    final buckets = <_Bucket>[];
    if (_grain == _Grain.month) {
      final txns = _cache[_anchor.year] ?? const <Transaction>[];
      final inc = List<int>.filled(13, 0); // 1..12 사용
      final exp = List<int>.filled(13, 0);
      for (final t in txns) {
        if (t.isIncome) {
          inc[t.date.month] += t.amount;
        } else {
          exp[t.date.month] += t.amount;
        }
      }
      for (var m = 1; m <= 12; m++) {
        buckets.add(_Bucket(
          label: '$m',
          anchor: DateTime(_anchor.year, m),
          income: inc[m],
          expense: exp[m],
          selected: m == _anchor.month,
        ));
      }
    } else {
      for (final y in _availableYears) {
        var inc = 0, exp = 0;
        for (final t in _cache[y] ?? const <Transaction>[]) {
          if (t.isIncome) {
            inc += t.amount;
          } else {
            exp += t.amount;
          }
        }
        buckets.add(_Bucket(
          // 연도 끝 두 자리(예: '26)로 축약해 좁은 막대에도 들어가게 한다.
          label: "'${(y % 100).toString().padLeft(2, '0')}",
          anchor: DateTime(y),
          income: inc,
          expense: exp,
          selected: y == _anchor.year,
        ));
      }
    }
    _buckets = buckets;
  }

  void _computeCategoryGroups() {
    final wantIncome = _type == 'income';
    // categoryId → 합계(선택 타입만).
    final sums = <String, int>{};
    var total = 0;
    for (final t in _periodTxns) {
      if (t.isIncome != wantIncome) continue;
      sums[t.categoryId] = (sums[t.categoryId] ?? 0) + t.amount;
      total += t.amount;
    }
    _typeTotal = total;

    // 대분류 id → 그룹. 미분류(카테고리를 못 찾는 거래)는 별도 그룹으로 모은다.
    final groups = <String, _Group>{};
    _Group groupFor(String id, String name) =>
        groups.putIfAbsent(id, () => _Group(id: id, name: name));

    sums.forEach((categoryId, amount) {
      final cat = _byId[categoryId];
      if (cat == null) {
        // 알 수 없는 카테고리(삭제됨 등) → 미분류 그룹의 잎으로.
        groupFor('__unknown__', '미분류')
            .children
            .add(_Leaf(name: categoryId, amount: amount));
        return;
      }
      if (cat.isTopLevel) {
        // 대분류에 직접 달린 거래는 그룹 자체 금액(self)에 더한다.
        groupFor(cat.id, cat.name).self += amount;
      } else {
        final parent = _byId[cat.parentId];
        final g = parent == null
            ? groupFor('__unknown__', '미분류')
            : groupFor(parent.id, parent.name);
        g.children.add(_Leaf(name: cat.name, amount: amount));
      }
    });

    final list = groups.values.toList();
    // 각 그룹의 소분류는 금액 내림차순.
    for (final g in list) {
      g.children.sort((a, b) => b.amount.compareTo(a.amount));
    }
    // 그룹은 합계 내림차순(미분류는 항상 끝으로).
    list.sort((a, b) {
      if (a.id == '__unknown__') return 1;
      if (b.id == '__unknown__') return -1;
      return b.total.compareTo(a.total);
    });
    _groups = list;
  }

  // ── 사용자 조작 ──────────────────────────────────────────────────────

  void _setType(String type) {
    if (type == _type) return;
    setState(() => _type = type);
    _recompute();
    setState(() {}); // 집계 반영
  }

  void _setGrain(_Grain grain) {
    if (grain == _grain) return;
    setState(() => _grain = grain);
    _refresh(); // 연 보기는 추가 연도 로드가 필요할 수 있다.
  }

  /// 추이 막대를 누르거나 화살표로 기간을 옮긴다.
  void _goTo(DateTime anchor) {
    final next = _grain == _Grain.month
        ? DateTime(anchor.year, anchor.month)
        : DateTime(anchor.year);
    if (next == _anchor) return;
    final yearChanged = next.year != _anchor.year;
    setState(() => _anchor = next);
    // 월 보기에서 같은 연도면 이미 캐시에 있으니 동기 재계산으로 충분하다.
    if (_grain == _Grain.month && !yearChanged) {
      _recompute();
      setState(() {});
    } else {
      _refresh();
    }
  }

  void _step(int delta) {
    _goTo(_grain == _Grain.month
        ? DateTime(_anchor.year, _anchor.month + delta)
        : DateTime(_anchor.year + delta));
  }

  // ── 빌드 ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('분석')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              _buildControls(),
              const Divider(height: 1),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'expense', label: Text('지출')),
                    ButtonSegment(value: 'income', label: Text('수입')),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => _setType(s.first),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SegmentedButton<_Grain>(
                  segments: const [
                    ButtonSegment(value: _Grain.month, label: Text('월별')),
                    ButtonSegment(value: _Grain.year, label: Text('연별')),
                  ],
                  selected: {_grain},
                  onSelectionChanged: (s) => _setGrain(s.first),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildPeriodSelector(),
        ],
      ),
    );
  }

  Widget _buildPeriodSelector() {
    final label = _grain == _Grain.month
        ? '${_anchor.year}년 ${_anchor.month}월'
        : '${_anchor.year}년';
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          onPressed: () => _step(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        IconButton(
          onPressed: () => _step(1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_availableYears.isEmpty) {
      return const Center(
        child: Text('분석할 거래가 없습니다.', style: TextStyle(color: Colors.grey)),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _buildSummary(),
        const Divider(height: 1),
        _buildTrend(),
        const Divider(height: 1),
        _buildCategoryBreakdown(),
      ],
    );
  }

  /// 선택 기간의 수입·지출·합계 요약.
  Widget _buildSummary() {
    final balance = _periodIncome - _periodExpense;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _summaryItem('수입', _periodIncome, AppColors.income),
          _summaryItem('지출', _periodExpense, AppColors.expense),
          _summaryItem('합계', balance,
              balance < 0 ? AppColors.expense : Colors.black87, sign: true),
        ],
      ),
    );
  }

  Widget _summaryItem(String label, int amount, Color color,
      {bool sign = false}) {
    final text = sign && amount > 0
        ? formatAmount(amount, sign: '+')
        : formatAmount(amount);
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 13)),
        const SizedBox(height: 4),
        Text(
          text,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.bold,
            fontSize: 15,
          ),
        ),
      ],
    );
  }

  /// 추이 막대 차트. 선택 타입(지출/수입) 기준 세로 막대.
  Widget _buildTrend() {
    final color = _type == 'income' ? AppColors.income : AppColors.expense;
    final values = _buckets
        .map((b) => _type == 'income' ? b.income : b.expense)
        .toList();
    final maxValue = values.fold<int>(0, (m, v) => v > m ? v : m);
    final title = _grain == _Grain.month
        ? '${_anchor.year}년 월별 ${_type == 'income' ? '수입' : '지출'} 추이'
        : '연도별 ${_type == 'income' ? '수입' : '지출'} 추이';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title,
              style: const TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 12),
          if (maxValue == 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('해당 기간에 내역이 없습니다.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, fontSize: 13)),
            )
          else
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < _buckets.length; i++)
                    Expanded(
                      child: _TrendBar(
                        value: values[i],
                        maxValue: maxValue,
                        label: _buckets[i].label,
                        color: color,
                        selected: _buckets[i].selected,
                        onTap: () => _goTo(_buckets[i].anchor),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 카테고리별(대분류→소분류) 분석. 선택 타입·기간 기준.
  Widget _buildCategoryBreakdown() {
    final color = _type == 'income' ? AppColors.income : AppColors.expense;
    final periodLabel = _grain == _Grain.month
        ? '${_anchor.month}월'
        : '${_anchor.year}년';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$periodLabel 카테고리별 ${_type == 'income' ? '수입' : '지출'}',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 8),
          if (_groups.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('해당 기간에 내역이 없습니다.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, fontSize: 13)),
            )
          else
            for (final g in _groups)
              _CategoryGroupTile(
                group: g,
                total: _typeTotal,
                color: color,
                expanded: _expanded.contains(g.id),
                onToggle: () => setState(() {
                  if (!_expanded.remove(g.id)) _expanded.add(g.id);
                }),
              ),
        ],
      ),
    );
  }
}

/// 추이 차트의 한 칸(월 또는 연).
class _Bucket {
  _Bucket({
    required this.label,
    required this.anchor,
    required this.income,
    required this.expense,
    required this.selected,
  });

  final String label;
  final DateTime anchor;
  final int income;
  final int expense;
  final bool selected;
}

/// 대분류 그룹: 자체 금액(self) + 소분류 잎들(children).
class _Group {
  _Group({required this.id, required this.name});

  final String id;
  final String name;

  /// 대분류에 직접 달린 거래 합계(소분류 없이 대분류로만 기록된 경우).
  int self = 0;
  final List<_Leaf> children = [];

  int get total => self + children.fold(0, (s, c) => s + c.amount);
}

/// 소분류 한 줄.
class _Leaf {
  _Leaf({required this.name, required this.amount});

  final String name;
  final int amount;
}

/// 세로 막대 하나(값/최댓값 비율로 높이 결정). 누르면 그 기간으로 이동.
class _TrendBar extends StatelessWidget {
  const _TrendBar({
    required this.value,
    required this.maxValue,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final int value;
  final int maxValue;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 0이 아니면 최소 높이를 줘서 아주 작은 값도 막대가 보이게 한다.
    final factor = maxValue == 0 ? 0.0 : value / maxValue;
    final barColor = selected ? color : color.withValues(alpha: 0.45);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              formatCompactAmount(value),
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontSize: 9,
                color: value == 0 ? Colors.transparent : Colors.grey.shade600,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            const SizedBox(height: 2),
            // 막대 영역(고정 높이) 안에서 비율만큼 채운다.
            SizedBox(
              height: 96,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: value == 0 ? 0.0 : factor.clamp(0.04, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontSize: 10,
                color: selected ? color : Colors.grey,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 대분류 한 줄: 이름·비율·금액 + 막대. 소분류가 있으면 펼쳐서 본다.
class _CategoryGroupTile extends StatelessWidget {
  const _CategoryGroupTile({
    required this.group,
    required this.total,
    required this.color,
    required this.expanded,
    required this.onToggle,
  });

  final _Group group;
  final int total;
  final Color color;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final ratio = total == 0 ? 0.0 : group.total / total;
    final percent = (ratio * 100).toStringAsFixed(1);
    final hasChildren = group.children.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: hasChildren ? onToggle : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      hasChildren
                          ? (expanded ? Icons.expand_more : Icons.chevron_right)
                          : Icons.remove,
                      size: 18,
                      color: hasChildren ? Colors.grey.shade600 : Colors.transparent,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        group.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                    Text('$percent%',
                        style: TextStyle(
                            color: Colors.grey.shade600, fontSize: 12)),
                    const SizedBox(width: 8),
                    Text(
                      formatAmount(group.total),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: Colors.grey.shade200,
                    valueColor: AlwaysStoppedAnimation(color),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          for (final leaf in group.children)
            Padding(
              padding: const EdgeInsets.only(left: 26, bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(leaf.name,
                        style: const TextStyle(fontSize: 13)),
                  ),
                  Text(
                    total == 0
                        ? ''
                        : '${(leaf.amount / total * 100).toStringAsFixed(1)}%',
                    style:
                        TextStyle(color: Colors.grey.shade500, fontSize: 11),
                  ),
                  const SizedBox(width: 8),
                  Text(formatAmount(leaf.amount),
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
        const Divider(height: 1),
      ],
    );
  }
}
