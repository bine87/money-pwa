import 'package:flutter/material.dart';

import '../format.dart';
import '../data/transaction_repository.dart';
import '../models/category.dart';
import '../models/search_query.dart';
import '../models/transaction.dart';
import 'transaction_form_screen.dart';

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
  });

  /// 거래 추가/수정 화면에 넘길 전체 카테고리.
  final List<Category> categories;
  final TransactionRepository transactions;

  /// categoryId → 표시용 한글 라벨(소분류면 "대분류 · 소분류").
  final String Function(String categoryId) categoryLabel;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _itemController = TextEditingController();
  final _minController = TextEditingController();
  final _maxController = TextEditingController();
  final _memoController = TextEditingController();

  SearchCombine _combine = SearchCombine.and;
  SearchPeriod _period = SearchPeriod.lastYear;

  bool _searching = false;

  /// 검색을 한 번이라도 실행했는지(첫 진입 안내와 "결과 없음"을 구분).
  bool _searched = false;
  List<Transaction> _results = [];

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
        combine: _combine,
        period: _period,
      );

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
              _buildForm(),
              const Divider(height: 1),
              Expanded(child: _buildResults()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildForm() {
    return Padding(
      padding: const EdgeInsets.all(16),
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
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _amountField(_minController, '최소 금액')),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('~'),
              ),
              Expanded(child: _amountField(_maxController, '최대 금액')),
            ],
          ),
          const SizedBox(height: 12),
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
          const SizedBox(height: 12),
          Row(
            children: [
              SegmentedButton<SearchCombine>(
                segments: const [
                  ButtonSegment(value: SearchCombine.and, label: Text('모두(AND)')),
                  ButtonSegment(value: SearchCombine.or, label: Text('하나라도(OR)')),
                ],
                selected: {_combine},
                onSelectionChanged: (s) => setState(() => _combine = s.first),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<SearchPeriod>(
            segments: const [
              ButtonSegment(value: SearchPeriod.thisMonth, label: Text('이번달')),
              ButtonSegment(value: SearchPeriod.lastYear, label: Text('최근 1년')),
              ButtonSegment(value: SearchPeriod.all, label: Text('전체')),
            ],
            selected: {_period},
            onSelectionChanged: (s) => setState(() => _period = s.first),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _searching ? null : _runSearch,
            icon: const Icon(Icons.search),
            label: const Text('검색'),
          ),
        ],
      ),
    );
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            '${_results.length}건',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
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
                onTap: () => _openEdit(t),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 검색 결과 한 줄: 날짜 + 항목/카테고리 + 금액. (목록은 여러 달에 걸칠 수 있어
/// 거래 화면과 달리 날짜를 함께 보여준다.)
class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.transaction,
    required this.categoryName,
    required this.onTap,
  });

  final Transaction transaction;
  final String categoryName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = transaction.isIncome ? Colors.teal : Colors.red;
    final sign = transaction.isIncome ? '+' : '-';
    final item = transaction.item.trim();
    final title = item.isEmpty ? categoryName : item;
    return ListTile(
      onTap: onTap,
      title: Text(title),
      subtitle: Text(
        item.isEmpty
            ? Transaction.formatDate(transaction.date)
            : '${Transaction.formatDate(transaction.date)} · $categoryName',
      ),
      trailing: Text(
        formatAmount(transaction.amount, sign: sign),
        style: TextStyle(color: color, fontWeight: FontWeight.bold),
      ),
    );
  }
}
