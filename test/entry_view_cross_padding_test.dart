import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';

const List<double> _aspects = <double>[2.0, 0.5, 1.0, 1.5, 0.75, 1.0];

List<EntryItem> get _items => <EntryItem>[
  for (int i = 0; i < _aspects.length; i++)
    EntryItem(id: 'i$i', title: 'i$i', aspect: _aspects[i], onTap: () {}),
];

Future<void> _pump(
  WidgetTester tester, {
  required EntryViewMode mode,
  required EdgeInsets scrollPadding,
  int columns = 2,
}) async {
  tester.view.physicalSize = const Size(900, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EntryView(
          items: _items,
          mode: mode,
          columns: columns,
          axis: Axis.horizontal,
          staggerKind: StaggerKind.vertical,
          scrollPadding: scrollPadding,
          tileKey: (EntryItem item) => ValueKey<String>('tk-${item.id}'),
          thumbBuilder: (EntryItem item, double extent) =>
              SizedBox(width: extent, height: extent),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('가로 스크롤: 위/아래 바 여백을 뺀 높이 안에 타일이 들어간다', (
    WidgetTester tester,
  ) async {
    const EdgeInsets bars = EdgeInsets.only(top: 180, bottom: 96);
    for (final EntryViewMode mode in <EntryViewMode>[
      EntryViewMode.grid,
      EntryViewMode.staggered,
    ]) {
      await _pump(tester, mode: mode, scrollPadding: bars);
      for (int i = 0; i < _aspects.length; i++) {
        final Finder f = find.byKey(ValueKey<String>('tk-i$i'));
        if (f.evaluate().isEmpty) continue;
        final Rect rect = tester.getRect(f);
        expect(
          rect.top,
          greaterThanOrEqualTo(bars.top - 0.5),
          reason: '$mode / i$i가 앱바 여백 위로 넘친다',
        );
        expect(
          rect.bottom,
          lessThanOrEqualTo(1200 - bars.bottom + 0.5),
          reason: '$mode / i$i가 하단 바 여백을 넘는다',
        );
      }
    }
  });

  testWidgets('가로 스크롤: 세로 여백이 0이면 기존처럼 화면 높이를 쓴다', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      mode: EntryViewMode.staggered,
      scrollPadding: EdgeInsets.zero,
    );
    final Rect first = tester.getRect(find.byKey(const ValueKey<String>('tk-i0')));
    expect(first.top, lessThan(20));
  });
}
