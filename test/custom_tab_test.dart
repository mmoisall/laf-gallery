import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/custom_tab_store.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/custom_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initStores([
  Map<String, Object> prefs = const <String, Object>{},
]) async {
  SharedPreferences.setMockInitialValues(prefs);
  await SettingsStore.init();
  await FavoritesStore.init();
  await CustomTabStore.init();
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(700, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(home: CustomScreen()));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('빈 커스텀 탭에서 기본 화면을 추가한다', (WidgetTester tester) async {
    await _initStores();
    await _pump(tester);

    expect(find.text('나만의 커스텀 탭'), findsOneWidget);
    await tester.tap(find.text('항목 추가'));
    await tester.pumpAndSettle();

    expect(find.text('기본 화면'), findsOneWidget);
    await tester.tap(find.text('즐겨찾기'));
    await tester.pumpAndSettle();

    expect(CustomTabStore.instance.items, hasLength(1));
    expect(CustomTabStore.instance.items.single.kind, CustomTabKind.favorites);
    expect(find.text('즐겨찾기'), findsOneWidget);
    expect(find.byTooltip('편집'), findsOneWidget);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('customTabItems'), contains('favorites'));
  });

  testWidgets('즐겨찾기 바로가기를 커스텀 탭에 추가한다', (WidgetTester tester) async {
    await _initStores();
    FavoritesStore.instance.add(
      FavoriteEntry.shortcut(
        path: r'C:\media\comics',
        name: '내 만화',
        isFolder: true,
      ),
    );
    await _pump(tester);

    await tester.tap(find.text('항목 추가'));
    await tester.pumpAndSettle();
    expect(find.text('즐겨찾기 바로가기'), findsOneWidget);
    await tester.tap(find.text('내 만화'));
    await tester.pumpAndSettle();

    final CustomTabItem item = CustomTabStore.instance.items.single;
    expect(item.kind, CustomTabKind.shortcut);
    expect(item.path, r'C:\media\comics');
    expect(item.isFolder, isTrue);
    expect(find.text('내 만화'), findsOneWidget);
  });

  testWidgets('편집 모드에서 항목을 삭제한다', (WidgetTester tester) async {
    await _initStores();
    CustomTabStore.instance.add(CustomTabItem.builtin(CustomTabKind.favorites));
    await _pump(tester);

    await tester.tap(find.byTooltip('편집'));
    await tester.pump();
    expect(find.byIcon(Icons.drag_handle), findsOneWidget);
    await tester.tap(find.byTooltip('삭제'));
    await tester.pump();

    expect(CustomTabStore.instance.items, isEmpty);
    expect(find.text('나만의 커스텀 탭'), findsOneWidget);
  });
}
