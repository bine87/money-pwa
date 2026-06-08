import 'package:flutter/material.dart';

import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/transaction.dart';

/// 거래 추가/수정 화면.
///
/// 날짜 / 구분(수입·지출) / 금액 / 카테고리 / 메모를 입력받아 저장한다.
/// 구분을 바꾸면 카테고리 목록이 해당 구분으로 필터링된다.
/// [existing]이 주어지면 수정 모드로 동작한다(필드 미리 채움 + 삭제 버튼).
/// 변경(추가/수정/삭제)이 일어나면 `Navigator.pop(context, true)`로 알린다.
class TransactionFormScreen extends StatefulWidget {
  const TransactionFormScreen({
    super.key,
    required this.categories,
    required this.transactions,
    this.existing,
  });

  /// 전체 카테고리. 구분에 따라 화면에서 필터링한다.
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
  Category? _category;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _date = existing.date;
      _type = existing.type;
      _amountController.text = existing.amount.toString();
      _memoController.text = existing.memo;
      for (final c in _categoriesForType) {
        if (c.id == existing.categoryId) {
          _category = c;
          break;
        }
      }
    }
    // 추가 모드이거나, 수정 대상 카테고리를 못 찾은 경우 첫 항목으로 대체.
    _category ??= _categoriesForType.isNotEmpty
        ? _categoriesForType.first
        : null;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  /// 현재 구분에 해당하는 카테고리만 추린다. (이미 정렬된 목록이라고 가정)
  List<Category> get _categoriesForType =>
      widget.categories.where((c) => c.type == _type).toList();

  void _changeType(String type) {
    if (type == _type) return;
    setState(() {
      _type = type;
      final list = _categoriesForType;
      _category = list.isNotEmpty ? list.first : null;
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
    final category = _category;
    if (category == null) return;

    setState(() => _saving = true);
    final amount = int.parse(_amountController.text.trim());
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
          categoryId: category.id,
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
          categoryId: category.id,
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
          categoryId: category.id,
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
    final categories = _categoriesForType;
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
                  decoration: const InputDecoration(
                    labelText: '금액',
                    suffixText: '원',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final text = (value ?? '').trim();
                    final amount = int.tryParse(text);
                    if (amount == null) return '금액을 숫자로 입력하세요.';
                    if (amount <= 0) return '금액은 0보다 커야 합니다.';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<Category>(
                  initialValue: _category,
                  decoration: const InputDecoration(
                    labelText: '카테고리',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final c in categories)
                      DropdownMenuItem(value: c, child: Text(c.name)),
                  ],
                  onChanged: (c) => setState(() => _category = c),
                  validator: (value) => value == null ? '카테고리를 선택하세요.' : null,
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
