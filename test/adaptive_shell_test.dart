import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/home_screen.dart';
import 'package:laf_gallery/screens/custom_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initStores() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await LibraryStore.init();
  await SettingsStore.init();
  await NetworkStore.init();
  await HistoryStore.init();
  await FavoritesStore.init();
}

double _textScaleAt(WidgetTester tester, Finder finder) =>
    MediaQuery.textScalerOf(tester.element(finder)).scale(1);

/// 홈의 새 섹션 타일은 `Card`가 아니라 `InkWell`이다.
Finder _homeTile(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first;

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale(
      'ko',
    );
  });

  testWidgets('시스템 글자 1.3배는 1.15배로 제한한다', (WidgetTester tester) async {
    await _initStores();
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(_textScaleAt(tester, find.byType(HomeScreen)), closeTo(1.15, 1e-6));
  });

  testWidgets('시스템 글자 0.85배도 1.0배 아래로 내려가지 않는다', (WidgetTester tester) async {
    await _initStores();
    tester.platformDispatcher.textScaleFactorTestValue = 0.85;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    expect(_textScaleAt(tester, find.byType(HomeScreen)), closeTo(1.0, 1e-6));
  });

  testWidgets('확장 폭 홈은 4열, 커스텀은 2열로 펼친다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    final Rect first = tester.getRect(_homeTile('메인갤러리'));
    final Rect second = tester.getRect(_homeTile('미디어 탐색기'));
    final Rect third = tester.getRect(_homeTile('앨범'));
    expect(second.top, closeTo(first.top, 1));
    expect(second.left, greaterThan(first.right));
    expect(third.top, greaterThan(first.bottom - 1));

    // 레일에서 커스텀 탭으로 이동한다.
    await tester.tap(find.text('커스텀'));
    await tester.pumpAndSettle();

    final Finder custom = find.byType(CustomScreen);
    expect(custom, findsOneWidget);
    final Finder sectionTile = find.byKey(const Key('custom_section_screen'));
    final Finder theme = find.text('테마');
    // 2열이면 왼쪽 섹션 목록과 오른쪽 옵션이 나란히 있다.
    expect(sectionTile, findsOneWidget);
    expect(theme, findsOneWidget);
    expect(
      tester.getTopLeft(sectionTile).dx,
      lessThan(tester.getTopLeft(theme).dx),
    );
    // 다른 섹션 본문은 선택하기 전에는 그리지 않는다.
    expect(find.text('기본 화면'), findsNothing);
    await tester.tap(find.byKey(const Key('custom_section_explorer')));
    await tester.pump();
    expect(find.text('기본 화면'), findsOneWidget);
    expect(find.text('테마'), findsNothing);
  });

  testWidgets('중간 폭 홈은 3열(2+1)로 펼친다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    final Rect first = tester.getRect(_homeTile('메인갤러리'));
    final Rect second = tester.getRect(_homeTile('미디어 탐색기'));
    final Rect third = tester.getRect(_homeTile('앨범'));
    final Rect connect = tester.getRect(_homeTile('네트워크'));
    expect(second.top, closeTo(first.top, 1));
    expect(third.top, greaterThan(first.bottom - 1));
    // 오른쪽 '연결' 단은 왼쪽 단보다 오른쪽.
    expect(connect.left, greaterThan(second.right));
  });

  testWidgets('확장 폭(≥900dp)에서는 상단 탭 대신 내비게이션 레일을 쓴다', (
    WidgetTester tester,
  ) async {
    await _initStores();
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    expect(find.byType(NavigationRail), findsOneWidget);
  });

  testWidgets('중간 폭(600~899dp)은 상단 탭을 유지한다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    expect(find.byType(NavigationRail), findsNothing);
  });
}
