import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/home_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // 기본 언어가 '시스템 따름'이므로, 테스트 환경(en_US)에서 영어로 그려지지 않게 한국어로 고정한다.
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('ko');
  });

  testWidgets('스크롤로 상단 탭바가 숨고, 올리면 다시 나타난다', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    // 홈 화면이 스크롤될 만큼 작은 화면으로 본다.
    tester.view.physicalSize = const Size(400, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    expect(find.text('히스토리'), findsOneWidget);
    final double pageTopBefore = tester.getTopLeft(find.byType(PageView)).dy;

    // 홈 화면 목록을 위로 밀어(아래로 스크롤) 탭 바를 숨긴다.
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // 탭 바는 위로 밀려나 사라지지만, 화면(스크롤 영역)은 그대로다.
    expect(tester.getTopLeft(find.text('히스토리')).dy, lessThan(0));
    expect(tester.getTopLeft(find.byType(PageView)).dy, pageTopBefore);

    // 위로 올리면 다시 나타난다.
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getTopLeft(find.text('히스토리')).dy, greaterThan(0));
    expect(tester.getTopLeft(find.byType(PageView)).dy, pageTopBefore);
  });

  testWidgets('탭 바는 화면 위에 겹쳐 그려지고 내용은 그 아래에서 시작한다',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    // 화면(페이지 영역)은 맨 위부터 전체를 쓴다 - 탭 바 때문에 밀리지 않는다.
    expect(tester.getTopLeft(find.byType(PageView)).dy, 0);
    // 탭 바 아래 여백(빈 띠) 없이 바로 앱바가 시작한다.
    final Finder appBar = find.descendant(
      of: find.byType(PageView),
      matching: find.byType(AppBar),
    );
    expect(tester.getTopLeft(appBar.first).dy, kTopTabBarHeight);
    expect(tester.takeException(), isNull);
  });

  testWidgets('탭 스와이프로는 위 탭바가 움직이지 않는다', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    final double tabYBefore = tester.getTopLeft(find.text('히스토리')).dy;
    final double pageTopBefore = tester.getTopLeft(find.byType(PageView)).dy;

    // 탭을 옆으로 밀어(스와이프) 다음 탭으로 이동한다.
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 탭 바와 본문이 출렁이지 않아야 한다.
    expect(tester.getTopLeft(find.text('히스토리')).dy, tabYBefore);
    expect(tester.getTopLeft(find.byType(PageView)).dy, pageTopBefore);
  });
}
