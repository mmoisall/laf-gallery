import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/home_cards.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/custom_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initStores([
  Map<String, Object> prefs = const <String, Object>{},
]) async {
  SharedPreferences.setMockInitialValues(prefs);
  await LibraryStore.init();
  await SettingsStore.init();
  await NetworkStore.init();
  await HistoryStore.init();
  await FavoritesStore.init();
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(700, 9000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(home: CustomScreen()));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('홈 카드를 숨기고 순서를 바꾸면 저장된다', (WidgetTester tester) async {
    await _initStores();
    await _pump(tester);

    expect(find.text('홈 미리보기'), findsOneWidget);
    final Finder albums = find.byKey(const Key('home_card_albums'));
    expect(albums, findsOneWidget);
    await tester.tap(
      find.descendant(of: albums, matching: find.byType(Switch)),
    );
    await tester.pump();
    expect(SettingsStore.instance.hiddenHomeCards, contains(HomeCardId.albums));

    final Finder network = find.byKey(const Key('home_card_network'));
    final int before = SettingsStore.instance.homeOrder.indexOf(
      HomeCardId.network,
    );
    await tester.tap(
      find.descendant(of: network, matching: find.byIcon(Icons.arrow_upward)),
    );
    await tester.pump();
    expect(
      SettingsStore.instance.homeOrder.indexOf(HomeCardId.network),
      lessThan(before),
    );

    await tester.pumpAndSettle();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('homeHidden'), contains(HomeCardId.albums));
    expect(prefs.getStringList('homeOrder'), isNotNull);
  });

  testWidgets('좁은 폭·글자 배율에서도 세 보드가 넘치지 않는다', (WidgetTester tester) async {
    await _initStores();
    for (final Size size in <Size>[
      const Size(309, 549),
      const Size(360, 640),
      const Size(700, 900),
    ]) {
      for (final double scale in <double>[1, 1.15]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(const MaterialApp(home: CustomScreen()));
        await tester.pump();
        for (final String board in <String>['홈', '탭', '갤러리']) {
          await tester.tap(find.text(board));
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: '$size x$scale $board',
          );
        }
      }
    }
  });

  testWidgets('탭 숨김과 갤러리 구성 보드가 동작한다', (WidgetTester tester) async {
    await _initStores();
    await _pump(tester);

    await tester.tap(find.text('탭'));
    await tester.pump();
    expect(find.text('탭 미리보기'), findsOneWidget);
    final Finder history = find.byKey(const Key('custom_tab_history'));
    expect(history, findsOneWidget);
    await tester.tap(
      find.descendant(of: history, matching: find.byType(Switch)),
    );
    await tester.pump();
    expect(SettingsStore.instance.hiddenTabs, contains(AppTab.history));

    await tester.tap(find.text('갤러리'));
    await tester.pump();
    expect(find.text('갤러리 미리보기'), findsOneWidget);
    expect(find.text('갤러리 구성'), findsOneWidget);
    expect(find.text('타일 모양'), findsOneWidget);
  });
}
