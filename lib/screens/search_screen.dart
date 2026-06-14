import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../colors.dart';
import '../format.dart';
import '../data/tag_repository.dart';
import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/search_query.dart';
import '../models/transaction.dart';
import 'transaction_form_screen.dart';

/// 기간 옵션 → 칩/요약에 쓰는 한글 라벨.
const _periodLabels = {
  SearchPeriod.thisMonth: '이번 달',
  SearchPeriod.recentTwoMonths: '최근 2개월',
  SearchPeriod.lastYear: '최근 1년',
  SearchPeriod.all: '전체',
};

/// AND/OR 결합 옵션 → 칩 라벨.
const _combineLabels = {
  SearchCombine.and: '모두 일치 (AND)',
  SearchCombine.or: '하나라도 일치 (OR)',
};

/// 거래 검색 화면.
///
/// 항목·금액(범위)·메모를 입력받아 AND/OR로 묶고, 기간(이번달/최근 1년/전체)
/// 안에서 일치하는 거래를 찾아 보여준다. 결과를 탭하면 수정 화면을 연다.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.categories,
    required this.transactions,
    required this.categoryLabel,
    this.initialTags,
    this.initialPeriod,
  });

  /// 거래 추가/수정 화면에 넘길 전체 카테고리.
  final List<Category> categories;
  final TransactionRepository transactions;

  /// categoryId → 표시용 한글 라벨(소분류면 "대분류 · 소분류").
  final String Function(String categoryId) categoryLabel;

  /// 진입 시 미리 선택해 둘 태그(홈의 "청구" 단축 진입 등). 주어지면 화면이 뜨자마자
  /// 그 태그로 자동 검색한다.
  final Set<String>? initialTags;

  /// 진입 시 기본 기간. 주어지지 않으면 기존 기본값(최근 1년)을 쓴다.
  final SearchPeriod? initialPeriod;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _itemController = TextEditingController();
  final _minController = TextEditingController();
  final _maxController = TextEditingController();
  final _memoController = TextEditingController();

  /// 사용자가 고른 카테고리 id(대분류·소분류 섞여 있을 수 있다). 비어 있으면 전체.
  final Set<String> _selectedCategoryIds = {};

  /// 사용자가 고른 태그. 비어 있으면 태그 조건 미사용.
  final Set<String> _selectedTags = {};

  /// 장부별 즐겨찾기 태그(태그 선택기에 보여줄 후보).
  late final TagRepository _tagRepo = TagRepository(widget.transactions.paths);
  List<String> _favoriteTags = [];

  SearchCombine _combine = SearchCombine.and;
  late SearchPeriod _period = widget.initialPeriod ?? SearchPeriod.lastYear;

  bool _searching = false;

  /// 검색 옵션 패널을 펼쳤는지. 검색에 결과가 있으면 접어 결과 영역을 넓히고,
  /// 결과가 없으면 자동으로 펼쳐 조건을 다시 손보게 한다.
  bool _optionsExpanded = true;

  /// 검색을 한 번이라도 실행했는지(첫 진입 안내와 "결과 없음"을 구분).
  bool _searched = false;
  List<Transaction> _results = [];

  /// 일괄 태그 변경을 위한 선택 모드 여부.
  bool _selectionMode = false;

  /// 선택 모드에서 체크된 거래 id 집합.
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    final initialTags = widget.initialTags;
    if (initialTags != null) _selectedTags.addAll(initialTags);
    _tagRepo.load().then((tags) {
      if (mounted) setState(() => _favoriteTags = tags);
    });
    // 태그를 미리 받고 들어왔으면(홈 "청구" 단축) 화면이 뜨자마자 자동 검색한다.
    if (initialTags != null && initialTags.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runSearch();
      });
    }
  }

  @override
  void dispose() {
    _itemController.dispose();
    _minController.dispose();
    _maxController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  /// 현재 입력값으로 [SearchQuery]를 만든다.
  SearchQuery _buildQuery() => SearchQuery(
        item: _itemController.text,
        memo: _memoController.text,
        amountMin: parseAmount(_minController.text),
        amountMax: parseAmount(_maxController.text),
        categoryIds: _expandedCategoryIds(),
        tags: {..._selectedTags},
        combine: _combine,
        period: _period,
      );

  /// 고른 카테고리를 매칭용 id 집합으로 펼친다. 대분류를 고르면 그 대분류 자신과
  /// 모든 소분류 id를 함께 담아, 그 대분류 아래 거래까지 모두 잡히게 한다.
  Set<String> _expandedCategoryIds() {
    if (_selectedCategoryIds.isEmpty) return const {};
    final childrenByParent = <String, List<String>>{};
    for (final c in widget.categories) {
      if (!c.isTopLevel) {
        childrenByParent.putIfAbsent(c.parentId, () => []).add(c.id);
      }
    }
    final out = <String>{};
    for (final id in _selectedCategoryIds) {
      out.add(id);
      out.addAll(childrenByParent[id] ?? const []);
    }
    return out;
  }

  /// 카테고리 다중 선택 다이얼로그. 대분류 + 그 아래 소분류를 체크박스로 고른다.
  Future<void> _pickCategories() async {
    final temp = {..._selectedCategoryIds};
    final topLevels = widget.categories.where((c) => c.isTopLevel).toList();
    final childrenByParent = <String, List<Category>>{};
    for (final c in widget.categories) {
      if (!c.isTopLevel) {
        childrenByParent.putIfAbsent(c.parentId, () => []).add(c);
      }
    }
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void toggle(String id, bool? on) => setLocal(() {
                if (on == true) {
                  temp.add(id);
                } else {
                  temp.remove(id);
                }
              });
          return AlertDialog(
            title: const Text('카테고리 선택'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final top in topLevels) ...[
                    CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        top.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      value: temp.contains(top.id),
                      onChanged: (v) => toggle(top.id, v),
                    ),
                    for (final child
                        in childrenByParent[top.id] ?? const <Category>[])
                      Padding(
                        padding: const EdgeInsets.only(left: 24),
                        child: CheckboxListTile(
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(child.name),
                          value: temp.contains(child.id),
                          onChanged: (v) => toggle(child.id, v),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              if (temp.isNotEmpty)
                TextButton(
                  onPressed: () => setLocal(temp.clear),
                  child: const Text('전체 해제'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, temp),
                child: const Text('확인'),
              ),
            ],
          );
        },
      ),
    );
    if (result == null) return;
    setState(() {
      _selectedCategoryIds
        ..clear()
        ..addAll(result);
    });
  }

  Future<void> _runSearch() async {
    final query = _buildQuery();
    final (from, to) = query.range(DateTime.now());
    setState(() => _searching = true);
    final inRange = await widget.transactions.loadRange(from, to);
    final matched = inRange.where(query.matches).toList()
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
    if (!mounted) return;
    setState(() {
      _results = matched;
      _searched = true;
      _searching = false;
      // 결과가 있으면 옵션을 접어 결과를 넓게 보여주고, 없으면 펼쳐 둔다.
      _optionsExpanded = matched.isEmpty;
    });
  }

  /// 결과를 탭하면 수정 화면을 열고, 변경됐으면 같은 조건으로 다시 검색한다.
  Future<void> _openEdit(Transaction transaction) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          categories: widget.categories,
          transactions: widget.transactions,
          existing: transaction,
        ),
      ),
    );
    if (changed == true) await _runSearch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('검색')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              _buildOptionsPanel(),
              const Divider(height: 1),
              Expanded(child: _buildResults()),
            ],
          ),
        ),
      ),
    );
  }

  /// 접을 수 있는 검색 옵션 패널. 헤더를 탭하면 펼침/접힘을 토글한다.
  Widget _buildOptionsPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => setState(() => _optionsExpanded = !_optionsExpanded),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                const Icon(Icons.tune, size: 20),
                const SizedBox(width: 8),
                const Text(
                  '검색 옵션',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 12),
                if (!_optionsExpanded)
                  Expanded(
                    child: Text(
                      _summary(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  )
                else
                  const Spacer(),
                Icon(_optionsExpanded ? Icons.expand_less : Icons.expand_more),
              ],
            ),
          ),
        ),
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 200),
          crossFadeState: _optionsExpanded
              ? CrossFadeState.showFirst
              : CrossFadeState.showSecond,
          firstChild: _buildForm(),
          secondChild: const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  /// 접힌 헤더에 보여줄 현재 조건 요약(기간 + 결합 + 사용 중인 필드).
  String _summary() {
    final parts = <String>[_periodLabels[_period]!];
    final item = _itemController.text.trim();
    if (item.isNotEmpty) parts.add('항목 "$item"');
    if (_selectedCategoryIds.isNotEmpty) {
      parts.add('카테고리 ${_selectedCategoryIds.length}개');
    }
    if (_selectedTags.isNotEmpty) parts.add('태그 ${_selectedTags.length}개');
    if (_minController.text.trim().isNotEmpty ||
        _maxController.text.trim().isNotEmpty) {
      parts.add('금액');
    }
    if (_memoController.text.trim().isNotEmpty) parts.add('메모');
    final combineLabel = _combine == SearchCombine.and ? 'AND' : 'OR';
    return parts.length == 1
        ? parts.first
        : '${parts.join(' · ')} ($combineLabel)';
  }

  /// 칩 그룹 위에 붙이는 작은 섹션 라벨.
  Widget _fieldLabel(String text) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 5),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Colors.grey[700],
          ),
        ),
      );

  Widget _buildForm() {
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    // 옵션 패널 전체를 한 단계 축소한다(글자 ~15% + 컴팩트 밀도 + 좁힌 여백 ≈ 30%).
    return Theme(
      data: theme.copyWith(visualDensity: VisualDensity.compact),
      child: MediaQuery(
        data: media.copyWith(textScaler: const TextScaler.linear(0.85)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _itemController,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: '항목',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _runSearch(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _amountField(_minController, '최소 금액')),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Text('~'),
                  ),
                  Expanded(child: _amountField(_maxController, '최대 금액')),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _memoController,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: '메모',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _runSearch(),
              ),
              const SizedBox(height: 8),
              _buildCategorySelector(),
              const SizedBox(height: 8),
              _buildTagSelector(),
              const SizedBox(height: 10),
              _fieldLabel('기간'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in _periodLabels.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: _period == entry.key,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (_) => setState(() => _period = entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _fieldLabel('조건 결합'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in _combineLabels.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: _combine == entry.key,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (_) => setState(() => _combine = entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _searching ? null : _runSearch,
                icon: const Icon(Icons.search),
                label: const Text('검색'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategorySelector() {
    final selected = _selectedCategoryIds.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _pickCategories,
          icon: const Icon(Icons.category_outlined),
          label: Text(
            selected.isEmpty
                ? '카테고리 — 전체'
                : '카테고리 ${selected.length}개 선택됨',
          ),
        ),
        if (selected.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final id in selected)
                Chip(
                  label: Text(widget.categoryLabel(id)),
                  onDeleted: () =>
                      setState(() => _selectedCategoryIds.remove(id)),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildTagSelector() {
    final selected = _selectedTags.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _pickTags,
          icon: const Icon(Icons.label_outline),
          label: Text(
            selected.isEmpty ? '태그 — 전체' : '태그 ${selected.length}개 선택됨',
          ),
        ),
        if (selected.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in selected)
                Chip(
                  label: Text(tag),
                  onDeleted: () => setState(() => _selectedTags.remove(tag)),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// 태그 다중 선택 다이얼로그. 즐겨찾기 태그를 체크박스로 고른다.
  Future<void> _pickTags() async {
    final temp = {..._selectedTags};
    // 즐겨찾기 + 이미 고른 태그(즐겨찾기에 없을 수도 있다)를 후보로 합친다.
    final candidates = <String>[
      ..._favoriteTags,
      for (final t in _selectedTags)
        if (!_favoriteTags.contains(t)) t,
    ];
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void toggle(String tag, bool? on) => setLocal(() {
                if (on == true) {
                  temp.add(tag);
                } else {
                  temp.remove(tag);
                }
              });
          return AlertDialog(
            title: const Text('태그 선택'),
            content: SizedBox(
              width: double.maxFinite,
              child: candidates.isEmpty
                  ? const Text('즐겨찾기 태그가 없습니다.')
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final tag in candidates)
                          CheckboxListTile(
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(tag),
                            value: temp.contains(tag),
                            onChanged: (v) => toggle(tag, v),
                          ),
                      ],
                    ),
            ),
            actions: [
              if (temp.isNotEmpty)
                TextButton(
                  onPressed: () => setLocal(temp.clear),
                  child: const Text('전체 해제'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, temp),
                child: const Text('확인'),
              ),
            ],
          );
        },
      ),
    );
    if (result == null) return;
    setState(() {
      _selectedTags
        ..clear()
        ..addAll(result);
    });
  }

  Widget _amountField(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [ThousandsInputFormatter()],
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        labelText: label,
        suffixText: '원',
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onSubmitted: (_) => _runSearch(),
    );
  }

  /// 현재 검색 결과를 카카오톡 등에 보낼 텍스트로 만든다.
  /// 제목(선택한 태그) + `날짜 항목 금액` 줄들 + 합계(섞이면 수입/지출 분리).
  String _buildShareText() {
    final title = _selectedTags.isNotEmpty ? _selectedTags.join(', ') : '검색';
    final buf = StringBuffer()..writeln('[$title 내역]');
    var income = 0;
    var expense = 0;
    for (final t in _results) {
      final raw = t.item.trim();
      final item = raw.isEmpty ? widget.categoryLabel(t.categoryId) : raw;
      buf.writeln(
          '${t.date.month}/${t.date.day}  $item  ${formatAmount(t.amount)}');
      if (t.isIncome) {
        income += t.amount;
      } else {
        expense += t.amount;
      }
    }
    buf.writeln('────────────');
    if (income > 0 && expense > 0) {
      buf.writeln(
          '수입 ${formatAmount(income)} · 지출 ${formatAmount(expense)} (${_results.length}건)');
    } else {
      buf.writeln('합계 ${formatAmount(income + expense)} (${_results.length}건)');
    }
    return buf.toString().trimRight();
  }

  /// 검색 결과를 텍스트로 만들어 미리보기 시트를 띄운다.
  /// 시트에서 클립보드 복사 또는 시스템 공유(카카오톡 등)를 고를 수 있다.
  Future<void> _shareResults() async {
    final text = _buildShareText();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('내역 공유',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 280),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    text,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        // await 전에 컨텍스트 의존 객체를 미리 잡아 둔다.
                        final messenger = ScaffoldMessenger.of(context);
                        final navigator = Navigator.of(ctx);
                        await Clipboard.setData(ClipboardData(text: text));
                        navigator.pop();
                        messenger
                          ..hideCurrentSnackBar()
                          ..showSnackBar(const SnackBar(
                              content: Text('내역을 복사했습니다.')));
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('복사'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await SharePlus.instance
                            .share(ShareParams(text: text));
                      },
                      icon: const Icon(Icons.ios_share),
                      label: const Text('공유'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 결과 헤더 텍스트: 건수 + 금액 합계. 수입/지출이 섞여 있으면 각각 나눠 적고,
  /// 한 종류뿐이면(태그 필터의 보통 경우) `합계`로 묶어 보여준다.
  String _resultSummary() {
    var income = 0;
    var expense = 0;
    for (final t in _results) {
      if (t.isIncome) {
        income += t.amount;
      } else {
        expense += t.amount;
      }
    }
    final count = '${_results.length}건';
    if (income > 0 && expense > 0) {
      return '$count · 수입 ${formatAmount(income)} · 지출 ${formatAmount(expense)}';
    }
    return '$count · 합계 ${formatAmount(income + expense)}';
  }

  Widget _buildResults() {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!_searched) {
      return const Center(
        child: Text(
          '조건을 입력하고 검색하세요.',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }
    if (_results.isEmpty) {
      return const Center(
        child: Text('검색 결과가 없습니다.', style: TextStyle(color: Colors.grey)),
      );
    }
    final allSelected =
        _results.isNotEmpty && _selectedIds.length == _results.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _selectionMode
                      ? '${_selectedIds.length}건 선택'
                      : _resultSummary(),
                  style: const TextStyle(color: Colors.grey, fontSize: 13),
                ),
              ),
              if (!_selectionMode) ...[
                IconButton(
                  tooltip: '내역 공유',
                  visualDensity: VisualDensity.compact,
                  onPressed: _shareResults,
                  icon: const Icon(Icons.ios_share, size: 20),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _selectionMode = true),
                  icon: const Icon(Icons.checklist, size: 18),
                  label: const Text('선택'),
                ),
              ] else ...[
                TextButton(
                  onPressed: () => setState(() {
                    if (allSelected) {
                      _selectedIds.clear();
                    } else {
                      _selectedIds
                        ..clear()
                        ..addAll(_results.map((t) => t.id));
                    }
                  }),
                  child: Text(allSelected ? '전체 해제' : '전체 선택'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _selectionMode = false;
                    _selectedIds.clear();
                  }),
                  child: const Text('취소'),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _results.length,
            itemBuilder: (context, index) {
              final t = _results[index];
              return _ResultTile(
                transaction: t,
                categoryName: widget.categoryLabel(t.categoryId),
                selectionMode: _selectionMode,
                selected: _selectedIds.contains(t.id),
                onTap: _selectionMode
                    ? () => setState(() {
                          if (!_selectedIds.remove(t.id)) {
                            _selectedIds.add(t.id);
                          }
                        })
                    : () => _openEdit(t),
              );
            },
          ),
        ),
        if (_selectionMode)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _selectedIds.isEmpty
                          ? null
                          : _openBulkCategoryChange,
                      icon: const Icon(Icons.category_outlined, size: 18),
                      label: const Text('카테고리 변경'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          _selectedIds.isEmpty ? null : _openBulkTagChange,
                      icon: const Icon(Icons.label, size: 18),
                      label: const Text('태그 변경'),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// 선택된 거래들의 태그를 일괄 변경하는 다이얼로그를 연다.
  /// `제거할 태그`(선택 거래에 실제로 붙은 태그)와 `추가할 태그`(즐겨찾기/직접 입력)를
  /// 고르면 각 거래에 `tags = (tags − 제거) + 추가`를 적용한다.
  Future<void> _openBulkTagChange() async {
    final selected =
        _results.where((t) => _selectedIds.contains(t.id)).toList();
    if (selected.isEmpty) return;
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
                      for (final tag in _favoriteTags)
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
                        if (!_favoriteTags.contains(tag))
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
    for (final t in selected) {
      final next = t.tags.where((x) => !toRemove.contains(x)).toList();
      for (final add in toAdd) {
        if (!next.contains(add)) next.add(add);
      }
      // 변경이 없으면(제거·추가 결과가 원래와 같으면) 저장을 건너뛴다.
      if (next.length == t.tags.length && next.every(t.tags.contains)) {
        continue;
      }
      await widget.transactions.update(t.copyWith(tags: next));
    }
    if (!mounted) return;
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
    await _runSearch();
  }

  /// 선택된 거래들의 카테고리를 일괄 변경한다. 대분류→소분류 시트에서 대상
  /// 카테고리를 하나 고르면 선택 거래 전부의 categoryId를 그것으로 바꾼다.
  /// 카테고리는 수입/지출 type이 있어, 수입·지출이 섞인 선택은 한 번에 못 바꾸므로 막는다.
  Future<void> _openBulkCategoryChange() async {
    final selected =
        _results.where((t) => _selectedIds.contains(t.id)).toList();
    if (selected.isEmpty) return;
    final types = selected.map((t) => t.type).toSet();
    if (types.length > 1) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('수입과 지출이 섞여 있어 카테고리를 한 번에 바꿀 수 없습니다.'),
        ));
      return;
    }
    final type = types.first;
    final topLevels =
        widget.categories.where((c) => c.type == type && c.isTopLevel).toList();
    List<Category> childrenOf(Category parent) =>
        widget.categories.where((c) => c.parentId == parent.id).toList();
    final picked = await showModalBottomSheet<Category>(
      context: context,
      builder: (_) => _CategoryPicker(
        topLevels: topLevels,
        childrenOf: childrenOf,
      ),
    );
    if (picked == null) return;
    await _applyBulkCategoryChange(selected, picked.id);
  }

  /// 선택된 각 거래의 categoryId를 [categoryId]로 바꿔 저장한다.
  /// 이미 같은 카테고리면 건너뛴다.
  Future<void> _applyBulkCategoryChange(
    List<Transaction> selected,
    String categoryId,
  ) async {
    for (final t in selected) {
      if (t.categoryId == categoryId) continue;
      await widget.transactions.update(t.copyWith(categoryId: categoryId));
    }
    if (!mounted) return;
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
    await _runSearch();
  }
}

/// 검색 결과 한 줄: 날짜 + 항목/카테고리 + 금액. (목록은 여러 달에 걸칠 수 있어
/// 거래 화면과 달리 날짜를 함께 보여준다.)
class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.transaction,
    required this.categoryName,
    required this.onTap,
    this.selectionMode = false,
    this.selected = false,
  });

  final Transaction transaction;
  final String categoryName;
  final VoidCallback onTap;

  /// 선택 모드면 앞에 체크박스를 보여주고 탭으로 선택을 토글한다.
  final bool selectionMode;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = transaction.isIncome ? AppColors.income : AppColors.expense;
    final sign = transaction.isIncome ? '+' : '-';
    final item = transaction.item.trim();
    final title = item.isEmpty ? categoryName : item;
    return ListTile(
      onTap: onTap,
      selected: selectionMode && selected,
      leading: selectionMode
          ? Checkbox(value: selected, onChanged: (_) => onTap())
          : null,
      title: Text(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.isEmpty
                ? Transaction.formatDate(transaction.date)
                : '${Transaction.formatDate(transaction.date)} · $categoryName',
          ),
          if (transaction.tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _TagChips(tags: transaction.tags),
            ),
        ],
      ),
      trailing: Text(
        formatAmount(transaction.amount, sign: sign),
        style: TextStyle(color: color, fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// 카테고리 선택 시트. 대분류를 고르면 같은 시트에서 바로 소분류를 보여준다.
/// 소분류가 없는 대분류는 그 자체가 선택 결과가 된다. 결과는 Navigator.pop으로 돌려준다.
/// (일괄 카테고리 변경에서 대상 카테고리 하나를 고르는 데 쓴다.)
class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({required this.topLevels, required this.childrenOf});

  final List<Category> topLevels;
  final List<Category> Function(Category) childrenOf;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  /// 소분류를 보고 있는 대분류. null이면 대분류 목록을 보여준다.
  Category? _open;

  @override
  Widget build(BuildContext context) {
    final open = _open;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: open == null ? _topLevelView() : _childView(open),
      ),
    );
  }

  /// 대분류 목록. 소분류가 있으면 화살표를 보여주고 탭 시 소분류로 들어간다.
  List<Widget> _topLevelView() {
    return [
      const ListTile(title: Text('카테고리 선택')),
      const Divider(height: 1),
      Flexible(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in widget.topLevels)
              ListTile(
                title: Text(c.name),
                trailing: widget.childrenOf(c).isEmpty
                    ? null
                    : const Icon(Icons.chevron_right),
                onTap: () {
                  if (widget.childrenOf(c).isEmpty) {
                    Navigator.pop(context, c);
                  } else {
                    setState(() => _open = c);
                  }
                },
              ),
          ],
        ),
      ),
    ];
  }

  /// 특정 대분류의 소분류 목록. 맨 위 항목으로 대분류 목록으로 돌아간다.
  List<Widget> _childView(Category parent) {
    return [
      ListTile(
        leading: const Icon(Icons.arrow_back),
        title: Text(parent.name),
        onTap: () => setState(() => _open = null),
      ),
      const Divider(height: 1),
      Flexible(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in widget.childrenOf(parent))
              ListTile(
                title: Text(c.name),
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
      ),
    ];
  }
}

/// 거래에 붙은 태그를 작은 칩 줄로 보여준다(컴팩트 스타일).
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
