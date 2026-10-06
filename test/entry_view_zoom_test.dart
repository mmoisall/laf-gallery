import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';

void main() {
  testWidgets('pinch keeps stepping while the fingers keep spreading',
      (WidgetTester tester) async {
    int zoomIn = 0;
    int zoomOut = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EntryView(
          mode: EntryViewMode.detail,
          columns: 4,
          items: const <EntryItem>[EntryItem(id: 'a', title: 'A')],
          onZoomIn: () => zoomIn += 1,
          onZoomOut: () => zoomOut += 1,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    // 항목이 없는 아래쪽 빈 영역에서 두 손가락을 벌린다.
    final Rect r = tester.getRect(find.byType(EntryView));
    final Offset c = Offset(r.center.dx, r.bottom - 40);
    final TestGesture g1 = await tester.startGesture(c + const Offset(-20, 0));
    final TestGesture g2 = await tester.startGesture(c + const Offset(20, 0));
    for (int i = 1; i <= 10; i++) {
      await g1.moveTo(c + Offset(-20.0 - i * 12, 0));
      await g2.moveTo(c + Offset(20.0 + i * 12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g1.up();
    await g2.up();
    await tester.pump(const Duration(milliseconds: 100));

    expect(zoomIn, greaterThan(1),
        reason: '빈 영역에서도 연속으로 단계가 올라가야 한다');

    // 이번엔 오므린다.
    final TestGesture h1 = await tester.startGesture(c + const Offset(-80, 0));
    final TestGesture h2 = await tester.startGesture(c + const Offset(80, 0));
    for (int i = 1; i <= 10; i++) {
      await h1.moveTo(c + Offset(-80.0 + i * 10, 0));
      await h2.moveTo(c + Offset(80.0 - i * 10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await h1.up();
    await h2.up();
    await tester.pump(const Duration(milliseconds: 100));

    expect(zoomOut, greaterThan(1));
  });
}
