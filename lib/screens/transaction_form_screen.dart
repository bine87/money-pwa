import 'package:flutter/material.dart';

import '../format.dart';
import '../data/recent_category_store.dart';
import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/transaction.dart';

/// 거래 추가/수정 화면.
///
/// 날짜 / 구분(수입·지출) / 항목 / 금액 / 카테고리 / 메모를 입력받아 저장한다.
/// 카테고리는 대분류 → 소분류 2단 드롭다운으로 고른다.
/// 선택한 대분류에 소분류가 없으면 대분류 자체가 거래의 카테고리가 된다.
/// [existing]이 주어지면 수정 모드로 동작한다(필드 미리 채움 + 삭제 버튼).
/// 변경(추가/수정/삭제)이 일어나면 `Navigator.pop(context, true)`로 알린다.
class TransactionFormScreen extends StatefulWidget {
  const TransactionFormScreen({
    super.key,
    required this.categories,
    required this.transactions,
    this.existing,
    this.initialType = 'expense',
  });

  /// 전체 카테고리(대분류·소분류 모두). 구분/대분류에 따라 화면에서 필터링한다.
  final List<Category> categories;
  final TransactionRepository transactions;

  /// 수정할 거래. null이면 추가 모드.
  final Transaction? existing;

  /// 추가 모드에서 처음 선택할 구분('expense' 또는 'income'). 수정 모드에선 무시.
  final String initialType;

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _itemController = TextEditingController();
  final _amountController = TextEditingController();
  final _memoController = TextEditingController();

  DateTime _date = DateTime.now();
  String _type = 'expense';

  /// 거래가 가리킬 카테고리. 소분류가 있으면 소분류, 없으면 leaf 대분류.
  Category? _category;
  bool _saving = false;

  late final RecentCategoryStore _recentStore;

  /// 구분별 최근 사용 카테고리 id. 추가 모드에서 기본 선택을 채우는 데 쓴다.
  Map<String, String> _recentByType = {};

  /// 사용자가 직접 카테고리를 고른 적이 있으면, 뒤늦게 도착한 최근값으로 덮지 않는다.
  bool _categoryTouched = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _recentStore = RecentCategoryStore(widget.transactions.paths);
    final existing = widget.existing;
    if (existing != null) {
      _date = existing.date;
      _type = existing.type;
      _itemController.text = existing.item;
      _amountController.text = formatThousands(existing.amount);
      _memoController.text = existing.memo;
      _applyCategoryId(existing.categoryId);
    } else {
      _type = widget.initialType;
    }
    _ensureSelection();
    // 추가 모드: 최근 사용한 카테고리를 비동기로 불러와 기본 선택에 반영한다.
    if (!_isEdit) _loadRecent();
  }

  /// 최근 카테고리 기록을 읽어, 사용자가 아직 직접 고르지 않았다면 반영한다.
  Future<void> _loadRecent() async {
    final map = await _recentStore.load();
    if (!mounted || _categoryTouched) return;
    setState(() {
      _recentByType = map;
      _preferRecent();
    });
  }

  /// 현재 구분의 최근 사용 카테고리가 선택 가능하면 그것으로 맞춘다.
  void _preferRecent() {
    final id = _recentByType[_type];
    if (id == null) return;
    for (final c in _selectable) {
      if (c.id == id) {
        _category = c;
        return;
      }
    }
  }

  @override
  void dispose() {
    _itemController.dispose();
    _amountController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  /// 현재 구분(type)의 대분류 목록. (이미 정렬된 목록이라고 가정)
  List<Category> get _topLevels =>
      widget.categories.where((c) => c.type == _type && c.isTopLevel).toList();

  /// 특정 대분류의 소분류 목록.
  List<Category> _childrenOf(Category parent) =>
      widget.categories.where((c) => c.parentId == parent.id).toList();

  /// 거래가 가리킬 수 있는 카테고리(소분류 또는 자식 없는 leaf 대분류) 목록.
  List<Category> get _selectable => [
    for (final c in widget.categories)
      if (c.type == _type && (!c.isTopLevel || _childrenOf(c).isEmpty)) c,
  ];

  /// [category]의 대분류. 이미 대분류면 자기 자신, 못 찾으면 null.
  Category? _parentOf(Category category) {
    if (category.isTopLevel) return category;
    for (final p in widget.categories) {
      if (p.id == category.parentId) return p;
    }
    return null;
  }

  /// 카테고리 필드/항목에 보여줄 텍스트. 소분류면 "대분류 > 소분류".
  String _labelOf(Category category) {
    if (category.isTopLevel) return category.name;
    final parent = _parentOf(category);
    return parent == null ? category.name : '${parent.name} > ${category.name}';
  }

  /// 기존 거래의 categoryId로부터 선택을 복원한다.
  void _applyCategoryId(String categoryId) {
    for (final c in widget.categories) {
      if (c.id == categoryId) {
        _category = c;
        return;
      }
    }
  }

  /// 현재 type에 맞게 선택을 유효한 값으로 맞춘다. (없으면 첫 항목)
  void _ensureSelection() {
    final selectable = _selectable;
    final current = _category;
    if (current == null || !selectable.any((c) => c.id == current.id)) {
      _category = selectable.isEmpty ? null : selectable.first;
    }
  }

  void _changeType(String type) {
    if (type == _type) return;
    setState(() {
      _type = type;
      _category = null;
      _ensureSelection();
      _preferRecent();
    });
  }

  /// 카테고리 선택 시트를 연다. 대분류를 고르면 같은 시트에서 바로 소분류를 고른다.
  Future<void> _pickCategory() async {
    final picked = await showModalBottomSheet<Category>(
      context: context,
      builder: (_) => _CategoryPicker(
        topLevels: _topLevels,
        childrenOf: _childrenOf,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _category = picked;
        _categoryTouched = true;
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final categoryId = _category?.id;
    if (categoryId == null) return;

    setState(() => _saving = true);
    final item = _itemController.text.trim();
    final amount = parseAmount(_amountController.text)!;
    final memo = _memoController.text.trim();
    final existing = widget.existing;

    // 다음 거래 추가 때 기본 선택으로 쓰도록 최근 카테고리를 기록한다(로컬 전용).
    await _recentStore.save(_type, categoryId);

    if (existing == null) {
      // 추가: id는 저장소가 날짜 기준으로 생성한다.
      await widget.transactions.add(
        Transaction(
          id: '',
          date: _date,
          type: _type,
          amount: amount,
          categoryId: categoryId,
          memo: memo,
          item: item,
        ),
      );
    } else if (existing.date.year == _date.year) {
      // 같은 연도 안의 수정: id를 유지한 채 교체한다.
      await widget.transactions.update(
        existing.copyWith(
          date: _date,
          type: _type,
          amount: amount,
          categoryId: categoryId,
          memo: memo,
          item: item,
        ),
      );
    } else {
      // 연도가 바뀐 수정: 기존 연도 파일에서 지우고 새 연도에 새 id로 추가한다.
      await widget.transactions.delete(existing.date.year, existing.id);
      await widget.transactions.add(
        Transaction(
          id: '',
          date: _date,
          type: _type,
          amount: amount,
          categoryId: categoryId,
          memo: memo,
          item: item,
        ),
      );
    }

    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('거래 삭제'),
        content: const Text('이 거래를 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _saving = true);
    await widget.transactions.delete(existing.date.year, existing.id);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final category = _category;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '거래 수정' : '거래 추가'),
        actions: [
          if (_isEdit)
            IconButton(
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
              tooltip: '삭제',
            ),
        ],
      ),
      body: Center(
        // 데스크톱 등 넓은 창에서 입력 폼이 과하게 늘어나지 않도록 폭을 제한한다.
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _DateField(date: _date, onTap: _pickDate),
                const SizedBox(height: 16),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'expense', label: Text('지출')),
                    ButtonSegment(value: 'income', label: Text('수입')),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => _changeType(s.first),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _itemController,
                  // 추가 모드에선 바로 입력할 수 있게 항목 칸에 포커스를 둔다.
                  autofocus: !_isEdit,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '항목',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if ((value ?? '').trim().isEmpty) return '항목을 입력하세요.';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _amountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: '금액',
                    suffixText: '원',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final amount = parseAmount(value ?? '');
                    if (amount == null) return '금액을 숫자로 입력하세요.';
                    if (amount <= 0) return '금액은 0보다 커야 합니다.';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                // 카테고리 선택. 탭하면 대분류→소분류를 한 시트에서 고른다.
                _CategoryField(
                  label: category == null ? null : _labelOf(category),
                  onTap: _pickCategory,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _memoController,
                  decoration: const InputDecoration(
                    labelText: '메모 (선택)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_isEdit ? '수정' : '저장'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 날짜를 보여주고 탭하면 날짜 선택기를 띄우는 입력 필드.
class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onTap});

  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: '날짜',
          border: OutlineInputBorder(),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(Transaction.formatDate(date)),
            const Icon(Icons.calendar_today, size: 18),
          ],
        ),
      ),
    );
  }
}

/// 선택한 카테고리를 "대분류 > 소분류" 텍스트로 보여주고, 탭하면 선택 시트를 연다.
class _CategoryField extends StatelessWidget {
  const _CategoryField({required this.label, required this.onTap});

  /// 표시할 텍스트. null이면 아직 선택 안 됨.
  final String? label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: '카테고리',
          border: OutlineInputBorder(),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label ?? '카테고리를 선택하세요',
              style: label == null
                  ? const TextStyle(color: Colors.grey)
                  : null,
            ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}

/// 카테고리 선택 시트. 대분류를 고르면 같은 시트에서 바로 소분류를 보여준다.
/// 소분류가 없는 대분류는 그 자체가 선택 결과가 된다. 결과는 Navigator.pop으로 돌려준다.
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
