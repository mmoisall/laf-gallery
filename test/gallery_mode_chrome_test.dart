import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/local_fs.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/widgets/entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // 기본 언어가 '시스템 따름'이므로, 테스트 환경(en_US)에서 영어로 그려지지 않게 한국어로 고정한다.
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('ko');
  });

  late Directory root;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{'fsMode': 'direct'});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    SettingsStore.instance.setFsSource('direct');
    // 스크롤이 생기도록 파일을 여러 개 둔다.
    root = Directory.systemTemp.createTempSync('laf_chrome');
    for (int i = 0; i < 60; i++) {
      File('${root.path}${Platform.pathSeparator}f$i.txt').writeAsStringSync('x');
    }
    // 탐색기가 이 폴더에서 시작하게 한다.
    SettingsStore.instance.setExplorerRootMode(ExplorerRootMode.lastView);
    SettingsStore.instance.setExplorerLastView(
      ids: <String>[root.path],
      names: <String>['tmp'],
      rootId: root.path,
      scroll: 0,
    );
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('갤러리모드에서 스크롤하면 위 탭바도 함께 올라간다',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 실제 파일 IO가 가짜 시계에서 멈추지 않도록, 부팅·탭 전환·목록 로딩을
    // 모두 runAsync 안에서 끝낸다.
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

    expect(find.byType(GalleryModeScreen), findsOneWidget);
    expect(find.text('f0.txt'), findsOneWidget);

    // 갤러리모드의 목록(EntryView)을 위로 민다(경로바·PageView 아님).
    final Finder list = find
        .descendant(
          of: find.byType(EntryView),
          matching: find.byType(Scrollable),
        )
        .first;
    final ScrollPosition pos = tester.state<ScrollableState>(list).position;
    final double listTopBefore = tester.getTopLeft(list).dy;

    await tester.drag(list, const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(pos.pixels, greaterThan(0));

    // 위 탭바는 위로 밀려나고, 갤러리 앱바·하단 툴바도 화면 밖으로 사라진다.
    expect(tester.getTopLeft(find.text('히스토리')).dy, lessThan(0));
    final Finder gAppBar = find.descendant(
      of: find.byType(GalleryModeScreen),
      matching: find.byType(AppBar),
    );
    expect(tester.getTopLeft(gAppBar.first).dy, lessThan(0));
    final double toolY = tester.getTopLeft(find.text('60개')).dy;
    expect(toolY, greaterThan(tester.view.physicalSize.height));

    // 숨김은 화면(목록 위치)에 영향을 주지 않는다.
    expect(tester.getTopLeft(list).dy, listTopBefore);

    // 위로 올리면 다시 나타난다.
    await tester.drag(list, const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getTopLeft(find.text('히스토리')).dy, greaterThan(0));
    expect(tester.getTopLeft(gAppBar.first).dy, greaterThan(0));
  });

  testWidgets('다른 탭 갔다 돌아와도 뒤로가기가 폴더 상위로 간다',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 하위 폴더를 하나 만든다.
    Directory('${root.path}${Platform.pathSeparator}sub').createSync();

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

    // 하위 폴더로 들어간다.
    await tester.runAsync(() async {
      await tester.tap(find.text('sub'));
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pump();
      }
    });
    await tester.pump();
    expect(find.text('sub'), findsWidgets);

    // 다른 탭에 갔다가 돌아온다.
    await tester.tapAt(tester.getCenter(find.text('홈')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(tester.getCenter(find.text('탐색기')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 뒤로가기: 앱이 꺼지지 않고 상위 폴더로 가야 한다.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('한 번 더 누르면 종료합니다'), findsNothing);
    expect(find.byType(GalleryModeScreen), findsOneWidget);
  });

  testWidgets('리딩모드를 열고 탭을 오간 뒤에도 뒤로가기가 순서대로 동작한다',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Directory('${root.path}${Platform.pathSeparator}sub').createSync();
    File('${root.path}${Platform.pathSeparator}sub${Platform.pathSeparator}a.png')
        .writeAsBytesSync(<int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG 시그니처(내용은 무효)
    ]);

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

    // 하위 폴더 진입 → 이미지 열기(리딩모드).
    await tester.runAsync(() async {
      await tester.tap(find.text('sub'));
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pump();
      }
      await tester.tap(find.text('a.png'));
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pump();
      }
    });
    await tester.pump();

    // 리딩모드를 닫는다(이때 위 탭바가 돌아온다).
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('한 번 더 누르면 종료합니다'), findsNothing);
    expect(find.byType(GalleryModeScreen), findsOneWidget);

    // 다른 탭에 갔다가 돌아온다.
    await tester.tapAt(tester.getCenter(find.text('홈')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(tester.getCenter(find.text('탐색기')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 뒤로가기: 앱이 꺼지지 않고 상위 폴더로 가야 한다.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('한 번 더 누르면 종료합니다'), findsNothing);
    expect(find.byType(GalleryModeScreen), findsOneWidget);
  });

  test('GalleryEntry는 수정 시각을 보존한다(날짜 정렬에 필요)', () {
    final GalleryEntry e = GalleryEntry.fromLocal(
      const LocalEntry(
        name: 'a.txt',
        id: '/tmp/a.txt',
        isDir: false,
        size: 3,
        mtimeMs: 1234,
      ),
    );
    expect(e.mtimeMs, 1234);
  });

  testWidgets('정렬을 바꿔도 누른 사진이 리딩모드에서 열린다',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 이미지 4장 + 다른 파일들.
    final Uint8List png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
    );
    for (final String n in <String>['c.png', 'a.png', 'd.png', 'b.png']) {
      File('${root.path}${Platform.pathSeparator}$n').writeAsBytesSync(png);
    }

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

    // 이름 정렬(오름차순)에서 3번째 사진을 누른다.
    final Finder third = find.text('c.png');
    expect(third, findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(third);
      await tester.pump();
      for (int i = 0; i < 12; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pump();
      }
    });
    await tester.pump();
    // 툴바를 열어 진행 표시를 본다.
    await tester.tapAt(const Offset(200, 400));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('3 / 4'), findsWidgets);
  });
}
