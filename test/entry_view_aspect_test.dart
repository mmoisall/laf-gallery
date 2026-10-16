import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const List<EntryItem> _twoItems = <EntryItem>[
  EntryItem(id: 'a', title: 'a', aspect: 1),
  EntryItem(id: 'b', title: 'b', aspect: 2),
];

Future<void> _pump(
  WidgetTester tester, {
  required EntryViewMode mode,
  bool? aspectTiles,
  List<EntryItem> items = _twoItems,
}) async {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EntryView(
          items: items,
          mode: mode,
          columns: 2,
          aspectTiles: aspectTiles,
          tileKey: (EntryItem item) => ValueKey<String>('tk-${item.id}'),
        ),
      ),
    ),
  );
  await tester.pump();
}

Size _sizeOf(WidgetTester tester, String id) =>
    tester.getSize(find.byKey(ValueKey<String>('tk-$id')));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('grid + aspectTiles=false: 모든 타일이 정사각', (WidgetTester tester) async {
    await _pump(tester, mode: EntryViewMode.grid, aspectTiles: false);
    final Size a = _sizeOf(tester, 'a');
    final Size b = _sizeOf(tester, 'b');
    expect(a.width, closeTo(a.height, 0.01));
    expect(b.width, closeTo(b.height, 0.01));
    // 같은 열 수라 두 타일 폭은 같다.
    expect(a.width, closeTo(b.width, 0.01));
  });

  testWidgets('grid + aspectTiles=true: 비율대로 높이', (WidgetTester tester) async {
    await _pump(tester, mode: EntryViewMode.grid, aspectTiles: true);
    final Size a = _sizeOf(tester, 'a');
    final Size b = _sizeOf(tester, 'b');
    expect(a.width, closeTo(a.height, 0.01));
    expect(b.height, closeTo(b.width * 2, 0.5));
  });

  testWidgets('staggered + aspectTiles=false: 비율이 달라도 정사각', (
    WidgetTester tester,
  ) async {
    await _pump(tester, mode: EntryViewMode.staggered, aspectTiles: false);
    final Size a = _sizeOf(tester, 'a');
    final Size b = _sizeOf(tester, 'b');
    expect(a.width, closeTo(a.height, 0.01));
    expect(b.width, closeTo(b.height, 0.01));
  });

  testWidgets('staggered + aspectTiles=true: 비율이 클수록 높다', (
    WidgetTester tester,
  ) async {
    await _pump(tester, mode: EntryViewMode.staggered, aspectTiles: true);
    final Size a = _sizeOf(tester, 'a');
    final Size b = _sizeOf(tester, 'b');
    expect(a.width, closeTo(a.height, 0.01));
    expect(b.height, closeTo(b.width * 2, 0.5));
    expect(b.height, greaterThan(a.height));
  });

  testWidgets('detail/compact는 aspectTiles와 무관하게 같다', (
    WidgetTester tester,
  ) async {
    for (final EntryViewMode mode in <EntryViewMode>[
      EntryViewMode.detail,
      EntryViewMode.compact,
    ]) {
      await _pump(tester, mode: mode, aspectTiles: false);
      final Size square = _sizeOf(tester, 'b');
      await _pump(tester, mode: mode, aspectTiles: true);
      final Size ratio = _sizeOf(tester, 'b');
      expect(ratio, square, reason: '$mode');
    }
  });

  test('galleryAspectTiles 저장/복원(자동=null 포함)', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    expect(SettingsStore.instance.galleryAspectTiles, isNull, reason: '기본은 자동');

    SettingsStore.instance.setGalleryAspectTiles(true);
    await pumpEventQueue();
    await SettingsStore.init();
    expect(SettingsStore.instance.galleryAspectTiles, isTrue);

    SettingsStore.instance.setGalleryAspectTiles(false);
    await pumpEventQueue();
    await SettingsStore.init();
    expect(SettingsStore.instance.galleryAspectTiles, isFalse);

    // 다시 자동으로 되돌리면 저장 키가 지워진다.
    SettingsStore.instance.setGalleryAspectTiles(null);
    await pumpEventQueue();
    await SettingsStore.init();
    expect(SettingsStore.instance.galleryAspectTiles, isNull);
  });

  testWidgets('자동(null): grid는 정사각, staggered는 원본 비율', (WidgetTester tester) async {
    await _pump(tester, mode: EntryViewMode.grid);
    final Size gridB = _sizeOf(tester, 'b');
    expect(gridB.width, closeTo(gridB.height, 0.01), reason: 'grid 자동=정사각');

    await _pump(tester, mode: EntryViewMode.staggered);
    final Size stagB = _sizeOf(tester, 'b');
    expect(stagB.height, closeTo(stagB.width * 2, 0.5), reason: 'staggered 자동=원본 비율');
  });
}
