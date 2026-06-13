import 'package:flutter/material.dart';

/// 공용 입력 다이얼로그 모음.
///
/// 모든 다이얼로그는 **StatefulWidget**으로 만들어 `TextEditingController`를
/// 자기 [State]가 소유하고 `dispose()`에서 해제한다.
///
/// 이렇게 하지 않고 `showDialog(...).whenComplete(controller.dispose)`로
/// 컨트롤러를 닫는 패턴은, 다이얼로그가 **닫히는 애니메이션이 끝나기 전에**
/// 컨트롤러를 dispose해 버린다. 그 사이 전환 애니메이션이 TextField를 다시
/// 빌드하면서 폐기된 컨트롤러를 사용해 "A TextEditingController was used after
/// being disposed" → 연쇄적으로 프레임워크 어서션이 터진다. State.dispose는
/// 라우트가 완전히 사라진 뒤 호출되므로 이 문제가 없다.

/// 텍스트 한 줄 입력 다이얼로그. `null`=취소.
Future<String?> showTextPrompt(
  BuildContext context, {
  required String title,
  String label = '',
  String initial = '',
  String hint = '',
  String confirmLabel = '저장',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextPromptDialog(
      title: title,
      label: label,
      initial: initial,
      hint: hint,
      confirmLabel: confirmLabel,
    ),
  );
}

/// 비밀번호 입력 다이얼로그(가림/표시 토글). `null`=취소, `''`=빈 비밀번호.
Future<String?> showPasswordPrompt(
  BuildContext context, {
  required String title,
  String? message,
  String label = '비밀번호',
  String? helperText,
  String confirmLabel = '확인',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PasswordPromptDialog(
      title: title,
      message: message,
      label: label,
      helperText: helperText,
      confirmLabel: confirmLabel,
    ),
  );
}

/// 정해진 단어([confirmWord], 기본 "삭제")를 그대로 입력해야만 확정되는
/// 위험 작업 확인 다이얼로그. 입력이 정확히 일치할 때만 확정 버튼이 활성화된다.
/// 확정=`true`, 취소/닫기=`null`.
Future<bool?> showTypeToConfirmPrompt(
  BuildContext context, {
  required String title,
  required String message,
  String confirmWord = '삭제',
  String confirmLabel = '삭제',
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _TypeToConfirmDialog(
      title: title,
      message: message,
      confirmWord: confirmWord,
      confirmLabel: confirmLabel,
    ),
  );
}

/// 새 장부(이름 + 선택적 비밀번호) 입력 다이얼로그. `null`=취소.
Future<({String name, String password})?> showNewLedgerPrompt(
  BuildContext context,
) {
  return showDialog<({String name, String password})>(
    context: context,
    builder: (_) => const _NewLedgerDialog(),
  );
}

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.hint,
    required this.confirmLabel,
  });

  final String title;
  final String label;
  final String initial;
  final String hint;
  final String confirmLabel;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label.isEmpty ? null : widget.label,
          hintText: widget.hint.isEmpty ? null : widget.hint,
        ),
        onSubmitted: (_) => Navigator.pop(context, _controller.text),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _PasswordPromptDialog extends StatefulWidget {
  const _PasswordPromptDialog({
    required this.title,
    required this.message,
    required this.label,
    required this.helperText,
    required this.confirmLabel,
  });

  final String title;
  final String? message;
  final String label;
  final String? helperText;
  final String confirmLabel;

  @override
  State<_PasswordPromptDialog> createState() => _PasswordPromptDialogState();
}

class _PasswordPromptDialogState extends State<_PasswordPromptDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.message != null) ...[
            Text(widget.message!),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _controller,
            obscureText: _obscure,
            autofocus: true,
            onSubmitted: (_) => Navigator.pop(context, _controller.text),
            decoration: InputDecoration(
              labelText: widget.label,
              helperText: widget.helperText,
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _TypeToConfirmDialog extends StatefulWidget {
  const _TypeToConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmWord,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmWord;
  final String confirmLabel;

  @override
  State<_TypeToConfirmDialog> createState() => _TypeToConfirmDialogState();
}

class _TypeToConfirmDialogState extends State<_TypeToConfirmDialog> {
  final TextEditingController _controller = TextEditingController();

  /// 입력이 확인 단어와 정확히 일치하면 true(앞뒤 공백은 무시).
  bool get _matches => _controller.text.trim() == widget.confirmWord;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (_matches) Navigator.pop(context, true);
            },
            decoration: InputDecoration(
              labelText: '"${widget.confirmWord}"를 입력하세요',
              hintText: widget.confirmWord,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _NewLedgerDialog extends StatefulWidget {
  const _NewLedgerDialog();

  @override
  State<_NewLedgerDialog> createState() => _NewLedgerDialogState();
}

class _NewLedgerDialogState extends State<_NewLedgerDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _pwController = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _nameController.dispose();
    _pwController.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(
      context,
      (name: _nameController.text, password: _pwController.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('새 장부'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '장부 이름',
              hintText: '예: 생활비 가계부',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pwController,
            obscureText: _obscure,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '비밀번호 (선택)',
              helperText: '비워 두면 잠그지 않습니다.',
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(onPressed: _submit, child: const Text('추가')),
      ],
    );
  }
}
