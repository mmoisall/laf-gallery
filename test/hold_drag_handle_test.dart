import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/widgets/hold_drag_handle.dart';

void main() {
  testWidgets('핸들 위에서 시작한 드래그는 스크롤로 흘러간다', (WidgetTester tester) async {
    int starts = 0;
    int updates = 0;
    int ends = 0;
    final ScrollController scroll = ScrollController();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: <Widget>[
              ListView.builder(
                controller: scroll,
                itemCount: 60,
                itemBuilder: (BuildContext context, int i) =>
                    SizedBox(height: 60, child: Text('item $i')),
              ),
              Positioned(
                right: 0,
                top: 100,
                width: 60,
                height: 200,
                child: HoldDragHandle(
                  holdDelay: const Duration(milliseconds: 300),
                  onStart: (Offset _) => starts++,
                  onUpdate: (Offset _) => updates++,
                  onEnd: () => ends++,
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // 핸들 위에서 시작해도 스크롤이 된다(터치 차단 없음).
    await tester.drag(
      find.byType(HoldDragHandle),
      const Offset(0, -300),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    // 스치듯 지나간 드래그로는 점프하지 않는다.
    expect(starts, 0);
    expect(updates, 0);
    expect(ends, 0);
  });

  testWidgets('핸들은 길게 눌러 잡은 뒤에만 움직인다', (WidgetTester tester) async {
    int starts = 0;
    int updates = 0;
    int ends = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 60,
              height: 200,
              child: HoldDragHandle(
                holdDelay: const Duration(milliseconds: 300),
                onStart: (Offset _) => starts++,
                onUpdate: (Offset _) => updates++,
                onEnd: () => ends++,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );

    final TestGesture gesture =
        await tester.startGesture(tester.getCenter(find.byType(HoldDragHandle)));
    await tester.pump(const Duration(milliseconds: 100));
    // 아직 잡히지 않았다.
    expect(starts, 0);
    await tester.pump(const Duration(milliseconds: 250));
    expect(starts, 1);

    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(updates, greaterThan(0));

    await gesture.up();
    await tester.pump();
    expect(ends, 1);
  });
}
