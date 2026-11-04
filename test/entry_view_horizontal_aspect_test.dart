import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';

/// 세로/가로가 섞인 비율. 값은 높이/너비.
const List<double> _aspects = <double>[2.0, 0.5, 1.0, 1.5, 0.75, 1.0];

List<EntryItem> get _items => <EntryItem>[
      for (int i = 0; i < _aspects.length; i++)
        EntryItem(id: 'i$i', title: 'i$i', aspect: _aspects[i], onTap: () {}),
    ];

Future<void> _pump(
  WidgetTester tester, {
  required Axis axis,
  required StaggerKind kind,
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
          mode: EntryViewMode.staggered,
          columns: columns,
          axis: axis,
          staggerKind: kind,
          tileKey: (EntryItem item) => ValueKey<String>('tk-${item.id}'),
          thumbBuilder: (EntryItem item, double extent) =>
              SizedBox(width: extent, height: extent),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// 화면에 만들어진 타일들의 사각형(전역 좌표).
Map<String, Rect> _rects(WidgetTester tester) {
  final Map<String, Rect> out = <String, Rect>{};
  for (int i = 0; i < _aspects.length; i++) {
    final Finder f = find.byKey(ValueKey<String>('tk-i$i'));
    if (f.evaluate().isEmpty) continue;
    out['i$i'] = tester.getRect(f);
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('가로 스크롤 엇갈림: 타일 프레임이 사진 비율(너비/높이)을 유지한다',
      (WidgetTester tester) async {
    for (final StaggerKind kind in StaggerKind.values) {
      await _pump(tester, axis: Axis.horizontal, kind: kind);
      final Map<String, Rect> rects = _rects(tester);
      expect(rects.length >= 2, isTrue,
          reason: '$kind: 확인할 타일이 너무 적다(${rects.length})');
      for (final MapEntry<String, Rect> e in rects.entries) {
        final int index = int.parse(e.key.substring(1));
        final double expected = 1 / _aspects[index];
        expect(
          e.value.width / e.value.height,
          closeTo(expected, 0.02),
          reason: '$kind / ${e.key}: 프레임이 사진 비율과 다르다',
        );
      }
    }
  });

  testWidgets('가로 스크롤 엇갈림 세로: 첫 열이 화면 높이를 채우고 겹치지 않는다',
      (WidgetTester tester) async {
    await _pump(tester, axis: Axis.horizontal, kind: StaggerKind.horizontal);
    final Map<String, Rect> rects = _rects(tester);
    expect(rects.isNotEmpty, isTrue);

    // 같은 열(왼쪽 좌표가 같은 타일)끼리 세로로 쌓인다.
    final double left =
        rects.values.map((Rect r) => r.left).reduce((double a, double b) => a < b ? a : b);
    final List<Rect> column = rects.values
        .where((Rect r) => (r.left - left).abs() < 0.5)
        .toList()
      ..sort((Rect a, Rect b) => a.top.compareTo(b.top));
    expect(column.length >= 2, isTrue);

    for (int i = 1; i < column.length; i++) {
      expect(
        column[i].top >= column[i - 1].bottom,
        isTrue,
        reason: '같은 열의 타일이 겹친다',
      );
    }

    const double viewportHeight = 1200;
    final double columnExtent = column.last.bottom - column.first.top;
    expect(
      columnExtent,
      closeTo(viewportHeight - 6, 1.0),
      reason: '가로 스크롤 정렬 열이 화면 높이를 채우지 않는다',
    );
  });

  testWidgets('세로 스크롤에서도 같은 비율 규칙이 유지된다', (WidgetTester tester) async {
    for (final StaggerKind kind in StaggerKind.values) {
      await _pump(tester, axis: Axis.vertical, kind: kind);
      final Map<String, Rect> rects = _rects(tester);
      for (final MapEntry<String, Rect> e in rects.entries) {
        final int index = int.parse(e.key.substring(1));
        expect(
          e.value.width / e.value.height,
          closeTo(1 / _aspects[index], 0.02),
          reason: '$kind / ${e.key}',
        );
      }
    }
  });
}
