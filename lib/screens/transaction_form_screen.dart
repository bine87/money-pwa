import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../data/recent_category_store.dart';
import '../data/tag_repository.dart';
import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/transaction.dart';
import '../sms/card_sms_parser.dart';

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
    this.onMoveToLedger,
  });

  /// 전체 카테고리(대분류·소분류 모두). 구분/대분류에 따라 화면에서 필터링한다.
  final List<Category> categories;
  final TransactionRepository transactions;

  /// 수정할 거래. null이면 추가 모드.
  final Transaction? existing;

  /// 추가 모드에서 처음 선택할 구분('expense' 또는 'income'). 수정 모드에선 무시.
  final String initialType;

  /// 수정 모드에서 이 거래를 다른 장부로 이동한다. 대상 선택·비번 확인은 홈이
  /// 맡고, 실제 이동이 일어났으면 true를 돌려준다. null이면 이동 버튼을 숨긴다.
  final Future<bool> Function(Transaction)? onMoveToLedger;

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
  late final TagRepository _tagRepo;

  /// 이 거래에 부착된 태그.
  List<String> _selectedTags = [];

  /// 장부별 즐겨찾기 태그(태그 추가 시트에서 보여준다).
  List<String> _favoriteTags = [];

  /// 구분별 최근 사용 카테고리 id. 추가 모드에서 기본 선택을 채우는 데 쓴다.
  Map<String, String> _recentByType = {};

  /// 사용자가 직접 카테고리를 고른 적이 있으면, 뒤늦게 도착한 최근값으로 덮지 않는다.
  bool _categoryTouched = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _recentStore = RecentCategoryStore(widget.transactions.paths);
    _tagRepo = TagRepository(widget.transactions.paths);
    final existing = widget.existing;
    if (existing != null) {
      _date = existing.date;
      _type = existing.type;
      _itemController.text = existing.item;
      _amountController.text = formatThousands(existing.amount);
      _memoController.text = existing.memo;
      _selectedTags = List.of(existing.tags);
      _applyCategoryId(existing.categoryId);
    } else {
      _type = widget.initialType;
    }
    _ensureSelection();
    // 추가 모드: 최근 사용한 카테고리를 비동기로 불러와 기본 선택에 반영한다.
    if (!_isEdit) _loadRecent();
    _loadFavoriteTags();
  }

  /// 즐겨찾기 태그를 비동기로 불러온다.
  Future<void> _loadFavoriteTags() async {
    final tags = await _tagRepo.load();
    if (!mounted) return;
    setState(() => _favoriteTags = tags);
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

  /// 태그 추가 시트를 연다. 닫히면 선택 태그를 갱신하고 즐겨찾기를 재로드한다.
  Future<void> _pickTags() async {
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TagPicker(
        tagRepo: _tagRepo,
        selected: List.of(_selectedTags),
        favorites: List.of(_favoriteTags),
      ),
    );
    if (!mounted) return;
    if (result != null) setState(() => _selectedTags = result);
    // 시트 안에서 즐겨찾기를 추가/삭제했을 수 있으니 다시 읽는다.
    _loadFavoriteTags();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 클립보드의 카드 승인 문자를 파싱해 구분(지출)·금액·날짜·항목을 채운다.
  /// 등록되지 않은 문자를 수동으로 옮겨 적을 때 쓴다. 카테고리·메모·태그는 건드리지 않는다.
  Future<void> _parseFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast('클립보드가 비어 있습니다. 문자를 복사한 뒤 다시 시도하세요.');
      return;
    }
    final parsed = CardSmsParser.parse(text, DateTime.now());
    if (parsed == null) {
      _toast('문자에서 금액을 찾지 못했습니다.');
      return;
    }
    setState(() {
      // 카드 승인은 지출. 구분이 바뀌면 카테고리 선택을 유효하게 다시 맞춘다.
      if (_type != 'expense') {
        _type = 'expense';
        _category = null;
        _ensureSelection();
        _preferRecent();
      }
      _date = parsed.date;
      _amountController.text = formatThousands(parsed.amount);
      if (parsed.item.isNotEmpty) _itemController.text = parsed.item;
    });
    _toast('문자에서 금액·날짜·항목을 채웠습니다. 확인 후 저장하세요.');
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
          tags: _selectedTags,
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
          tags: _selectedTags,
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
          tags: _selectedTags,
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

  /// 이 거래를 다른 장부로 이동한다. 홈이 대상 장부를 고르고 옮긴 뒤 true를
  /// 돌려주면 화면을 닫아(pop true) 홈이 목록을 다시 읽게 한다.
  Future<void> _moveToLedger() async {
    final existing = widget.existing;
    final move = widget.onMoveToLedger;
    if (existing == null || move == null) return;
    setState(() => _saving = true);
    final moved = await move(existing);
    if (!mounted) return;
    if (moved) {
      Navigator.pop(context, true);
    } else {
      setState(() => _saving = false);
    }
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
            // 입력 폼 전체를 한 단계 축소한다(글자 ~15% + 컴팩트 밀도 + 좁힌 여백 ≈ 30%).
            child: Theme(
              data: Theme.of(context)
                  .copyWith(visualDensity: VisualDensity.compact),
              child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(0.85)),
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _parseFromClipboard,
                      icon: const Icon(Icons.content_paste_go),
                      label: const Text('클립보드 문자 파싱'),
                    ),
                    const SizedBox(height: 10),
                    _DateField(date: _date, onTap: _pickDate),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'expense', label: Text('지출')),
                        ButtonSegment(value: 'income', label: Text('수입')),
                      ],
                      selected: {_type},
                      onSelectionChanged: (s) => _changeType(s.first),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _itemController,
                      // 추가 모드에선 바로 입력할 수 있게 항목 칸에 포커스를 둔다.
                      autofocus: !_isEdit,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '항목',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (value) {
                        if ((value ?? '').trim().isEmpty) return '항목을 입력하세요.';
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _amountController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: '금액',
                        suffixText: '원',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (value) {
                        final amount = parseAmount(value ?? '');
                        if (amount == null) return '금액을 숫자로 입력하세요.';
                        if (amount <= 0) return '금액은 0보다 커야 합니다.';
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    // 카테고리 선택. 탭하면 대분류→소분류를 한 시트에서 고른다.
                    _CategoryField(
                      label: category == null ? null : _labelOf(category),
                      onTap: _pickCategory,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _memoController,
                      decoration: const InputDecoration(
                        labelText: '메모 (선택)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _TagField(
                      tags: _selectedTags,
                      onAdd: _pickTags,
                      onDeleted: (tag) =>
                          setState(() => _selectedTags.remove(tag)),
                    ),
                    const SizedBox(height: 16),
                    if (_isEdit && widget.onMoveToLedger != null)
                      Row(
                        children: [
                          // 이동 버튼은 수정보다 작게(가로 4 : 6).
                          Expanded(
                            flex: 4,
                            child: OutlinedButton.icon(
                              onPressed: _saving ? null : _moveToLedger,
                              icon: const Icon(
                                  Icons.drive_file_move_outlined,
                                  size: 18),
                              label: const Text('장부 이동'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 6,
                            child: FilledButton(
                              onPressed: _saving ? null : _save,
                              child: const Text('수정'),
                            ),
                          ),
                        ],
                      )
                    else
                      FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(_isEdit ? '수정' : '저장'),
                      ),
                  ],
                ),
              ),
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
          isDense: true,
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
          isDense: true,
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

/// 거래에 부착된 태그를 칩으로 보여주고, "태그 추가" 버튼으로 시트를 연다.
class _TagField extends StatelessWidget {
  const _TagField({
    required this.tags,
    required this.onAdd,
    required this.onDeleted,
  });

  final List<String> tags;
  final VoidCallback onAdd;
  final void Function(String tag) onDeleted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in tags)
                  Chip(
                    label: Text(tag),
                    onDeleted: () => onDeleted(tag),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
        OutlinedButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.label_outline),
          label: const Text('태그 추가'),
        ),
      ],
    );
  }
}

/// 태그 추가 시트.
///
/// 상단에서 직접 입력해 태그를 달 수 있고, "자주 쓰는 태그"의 즐겨찾기를 탭해
/// 토글한다. 연필 아이콘으로 편집 모드에 들어가면 즐겨찾기를 추가·삭제할 수 있고
/// (즉시 [TagRepository]에 저장), 닫으면 갱신된 거래 태그 목록을 돌려준다.
class _TagPicker extends StatefulWidget {
  const _TagPicker({
    required this.tagRepo,
    required this.selected,
    required this.favorites,
  });

  final TagRepository tagRepo;

  /// 시트를 열 때 거래에 이미 달려 있던 태그.
  final List<String> selected;

  /// 시트를 열 때의 즐겨찾기 목록.
  final List<String> favorites;

  @override
  State<_TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<_TagPicker> {
  final _inputController = TextEditingController();
  late List<String> _selected;
  late List<String> _favorites;

  /// 즐겨찾기 편집 모드(칩에 삭제 버튼 + 즐겨찾기 추가 노출).
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _selected = List.of(widget.selected);
    _favorites = List.of(widget.favorites);
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  /// 직접 입력한 텍스트를 거래 태그에 추가한다.
  void _addTyped() {
    final tag = _inputController.text.trim();
    if (tag.isEmpty) return;
    setState(() {
      if (!_selected.contains(tag)) _selected.add(tag);
      _inputController.clear();
    });
  }

  void _toggle(String tag) {
    setState(() {
      if (_selected.contains(tag)) {
        _selected.remove(tag);
      } else {
        _selected.add(tag);
      }
    });
  }

  /// 즐겨찾기 한 개를 삭제한다(즉시 저장).
  Future<void> _removeFavorite(String tag) async {
    final updated = await widget.tagRepo.remove(tag);
    if (!mounted) return;
    setState(() => _favorites = updated);
  }

  /// 즐겨찾기 추가 다이얼로그를 띄운다(즉시 저장).
  Future<void> _addFavorite() async {
    final controller = TextEditingController();
    final tag = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('즐겨찾기 태그 추가'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '태그 이름'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('추가'),
          ),
        ],
      ),
    );
    controller.dispose();
    final trimmed = (tag ?? '').trim();
    if (trimmed.isEmpty) return;
    final updated = await widget.tagRepo.add(trimmed);
    if (!mounted) return;
    setState(() => _favorites = updated);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        // 키보드에 가리지 않도록 입력 영역 아래에 여백을 둔다.
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 8,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('태그 추가', style: TextStyle(fontSize: 16)),
                ),
                IconButton(
                  onPressed: () => setState(() => _editing = !_editing),
                  icon: Icon(_editing ? Icons.check : Icons.edit_outlined),
                  tooltip: _editing ? '편집 완료' : '즐겨찾기 편집',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    decoration: const InputDecoration(
                      hintText: '태그 직접 입력',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _addTyped(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _addTyped, child: const Text('추가')),
              ],
            ),
            const SizedBox(height: 16),
            const Text('자주 쓰는 태그'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in _favorites)
                  _editing
                      ? Chip(
                          label: Text(tag),
                          onDeleted: () => _removeFavorite(tag),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        )
                      : FilterChip(
                          label: Text(tag),
                          selected: _selected.contains(tag),
                          onSelected: (_) => _toggle(tag),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                if (_editing)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('즐겨찾기 추가'),
                    onPressed: _addFavorite,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, _selected),
                child: const Text('완료'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
