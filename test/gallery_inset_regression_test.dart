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

/// 9개 매트릭스 해상도의 논리 크기(dp).
const List<Size> _sizes = <Size>[
  Size(393, 698),
  Size(360, 640),
  Size(360, 720),
  Size(360, 840),
  Size(309, 549),
  Size(601, 962),
  Size(1024, 768),
  Size(962, 601),
  Size(683, 683),
];

Future<void> _boot(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.runAsync(() async {
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.text('탐색기')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (int i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await tester.pump();
    }
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('ko');
  });

  testWidgets('9개 크기에서 내용이 바 아래에서 바로 시작한다(죽은 여백 없음)', (
    WidgetTester tester,
  ) async {
    final Directory root = Directory.systemTemp.createTempSync('laf_inset');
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
    addTearDown(tester.view.reset);

    for (final Size size in _sizes) {
      await _boot(tester, size);
      final Finder crumb = find.byKey(const Key('gm_breadcrumb'));
      expect(crumb, findsOneWidget, reason: '$size: 경로 줄이 없다');
      final double barBottom = tester.getBottomRight(crumb).dy;
      final Finder entry = find.byType(EntryView);
      expect(entry, findsOneWidget, reason: '$size: 갤러리 본문이 없다');
      final Finder header = find.text('파일');
      expect(header, findsOneWidget, reason: '$size: 그룹 머리글이 없다');
      final double gap = tester.getTopLeft(header).dy - barBottom;
      expect(
        gap,
        inInclusiveRange(0, 16),
        reason: '$size: 바 아래 여백이 ${gap.toStringAsFixed(1)}dp로 어긋났다',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
    root.deleteSync(recursive: true);
  });
}
