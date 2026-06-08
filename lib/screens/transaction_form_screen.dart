import 'package:flutter/material.dart';

import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/transaction.dart';

/// 거래 추가 화면.
///
/// 날짜 / 구분(수입·지출) / 금액 / 카테고리 / 메모를 입력받아 저장한다.
/// 구분을 바꾸면 카테고리 목록이 해당 구분으로 필터링된다.
/// 저장에 성공하면 `Navigator.pop(context, true)`로 목록 화면에 갱신을 알린다.
class TransactionFormScreen extends StatefulWidget {
  const TransactionFormScreen({
    super.key,
    required this.categories,
    required this.transactions,
  });

  /// 전체 카테고리. 구분에 따라 화면에서 필터링한다.
  final List<Category> categories;
  final TransactionRepository transactions;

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

  @override
  void initState() {
    super.initState();
    _category = _categoriesForType.isNotEmpty ? _categoriesForType.first : null;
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
    final draft = Transaction(
      id: '',
      date: _date,
      type: _type,
      amount: int.parse(_amountController.text.trim()),
      categoryId: category.id,
      memo: _memoController.text.trim(),
    );
    await widget.transactions.add(draft);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final categories = _categoriesForType;
    return Scaffold(
      appBar: AppBar(title: const Text('거래 추가')),
      body: Form(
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
              child: const Text('저장'),
            ),
          ],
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
