import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 갤러리모드 폴더를 하나 만들고 탐색기 탭을 그 폴더에서 시작하게 한다.
Future<Directory> _prepare() async {
  final Directory root = Directory.systemTemp.createTempSync('laf_swipe');
  for (int i = 0; i < 40; i++) {
    File('${root.path}${Platform.pathSeparator}f$i.txt').writeAsStringSync('x');
  }
  SharedPreferences.setMockInitialValues(<String, Object>{'fsMode': 'direct'});
  await LibraryStore.init();
  await SettingsStore.init();
  await NetworkStore.init();
  await HistoryStore.init();
  await FavoritesStore.init();
  SettingsStore.instance.setFsSource('direct');
  SettingsStore.instance.setExplorerRootMode(ExplorerRootMode.lastView);
  SettingsStore.instance.setExplorerLastView(
    ids: <String>[root.path],
    names: <String>['tmp'],
    rootId: root.path,
    scroll: 0,
  );
  return root;
}

Future<void> _bootExplorer(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.text('탐색기')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (int i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await tester.pump();
    }
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

double _page(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.page!;

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('ko');
  });

  testWidgets('가로 스크롤 갤러리에서는 오른쪽 스와이프가 탭을 바꾸지 않는다', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Directory root = await _prepare();
    SettingsStore.instance.setGalleryAxis(GalleryAxis.horizontal);
    await _bootExplorer(tester);

    final double before = _page(tester);
    expect(find.byType(EntryView), findsOneWidget);
    await tester.drag(find.byType(EntryView), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(_page(tester), closeTo(before, 0.01));
    root.deleteSync(recursive: true);
  });

  testWidgets('세로 스크롤 갤러리에서는 탭 스와이프가 그대로 동작한다', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Directory root = await _prepare();
    SettingsStore.instance.setGalleryAxis(GalleryAxis.vertical);
    await _bootExplorer(tester);

    final double before = _page(tester);
    await tester.drag(find.byType(EntryView), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(_page(tester), lessThan(before));
    root.deleteSync(recursive: true);
  });
}
