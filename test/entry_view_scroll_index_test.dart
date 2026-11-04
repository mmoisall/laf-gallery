import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';

EntryItem _item(String id, {double aspect = 1, String? group, String? subtitle, String? detail}) =>
    EntryItem(
      id: id,
      title: id,
      aspect: aspect,
      group: group,
      subtitle: subtitle,
      detail: detail,
    );

EntryViewScrollMetrics _measure(
  List<EntryItem> items, {
  EntryViewMode mode = EntryViewMode.grid,
  int columns = 2,
  Axis axis = Axis.vertical,
  StaggerKind kind = StaggerKind.vertical,
  Size viewport = const Size(203, 500),
  EdgeInsets padding = EdgeInsets.zero,
}) =>
    measureEntryViewScroll(
      items: items,
      mode: mode,
      columns: columns,
      axis: axis,
      staggerKind: kind,
      viewportSize: viewport,
      scrollPadding: padding,
    );

void main() {
  group('EntryView scroll index', () {
    test('vertical grid uses square rows, delegate spacing, and padding', () {
      final EntryViewScrollMetrics metrics = _measure(
        <EntryItem>[_item('a'), _item('b'), _item('c')],
        padding: const EdgeInsets.only(top: 11, bottom: 17),
      );

      // Grid cross extent is 203 - 6px grid padding; two square cells have
      // one 3px gap. The first row begins after scroll and grid padding.
      const double cell = (203 - 6 - 3) / 2;
      expect(metrics.items.map((EntryViewScrollPosition p) => p.offset),
          <double>[14, 14, 14 + cell + 3]);
      expect(metrics.contentExtent, 14 + cell * 2 + 3 + 17 + 3);
      expect(metrics.viewportExtent, 500);
    });

    test('horizontal grid measures cells against viewport height', () {
      final EntryViewScrollMetrics metrics = _measure(
        <EntryItem>[_item('a'), _item('b'), _item('c')],
        axis: Axis.horizontal,
        viewport: const Size(500, 203),
        padding: const EdgeInsets.only(left: 7, right: 13),
      );

      const double cell = (203 - 6 - 3) / 2;
      expect(metrics.items.map((EntryViewScrollPosition p) => p.offset),
          <double>[10, 10, 10 + cell + 3]);
      expect(metrics.contentExtent, 10 + cell * 2 + 3 + 13 + 3);
      expect(metrics.viewportExtent, 500);
    });

    test('all stagger layouts use layoutFlow coordinates in either axis', () {
      final List<EntryItem> items = <EntryItem>[
        _item('tall', aspect: 2.4),
        _item('short'),
        _item('next', aspect: 1.3),
        _item('last', aspect: 0.7),
        _item('fifth', aspect: 1.8),
      ];
      for (final StaggerKind kind in StaggerKind.values) {
        for (final Axis axis in Axis.values) {
          final Size viewport = axis == Axis.vertical
              ? const Size(203, 500)
              : const Size(500, 203);
          final double layoutWidth =
              (axis == Axis.vertical ? viewport.width : viewport.height) - 6;
          final List<PlacedTile> placed = layoutFlow(
            items,
            kind: kind,
            columns: 2,
            width: layoutWidth,
            invertAspect: axis == Axis.horizontal,
          );
          final EntryViewScrollMetrics metrics = _measure(
            items,
            mode: EntryViewMode.staggered,
            kind: kind,
            axis: axis,
            viewport: viewport,
          );
          for (int i = 0; i < items.length; i++) {
            final double expected =
                (axis == Axis.vertical ? placed[i].top : transpose(placed[i]).left) + 3;
            expect(metrics.items[i].id, items[i].id);
            expect(metrics.items[i].offset, expected,
                reason: '$kind / $axis / ${items[i].id}');
          }
          if (kind == StaggerKind.vertical && axis == Axis.vertical) {
            expect(metrics.items[0].offset, isNot(metrics.items[2].offset),
                reason: 'the tall first tile pushes its next lane item down');
          }
        }
      }
    });

    test('group headers and stagger run padding accumulate between groups', () {
      final List<EntryItem> items = <EntryItem>[
        _item('a', group: 'one'),
        _item('b', group: 'one'),
        _item('c', group: 'two'),
      ];
      final EntryViewScrollMetrics grid = _measure(
        items,
        padding: const EdgeInsets.only(top: 5, bottom: 9),
      );
      const double cell = (203 - 3) / 2;
      expect(grid.items[0].offset, 35);
      expect(grid.items[1].offset, 35);
      expect(grid.items[2].offset, 35 + cell + 30);
      expect(grid.contentExtent, 35 + cell + 30 + cell + 9);

      final EntryViewScrollMetrics stagger = _measure(
        items,
        mode: EntryViewMode.staggered,
        columns: 2,
        padding: const EdgeInsets.only(top: 5, bottom: 9),
      );
      const double firstRunHeight = (203 - 6 - 3) / 2;
      expect(stagger.items[0].offset, 38);
      expect(stagger.items[2].offset, 5 + 30 + firstRunHeight + 6 + 30 + 3);
    });

    test('detail and compact rows follow group run order and row heights', () {
      final List<EntryItem> items = <EntryItem>[
        _item('a', group: 'folder'),
        _item('b', subtitle: 'sub'),
        _item('c', detail: 'date'),
      ];
      final EntryViewScrollMetrics detail = _measure(
        items,
        mode: EntryViewMode.detail,
        padding: const EdgeInsets.only(top: 4, bottom: 8),
      );
      expect(detail.items.map((EntryViewScrollPosition p) => p.offset),
          <double>[34, 82, 146]);
      expect(detail.contentExtent, 218);

      final EntryViewScrollMetrics compact = _measure(
        items,
        mode: EntryViewMode.compact,
        padding: const EdgeInsets.only(top: 4, bottom: 8),
      );
      expect(compact.items.map((EntryViewScrollPosition p) => p.offset),
          <double>[34, 74, 114]);
      expect(compact.contentExtent, 162);

      final EntryViewScrollMetrics horizontal = _measure(
        items,
        mode: EntryViewMode.compact,
        axis: Axis.horizontal,
        viewport: const Size(300, 180),
        padding: const EdgeInsets.only(left: 7, right: 9),
      );
      expect(horizontal.items.map((EntryViewScrollPosition p) => p.offset),
          <double>[307, 607, 907]);
      expect(horizontal.viewportExtent, 300);
    });

    test('empty input, duplicate IDs, and nearest boundary selection are safe', () {
      final EntryViewScrollMetrics empty = _measure(
        const <EntryItem>[],
        viewport: const Size(double.infinity, 0),
        padding: EdgeInsets.zero,
      );
      expect(empty.items, isEmpty);
      expect(empty.contentExtent, 0);
      expect(empty.viewportExtent, 0);
      expect(empty.itemAtOffset(0), isNull);
      expect(empty.itemAtFraction(1), isNull);

      final EntryViewScrollMetrics metrics = _measure(
        <EntryItem>[_item('duplicate'), _item('duplicate'), _item('last')],
        mode: EntryViewMode.compact,
        viewport: const Size(200, 20),
      );
      expect(metrics.items.map((EntryViewScrollPosition p) => p.offset),
          <double>[0, 40, 80]);
      expect(metrics.offsetForId('duplicate'), 0);
      expect(metrics.offsetForId('missing', fallback: 12), 12);
      expect(metrics.itemAtOffset(-1)?.id, 'duplicate');
      expect(metrics.itemAtOffset(20)?.offset, 0); // Equal-distance tie.
      expect(metrics.itemAtOffset(40)?.offset, 40);
      expect(metrics.itemAtOffset(100)?.id, 'last');
      expect(metrics.itemAtFraction(0)?.offset, 0);
      expect(metrics.itemAtFraction(0.4)?.offset, 40);
      expect(metrics.itemAtFraction(1)?.offset, 80);
      expect(metrics.itemAtFraction(2)?.offset, 80);
    });
  });
}
