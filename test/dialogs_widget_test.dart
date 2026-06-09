import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money/screens/dialogs.dart';

/// 다이얼로그를 열고 → 입력하고 → 닫은 뒤, **닫히는 전환 애니메이션이 끝날
/// 때까지** 펌프해도 예외가 없어야 한다. 컨트롤러를 whenComplete에서 일찍
/// dispose하던 옛 코드는 이 시점에 "TextEditingController used after disposed"
/// → 프레임워크 어서션으로 깨졌다. (회귀 방지)
void main() {
  testWidgets('showPasswordPrompt: 입력 후 확인으로 닫아도 전환 중 예외 없음',
      (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showPasswordPrompt(
                    context,
                    title: '잠금 해제',
                    message: '비밀번호를 입력하세요.',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('잠금 해제'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'secret');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle(); // 닫히는 전환 애니메이션까지 모두 진행

    expect(result, 'secret');
    expect(find.text('잠금 해제'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showPasswordPrompt: 취소로 닫아도 예외 없음', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showPasswordPrompt(context, title: '잠금');
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();

    expect(result, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showNewLedgerPrompt: 이름+비번 입력 후 추가로 닫아도 예외 없음',
      (tester) async {
    ({String name, String password})? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showNewLedgerPrompt(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), '용돈');
    await tester.enterText(find.byType(TextField).at(1), 'pw');
    await tester.tap(find.text('추가'));
    await tester.pumpAndSettle();

    expect(result?.name, '용돈');
    expect(result?.password, 'pw');
    expect(tester.takeException(), isNull);
  });

  testWidgets('showTextPrompt: 초기값 수정 후 저장해도 예외 없음', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showTextPrompt(
                    context,
                    title: '이름 수정',
                    initial: '기존',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('기존'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '바뀐 이름');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(result, '바뀐 이름');
    expect(tester.takeException(), isNull);
  });
}
