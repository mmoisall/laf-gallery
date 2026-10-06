import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/widgets/tab_stack.dart';

/// initState에서 한 번만 값을 정하는 화면(상태 재사용 여부를 본다).
class _Counter extends StatefulWidget {
  final int value;

  const _Counter(this.value);

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  late int shown;

  @override
  void initState() {
    super.initState();
    shown = widget.value;
  }

  @override
  Widget build(BuildContext context) => Text('$shown');
}

void main() {
  testWidgets('되돌아갔다 다시 밀어 넣은 화면은 이전 상태를 재사용하지 않는다',
      (WidgetTester tester) async {
    final TabStack stack = TabStack(const _Counter(0));
    await tester.pumpWidget(
      MaterialApp(
        home: TabStackScope(
          stack: stack,
          child: ListenableBuilder(
            listenable: stack,
            builder: (BuildContext context, Widget? _) =>
                IndexedStack(index: stack.index, children: stack.entries),
          ),
        ),
      ),
    );
    expect(find.text('0'), findsOneWidget);

    // 첫 번째 화면(값 1)을 연다.
    stack.push(const _Counter(1));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);

    // 뒤로 가면 사라진다.
    expect(stack.pop(), isTrue);
    await tester.pump();
    expect(find.text('1'), findsNothing);

    // 같은 자리에 다시 밀어 넣으면 새 상태(값 2)여야 한다.
    stack.push(const _Counter(2));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('앞으로가기로 되돌아온 화면은 그대로 살아 있다',
      (WidgetTester tester) async {
    final TabStack stack = TabStack(const _Counter(0));
    await tester.pumpWidget(
      MaterialApp(
        home: TabStackScope(
          stack: stack,
          child: ListenableBuilder(
            listenable: stack,
            builder: (BuildContext context, Widget? _) =>
                IndexedStack(index: stack.index, children: stack.entries),
          ),
        ),
      ),
    );
    stack.push(const _Counter(7));
    await tester.pump();
    stack.pop();
    await tester.pump();
    expect(stack.forward(), isTrue);
    await tester.pump();
    // 같은 인스턴스를 다시 보여주므로 상태가 유지된다.
    expect(find.text('7'), findsOneWidget);
  });
}
