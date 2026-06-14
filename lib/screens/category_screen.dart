import 'package:flutter/material.dart';

import '../data/category_repository.dart';
import '../data/default_categories.dart';
import '../data/transaction_repository.dart';
import '../models/category.dart';

/// 카테고리 관리 화면.
///
/// 대분류/소분류를 추가·이름수정·삭제한다. 카테고리는 2단계 트리다.
/// 사용 중인 카테고리를 삭제하면 그 카테고리(대분류면 하위 소분류 포함)를 쓰던
/// 거래는 같은 type의 "미분류"로 일괄 변경된다.
class CategoryScreen extends StatefulWidget {
  const CategoryScreen({
    super.key,
    required this.categories,
    required this.transactions,
  });

  final CategoryRepository categories;
  final TransactionRepository transactions;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  /// 전체 카테고리(정렬된 상태). 변경할 때마다 저장 후 다시 읽어 동기화한다.
  List<Category> _all = [];
  String _type = 'expense';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await widget.categories.load();
    if (!mounted) return;
    setState(() {
      _all = all;
      _loading = false;
    });
  }

  /// 변경된 목록을 저장하고, 정렬된 상태로 다시 읽어 화면에 반영한다.
  Future<void> _persist(List<Category> next) async {
    await widget.categories.save(next);
    await _load();
  }

  List<Category> get _topLevel =>
      _all.where((c) => c.type == _type && c.isTopLevel).toList();

  List<Category> _childrenOf(String parentId) =>
      _all.where((c) => c.parentId == parentId).toList();

  /// 순서 변경 대상이 되는 형제 그룹(같은 type·parentId, 미분류 제외).
  /// _all이 정렬돼 있고 where가 순서를 보존하므로 sortOrder 오름차순이다.
  List<Category> _siblingsOf(Category c) => _all
      .where((s) =>
          s.type == c.type &&
          s.parentId == c.parentId &&
          !isUncategorizedId(s.id))
      .toList();

  /// [c]를 형제 그룹 안에서 위(-1)/아래(+1)로 한 칸 옮길 수 있는지.
  bool _canMove(Category c, int direction) {
    final siblings = _siblingsOf(c);
    final index = siblings.indexWhere((s) => s.id == c.id);
    final target = index + direction;
    return index >= 0 && target >= 0 && target < siblings.length;
  }

  /// [c]를 형제 그룹 안에서 위(-1)/아래(+1)로 한 칸 옮긴다.
  /// 인접 항목과 sortOrder를 맞바꾼 뒤 저장한다.
  Future<void> _move(Category c, int direction) async {
    final siblings = _siblingsOf(c);
    final index = siblings.indexWhere((s) => s.id == c.id);
    final target = index + direction;
    if (index < 0 || target < 0 || target >= siblings.length) return;

    final a = siblings[index];
    final b = siblings[target];
    final next = _all.map((x) {
      if (x.id == a.id) return x.copyWith(sortOrder: b.sortOrder);
      if (x.id == b.id) return x.copyWith(sortOrder: a.sortOrder);
      return x;
    }).toList();
    await _persist(next);
  }

  /// 같은 형제 그룹의 다음 sortOrder(맨 뒤 + 10). 미분류(9999)는 제외.
  int _nextSortOrder(Iterable<Category> siblings) {
    var max = 0;
    for (final c in siblings) {
      if (isUncategorizedId(c.id)) continue;
      if (c.sortOrder > max) max = c.sortOrder;
    }
    return max + 10;
  }

  String _newId() => 'c${DateTime.now().microsecondsSinceEpoch}';

  Future<void> _addTopLevel() async {
    final name = await _promptName(title: '대분류 추가');
    if (name == null) return;
    final next = [
      ..._all,
      Category(
        id: _newId(),
        name: name,
        type: _type,
        parentId: '',
        sortOrder: _nextSortOrder(_topLevel),
      ),
    ];
    await _persist(next);
  }

  Future<void> _addChild(Category parent) async {
    final name = await _promptName(title: "'${parent.name}'에 소분류 추가");
    if (name == null) return;
    final next = [
      ..._all,
      Category(
        id: _newId(),
        name: name,
        type: _type,
        parentId: parent.id,
        sortOrder: _nextSortOrder(_childrenOf(parent.id)),
      ),
    ];
    await _persist(next);
  }

  Future<void> _rename(Category category) async {
    final name = await _promptName(title: '이름 수정', initial: category.name);
    if (name == null) return;
    final next = _all
        .map((c) => c.id == category.id ? c.copyWith(name: name) : c)
        .toList();
    await _persist(next);
  }

  Future<void> _delete(Category category) async {
    // 대분류면 하위 소분류까지 함께 지운다.
    final children = category.isTopLevel ? _childrenOf(category.id) : <Category>[];
    final removedIds = {category.id, ...children.map((c) => c.id)};

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("'${category.name}' 삭제"),
        content: Text(
          children.isEmpty
              ? '이 카테고리를 사용하는 거래는 모두 "미분류"로 변경됩니다.'
              : '하위 소분류 ${children.length}개도 함께 삭제됩니다.\n'
                  '이 카테고리를 사용하는 거래는 모두 "미분류"로 변경됩니다.',
        ),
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

    // 1) 거래를 미분류로 옮긴다. 2) 미분류 카테고리가 없으면 만들어 둔다.
    final moved = await widget.transactions.replaceCategory(
      removedIds,
      uncategorizedIdFor(category.type),
    );
    var next = _all.where((c) => !removedIds.contains(c.id)).toList();
    if (!next.any((c) => c.id == uncategorizedIdFor(category.type))) {
      next = [...next, uncategorizedCategory(category.type)];
    }
    await _persist(next);

    if (!mounted) return;
    if (moved > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$moved개 거래를 "미분류"로 옮겼습니다.')),
      );
    }
  }

  /// 이름 입력 다이얼로그. 취소하거나 비어 있으면 null.
  Future<String?> _promptName({required String title, String initial = ''}) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '이름',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) =>
              Navigator.pop(context, controller.text.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('확인'),
          ),
        ],
      ),
    ).then((value) => (value == null || value.isEmpty) ? null : value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('카테고리 관리')),
      floatingActionButton: _loading
          ? null
          : FloatingActionButton.extended(
              onPressed: _addTopLevel,
              icon: const Icon(Icons.add),
              label: const Text('대분류'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'expense', label: Text('지출')),
                          ButtonSegment(value: 'income', label: Text('수입')),
                        ],
                        selected: {_type},
                        onSelectionChanged: (s) =>
                            setState(() => _type = s.first),
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(child: _buildTree()),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildTree() {
    final parents = _topLevel;
    return ListView(
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        for (final parent in parents) ..._parentSection(parent),
      ],
    );
  }

  List<Widget> _parentSection(Category parent) {
    final children = _childrenOf(parent.id);
    final protected = isUncategorizedId(parent.id);
    return [
      ListTile(
        leading: const Icon(Icons.folder_outlined),
        title: Text(
          parent.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        trailing: protected
            ? null
            : PopupMenuButton<String>(
                onSelected: (value) {
                  switch (value) {
                    case 'up':
                      _move(parent, -1);
                    case 'down':
                      _move(parent, 1);
                    case 'add':
                      _addChild(parent);
                    case 'rename':
                      _rename(parent);
                    case 'delete':
                      _delete(parent);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'up',
                    enabled: _canMove(parent, -1),
                    child: const Text('위로 이동'),
                  ),
                  PopupMenuItem(
                    value: 'down',
                    enabled: _canMove(parent, 1),
                    child: const Text('아래로 이동'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: 'add', child: Text('소분류 추가')),
                  const PopupMenuItem(value: 'rename', child: Text('이름 수정')),
                  const PopupMenuItem(value: 'delete', child: Text('삭제')),
                ],
              ),
      ),
      for (final child in children)
        ListTile(
          contentPadding: const EdgeInsets.only(left: 56, right: 8),
          dense: true,
          title: Text(child.name),
          trailing: PopupMenuButton<String>(
            onSelected: (value) {
              switch (value) {
                case 'up':
                  _move(child, -1);
                case 'down':
                  _move(child, 1);
                case 'rename':
                  _rename(child);
                case 'delete':
                  _delete(child);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'up',
                enabled: _canMove(child, -1),
                child: const Text('위로 이동'),
              ),
              PopupMenuItem(
                value: 'down',
                enabled: _canMove(child, 1),
                child: const Text('아래로 이동'),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'rename', child: Text('이름 수정')),
              const PopupMenuItem(value: 'delete', child: Text('삭제')),
            ],
          ),
        ),
      const Divider(height: 1),
    ];
  }
}
