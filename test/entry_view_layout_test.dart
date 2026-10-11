import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';

List<EntryItem> _items(int n, {double Function(int index)? aspect}) {
  return <EntryItem>[
    for (int i = 0; i < n; i++)
      EntryItem(
        id: 'item-$i',
        title: '이름 $i',
        aspect: aspect == null ? 1 : aspect(i),
        onTap: () {},
      ),
  ];
}

/// 좌표가 유한하고 음수가 아니며 크기가 양수인지 확인한다.
bool _ok(List<PlacedTile> placed) {
  for (final PlacedTile p in placed) {
    if (!p.left.isFinite || !p.top.isFinite) return false;
    if (!p.width.isFinite || !p.height.isFinite) return false;
    if (p.left < 0 || p.top < 0 || p.width <= 0 || p.height <= 0) return false;
  }
  return true;
}

Map<double, List<PlacedTile>> _byLeft(List<PlacedTile> placed) {
  final Map<double, List<PlacedTile>> m = <double, List<PlacedTile>>{};
  for (final PlacedTile p in placed) {
    m.putIfAbsent(p.left, () => <PlacedTile>[]).add(p);
  }
  return m;
}

class _Counter {
  int built = 0;
}

Future<int> _pumpStagger(
  WidgetTester tester, {
  required StaggerKind kind,
  Axis axis = Axis.vertical,
  int count = 3000,
  int columns = 4,
}) async {
  final _Counter counter = _Counter();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EntryView(
          items: _items(count),
          mode: EntryViewMode.staggered,
          columns: columns,
          axis: axis,
          staggerKind: kind,
          thumbBuilder: (EntryItem item, double extent) {
            counter.built += 1;
            return SizedBox(width: extent, height: extent);
          },
        ),
      ),
    ),
  );
  return counter.built;
}

void main() {
  group('순수 배치 함수', () {
    test('packVertical: 같은 열은 같은 left, 좌표는 유한·비음수', () {
      final List<EntryItem> items =
          _items(40, aspect: (int i) => i % 3 == 0 ? 1.5 : 1.0);
      final List<PlacedTile> placed =
          packVertical(items, columns: 4, width: 400);
      expect(_ok(placed), isTrue);

      final Map<double, List<PlacedTile>> byLeft = _byLeft(placed);
      expect(byLeft.length, 4);
      for (final MapEntry<double, List<PlacedTile>> e in byLeft.entries) {
        expect(e.value.every((PlacedTile p) => p.left == e.key), isTrue);
        expect(e.value.map((PlacedTile p) => p.width).toSet().length, 1);
        final List<double> tops = e.value.map((PlacedTile p) => p.top).toList();
        for (int i = 1; i < tops.length; i++) {
          expect(tops[i] >= tops[i - 1], isTrue);
        }
      }
    });

    test('비정상 비율(0·NaN·음수·무한)과 빈 목록에도 좌표가 깨지지 않는다', () {
      final List<EntryItem> items = <EntryItem>[
        EntryItem(id: 'a', title: 'a', aspect: 0, onTap: () {}),
        EntryItem(id: 'b', title: 'b', aspect: double.nan, onTap: () {}),
        EntryItem(id: 'c', title: 'c', aspect: -3, onTap: () {}),
        EntryItem(id: 'd', title: 'd', aspect: double.infinity, onTap: () {}),
      ];
      expect(_ok(packVertical(items, columns: 3, width: 300)), isTrue);
      expect(_ok(packMosaic(items, columns: 3, width: 300)), isTrue);
      expect(_ok(packJustifiedRows(items, width: 300, columns: 2)), isTrue);
      expect(
        _ok(packVertical(const <EntryItem>[], columns: 4, width: 300)),
        isTrue,
      );
      expect(
        _ok(packMosaic(const <EntryItem>[], columns: 4, width: 300)),
        isTrue,
      );
      expect(
        _ok(packJustifiedRows(const <EntryItem>[], width: 300, columns: 4)),
        isTrue,
      );
      expect(_ok(packVertical(items, columns: 3, width: 0)), isTrue);
    });

    test('packJustifiedRows: 첫 행은 같은 top, 비율에 따라 높이가 달라진다', () {
      final List<EntryItem> items =
          _items(20, aspect: (int i) => i.isEven ? 1.0 : 1.5);
      final List<PlacedTile> placed =
          packJustifiedRows(items, width: 400, columns: 2);
      expect(_ok(placed), isTrue);

      double firstTop = placed.first.top;
      for (final PlacedTile p in placed) {
        if (p.top < firstTop) firstTop = p.top;
      }
      final List<PlacedTile> firstRow =
          placed.where((PlacedTile p) => p.top == firstTop).toList();
      expect(firstRow.length >= 2, isTrue);
      expect(firstRow.map((PlacedTile p) => p.top).toSet().length, 1);

      // 비율이 섞이면 행 높이가 달라지고, 따라서 항목 height도 달라진다.
      expect(placed.map((PlacedTile p) => p.height).toSet().length > 1, isTrue);

      // 첫 행은 간격을 뺀 폭을 꽉 채운다.
      final double rowWidth =
          firstRow.fold<double>(0, (double a, PlacedTile p) => a + p.width) +
              3 * (firstRow.length - 1);
      expect((rowWidth - 400).abs() < 0.5, isTrue);
    });

    test('packMosaic: 2칸 폭 항목이 있어 한 띠 안에서 폭이 다르다', () {
      final List<EntryItem> items = _items(30);
      final List<PlacedTile> placed =
          packMosaic(items, columns: 4, width: 400);
      expect(_ok(placed), isTrue);

      final List<TileBand> bands = bandTiles(placed);
      final TileBand band = bands.firstWhere(
        (TileBand b) =>
            b.tiles.map((PlacedTile t) => t.width).toSet().length > 1,
      );
      final Set<double> widths =
          band.tiles.map((PlacedTile t) => t.width).toSet();
      expect(widths.length > 1, isTrue);

      final double tileW = (400 - 3 * 3) / 4;
      final double spanning = tileW * 2 + 3;
      expect(widths.any((double w) => (w - spanning).abs() < 1e-6), isTrue);
      expect(widths.any((double w) => (w - tileW).abs() < 1e-6), isTrue);
    });

    test('transpose: 좌표·크기를 맞바꾼다', () {
      const EntryItem it = EntryItem(id: 'x', title: 'x');
      final PlacedTile t = transpose(
        const PlacedTile(item: it, left: 1, top: 2, width: 3, height: 4),
      );
      expect(t.left, 2);
      expect(t.top, 1);
      expect(t.width, 4);
      expect(t.height, 3);
    });

    test('가로 축 전치 후 한 행(열)의 항목은 같은 left를 갖는다', () {
      final List<EntryItem> items =
          _items(24, aspect: (int i) => i.isEven ? 1.0 : 1.5);
      final List<PlacedTile> flow = layoutFlow(
        items,
        kind: StaggerKind.horizontal,
        columns: 2,
        width: 400,
      );

      final Map<double, List<PlacedTile>> rows = <double, List<PlacedTile>>{};
      for (final PlacedTile p in flow) {
        rows.putIfAbsent(p.top, () => <PlacedTile>[]).add(p);
      }
      int multi = 0;
      for (final MapEntry<double, List<PlacedTile>> e in rows.entries) {
        final Set<double> lefts =
            e.value.map((PlacedTile p) => transpose(p).left).toSet();
        expect(lefts.length, 1);
        expect(lefts.first, e.key);
        if (e.value.length > 1) multi += 1;
      }
      expect(multi > 0, isTrue);

      final PlacedTile p0 = flow.first;
      final PlacedTile t0 = transpose(p0);
      expect(t0.width, p0.height);
      expect(t0.height, p0.width);
    });

    test('bandTiles: 띠의 주축 구간은 서로 겹치지 않고 모든 타일을 담는다', () {
      final List<PlacedTile> placed =
          packMosaic(_items(60), columns: 4, width: 400);
      final List<TileBand> bands = bandTiles(placed);
      expect(bands.isNotEmpty, isTrue);
      expect(bands.first.extent > 0, isTrue);
      for (int i = 1; i < bands.length; i++) {
        expect(bands[i].top >= bands[i - 1].bottom, isTrue);
        expect(bands[i].extent > 0, isTrue);
      }
      int total = 0;
      for (final TileBand b in bands) {
        total += b.tiles.length;
      }
      expect(total, placed.length);
    });
  });

  group('지연 빌드 · 스크롤 방향', () {
    testWidgets('세 가지 엇갈림 모두 3000개 중 보이는 타일만 만든다',
        (WidgetTester tester) async {
      for (final StaggerKind kind in StaggerKind.values) {
        final int built = await _pumpStagger(tester, kind: kind);
        expect(built > 0, isTrue, reason: '$kind: 아무 타일도 만들지 않았다');
        expect(built, lessThan(400), reason: '$kind: 지연 빌드 실패($built)');
      }
    });

    testWidgets('가로 축 엇갈림도 3000개 중 보이는 타일만 만든다',
        (WidgetTester tester) async {
      final int built = await _pumpStagger(
        tester,
        kind: StaggerKind.vertical,
        axis: Axis.horizontal,
      );
      expect(built > 0, isTrue);
      expect(built, lessThan(400));
    });

    testWidgets('가로 축이면 엇갈림이 가로 SliverList로 그려진다',
        (WidgetTester tester) async {
      await _pumpStagger(
        tester,
        kind: StaggerKind.horizontal,
        axis: Axis.horizontal,
      );
      final CustomScrollView view =
          tester.widget<CustomScrollView>(find.byType(CustomScrollView));
      expect(view.scrollDirection, Axis.horizontal);
    });

    testWidgets('가로 축이면 그리드·자세히·간결도 가로로 스크롤한다',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EntryView(
              items: _items(50),
              mode: EntryViewMode.grid,
              columns: 4,
              axis: Axis.horizontal,
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<CustomScrollView>(find.byType(CustomScrollView))
            .scrollDirection,
        Axis.horizontal,
      );

      for (final EntryViewMode mode in <EntryViewMode>[
        EntryViewMode.detail,
        EntryViewMode.compact,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: EntryView(
                items: _items(50),
                mode: mode,
                axis: Axis.horizontal,
              ),
            ),
          ),
        );
        expect(
          tester.widget<ListView>(find.byType(ListView)).scrollDirection,
          Axis.horizontal,
        );
      }
    });

    testWidgets('세로 축은 기존처럼 위아래로 스크롤한다', (WidgetTester tester) async {
      final int built = await _pumpStagger(tester, kind: StaggerKind.vertical);
      expect(built, lessThan(400));
      expect(
        tester
            .widget<CustomScrollView>(find.byType(CustomScrollView))
            .scrollDirection,
        Axis.vertical,
      );
    });

    testWidgets('그룹 헤더가 있어도 가로 엇갈림이 예외 없이 그려진다',
        (WidgetTester tester) async {
      final List<EntryItem> items = <EntryItem>[
        for (int i = 0; i < 40; i++)
          EntryItem(
            id: 'g$i',
            title: 'g$i',
            group: i < 20 ? 'A' : 'B',
            onTap: () {},
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EntryView(
              items: items,
              mode: EntryViewMode.staggered,
              columns: 3,
              axis: Axis.horizontal,
              staggerKind: StaggerKind.both,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(CustomScrollView), findsOneWidget);
    });

  testWidgets('스태거드 최대 스크롤 길이는 스크롤 위치와 무관하게 일정하다', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EntryView(
            items: _items(600, aspect: (int i) => i < 40 ? 4 : 0.5),
            mode: EntryViewMode.staggered,
            columns: 3,
            axis: Axis.vertical,
            staggerKind: StaggerKind.vertical,
            thumbBuilder: (EntryItem item, double extent) =>
                SizedBox(width: extent, height: extent),
          ),
        ),
      ),
    );
    await tester.pump();

    final ScrollableState scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    final ScrollPosition pos = scrollable.position;
    final double atTop = pos.maxScrollExtent;
    expect(atTop, greaterThan(0));

    // 중간/끝으로 이동해도 총 길이가 변하면 안 된다(스크러버가 진행도로 점프할 때
    // 길이가 흔들리면 픽셀이 왔다갔다해 화면이 번갈아 보인다).
    pos.jumpTo(atTop / 2);
    await tester.pump();
    expect(pos.maxScrollExtent, closeTo(atTop, 0.5));
    pos.jumpTo(atTop);
    await tester.pump();
    expect(pos.maxScrollExtent, closeTo(atTop, 0.5));
    pos.jumpTo(0);
    await tester.pump();
    expect(pos.maxScrollExtent, closeTo(atTop, 0.5));
  });

  testWidgets('pendingCount 만큼 목록 끝에 자리표시가 붙고 썸네일은 만들지 않는다', (
    WidgetTester tester,
  ) async {
    int built = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EntryView(
            items: _items(12),
            pendingCount: 3,
            mode: EntryViewMode.grid,
            columns: 3,
            axis: Axis.vertical,
            thumbBuilder: (EntryItem item, double extent) {
              built += 1;
              return SizedBox(width: extent, height: extent);
            },
          ),
        ),
      ),
    );
    await tester.pump();
    // 실제 항목 12개만 썸네일을 만든다(자리표시는 만들지 않음).
    expect(built, 12);
    expect(find.byType(SizedBox), findsWidgets);
  });
  });
}
