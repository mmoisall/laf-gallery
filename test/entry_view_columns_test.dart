import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';

List<EntryItem> _items(int n) => <EntryItem>[
  for (int i = 0; i < n; i++) EntryItem(id: 'item-$i', title: '이름 $i'),
];

EntryViewScrollMetrics _measure(int columns, int count) {
  return measureEntryViewScroll(
    items: _items(count),
    mode: EntryViewMode.grid,
    columns: columns,
    staggerKind: StaggerKind.vertical,
    axis: Axis.vertical,
    viewportSize: const Size(400, 800),
    scrollPadding: EdgeInsets.zero,
  );
}

void main() {
  test('갤러리 1열은 항목을 한 줄에 하나씩 배치한다', () {
    final EntryViewScrollMetrics m = _measure(1, 4);
    expect(m.items[1].offset, greaterThan(m.items[0].offset));
    expect(m.items[2].offset, greaterThan(m.items[1].offset));
  });

  test('갤러리 12열은 12개를 한 줄에 배치한다', () {
    final EntryViewScrollMetrics m = _measure(12, 26);
    expect(m.items[11].offset, m.items[0].offset);
    expect(m.items[12].offset, greaterThan(m.items[0].offset));
  });

  test('갤러리 24열은 24개를 한 줄에 배치한다', () {
    final EntryViewScrollMetrics m = _measure(24, 50);
    expect(m.items[23].offset, m.items[0].offset);
    expect(m.items[24].offset, greaterThan(m.items[0].offset));
  });
}
