import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/home_screen.dart';
import 'package:laf_gallery/screens/settings_screen.dart';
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

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('ko');
  });

  testWidgets('시스템 글자 1.3배는 1.15배로 제한한다', (WidgetTester tester) async {
    await _initStores();
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(
      tester.platformDispatcher.clearTextScaleFactorTestValue,
    );
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(_textScaleAt(tester, find.byType(HomeScreen)), closeTo(1.15, 1e-6));
  });

  testWidgets('시스템 글자 0.85배도 1.0배 아래로 내려가지 않는다', (
    WidgetTester tester,
  ) async {
    await _initStores();
    tester.platformDispatcher.textScaleFactorTestValue = 0.85;
    addTearDown(
      tester.platformDispatcher.clearTextScaleFactorTestValue,
    );
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    expect(_textScaleAt(tester, find.byType(HomeScreen)), closeTo(1.0, 1e-6));
  });

  testWidgets('확장 폭 홈은 4열, 설정은 2열로 펼친다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    final Finder cards = find.byType(Card);
    expect(cards.evaluate().length, greaterThanOrEqualTo(4));
    final Rect first = tester.getRect(cards.at(0));
    final Rect second = tester.getRect(cards.at(1));
    final Rect third = tester.getRect(cards.at(2));
    expect(second.top, closeTo(first.top, 1));
    expect(second.left, greaterThan(first.right));
    expect(third.top, greaterThan(first.bottom - 1));

    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    final Finder settings = find.byType(SettingsScreen);
    expect(find.text('화면'), findsOneWidget);
    final Finder rightColumn = find.descendant(
      of: settings,
      matching: find.text('폴더별 설정'),
    );
    expect(rightColumn, findsOneWidget);
    // 2열이면 오른쪽 단 항목이 화면 중앙보다 오른쪽에서 시작한다.
    expect(tester.getTopLeft(rightColumn).dx, greaterThan(450));
  });

  testWidgets('중간 폭 홈은 3열(2+1)로 펼친다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    final Finder cards = find.byType(Card);
    final Rect first = tester.getRect(cards.at(0));
    final Rect second = tester.getRect(cards.at(1));
    final Rect third = tester.getRect(cards.at(2));
    final Rect connect = tester.getRect(cards.at(4));
    expect(second.top, closeTo(first.top, 1));
    expect(third.top, greaterThan(first.bottom - 1));
    // 오른쪽 '연결' 단은 왼쪽 단보다 오른쪽, 1열.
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

  testWidgets('중간 폭(600~899dp)은 상단 탭을 유지한다', (
    WidgetTester tester,
  ) async {
    await _initStores();
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
    expect(find.byType(NavigationRail), findsNothing);
  });
}
