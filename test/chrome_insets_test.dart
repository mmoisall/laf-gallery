import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/widgets/chrome_insets.dart';

class _Host extends StatefulWidget {
  final bool extend;
  const _Host({required this.extend});

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with ChromeInsetHost<_Host> {
  @override
  Widget build(BuildContext context) {
    scheduleChromeMeasure();
    return Scaffold(
      extendBody: widget.extend,
      extendBodyBehindAppBar: widget.extend,
      appBar: PreferredSize(
        key: chromeMetrics.barKey,
        preferredSize: const Size.fromHeight(96),
        child: const SizedBox(height: 96),
      ),
      bottomNavigationBar: SizedBox(
        key: chromeMetrics.bottomKey,
        height: 56,
        child: const SizedBox.expand(),
      ),
      body: KeyedSubtree(
        key: chromeMetrics.bodyKey,
        child: Center(
          child: Text(
            '${chromeInsets.top.toStringAsFixed(0)}/'
            '${chromeInsets.bottom.toStringAsFixed(0)}',
          ),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('바를 겹치지 않으면 본문이 이미 바 아래라 여백이 0이다', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: _Host(extend: false)),
    );
    await tester.pump();
    expect(find.text('0/0'), findsOneWidget);
  });

  testWidgets('바를 겹치면 실제 바 높이만큼 여백을 잡는다', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: _Host(extend: true)),
    );
    await tester.pump();
    expect(find.text('96/56'), findsOneWidget);
  });

  testWidgets('상태 표시줄이 있어도 앱바 실제 높이만 잰다', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: _Host(extend: false)),
    );
    await tester.pump();
    // 본문은 앱바(96+24) 아래에서 시작하므로 추가 여백은 없다.
    expect(find.text('0/0'), findsOneWidget);
  });
}
