import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/transaction.dart';

/// 거래 추가/수정 화면.
///
/// 날짜 / 구분(수입·지출) / 금액 / 카테고리 / 메모를 입력받아 저장한다.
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
  });

  /// 전체 카테고리(대분류·소분류 모두). 구분/대분류에 따라 화면에서 필터링한다.
  final List<Category> categories;
  final TransactionRepository transactions;

  /// 수정할 거래. null이면 추가 모드.
  final Transaction? existing;

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _memoController = TextEditingController();

  DateTime _date = DateTime.now();
  String _type = 'expense';
  Category? _parent; // 선택한 대분류
  Category? _child; // 선택한 소분류(대분류가 leaf면 null)
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _date = existing.date;
      _type = existing.type;
      _amountController.text = formatThousands(existing.amount);
      _memoController.text = existing.memo;
      _applyCategoryId(existing.categoryId);
    }
    _ensureSelection();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  /// 현재 구분(type)의 대분류 목록. (이미 정렬된 목록이라고 가정)
  List<Category> get _parents =>
      widget.categories.where((c) => c.type == _type && c.isTopLevel).toList();

  /// 특정 대분류의 소분류 목록.
  List<Category> _childrenOf(Category parent) =>
      widget.categories.where((c) => c.parentId == parent.id).toList();

  /// 저장에 쓸 카테고리 id. 소분류가 있으면 소분류, 없으면 대분류 자체.
  String? get _selectedCategoryId {
    final parent = _parent;
    if (parent == null) return null;
    return _childrenOf(parent).isEmpty ? parent.id : _child?.id;
  }

  /// 기존 거래의 categoryId로부터 대분류/소분류 선택을 복원한다.
  void _applyCategoryId(String categoryId) {
    for (final c in widget.categories) {
      if (c.id != categoryId) continue;
      if (c.isTopLevel) {
        _parent = c;
      } else {
        _child = c;
        for (final p in widget.categories) {
          if (p.id == c.parentId) {
            _parent = p;
            break;
          }
        }
      }
      return;
    }
  }

  /// 현재 type에 맞게 대분류/소분류 선택을 유효한 값으로 맞춘다.
  void _ensureSelection() {
    final parents = _parents;
    final parent = _parent;
    if (parent == null || !parents.any((p) => p.id == parent.id)) {
      _parent = parents.isEmpty ? null : parents.first;
      _child = null;
    }
    _ensureChild();
  }

  /// 현재 대분류에 맞게 소분류 선택을 맞춘다. (소분류 없으면 null)
  void _ensureChild() {
    final parent = _parent;
    if (parent == null) {
      _child = null;
      return;
    }
    final children = _childrenOf(parent);
    if (children.isEmpty) {
      _child = null;
      return;
    }
    final child = _child;
    if (child == null || !children.any((c) => c.id == child.id)) {
      _child = children.first;
    }
  }

  void _changeType(String type) {
    if (type == _type) return;
    setState(() {
      _type = type;
      _parent = null;
      _child = null;
      _ensureSelection();
    });
  }

  void _changeParent(Category? parent) {
    setState(() {
      _parent = parent;
      _child = null;
      _ensureChild();
    });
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
    final categoryId = _selectedCategoryId;
    if (categoryId == null) return;

    setState(() => _saving = true);
    final amount = parseAmount(_amountController.text)!;
    final memo = _memoController.text.trim();
    final existing = widget.existing;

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
    final parents = _parents;
    final children = _parent == null ? <Category>[] : _childrenOf(_parent!);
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
                  controller: _amountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [_ThousandsInputFormatter()],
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
                // 대분류 선택. type이 바뀌면 key가 바뀌어 새 값으로 다시 그려진다.
                DropdownButtonFormField<Category>(
                  key: ValueKey('parent-$_type'),
                  initialValue: _parent,
                  decoration: const InputDecoration(
                    labelText: '대분류',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final c in parents)
                      DropdownMenuItem(value: c, child: Text(c.name)),
                  ],
                  onChanged: _changeParent,
                  validator: (value) => value == null ? '대분류를 선택하세요.' : null,
                ),
                if (children.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  // 소분류 선택. 대분류가 바뀌면 key가 바뀌어 다시 그려진다.
                  DropdownButtonFormField<Category>(
                    key: ValueKey('child-${_parent?.id}'),
                    initialValue: _child,
                    decoration: const InputDecoration(
                      labelText: '소분류',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final c in children)
                        DropdownMenuItem(value: c, child: Text(c.name)),
                    ],
                    onChanged: (c) => setState(() => _child = c),
                    validator: (value) => value == null ? '소분류를 선택하세요.' : null,
                  ),
                ],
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

/// 금액 입력 중 천단위 콤마를 자동으로 넣는 포맷터.
/// 숫자가 아닌 문자는 버리고, 커서는 항상 끝으로 둔다.
class _ThousandsInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final formatted = formatThousands(int.parse(digits));
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
