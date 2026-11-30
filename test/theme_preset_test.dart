import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/custom_tab_store.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/display_settings_screen.dart';
import 'package:laf_gallery/screens/home_shell.dart';
import 'package:laf_gallery/theme.dart';
import 'package:laf_gallery/widgets/settings_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initStores([Map<String, Object> prefs = const <String, Object>{}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  await LibraryStore.init();
  await SettingsStore.init();
  await NetworkStore.init();
  await HistoryStore.init();
  await FavoritesStore.init();
  await CustomTabStore.init();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('ko');
  });

  test('기본 프리셋은 기존 라이트/다크 테마 모습을 그대로 쓴다', () {
    final ColorScheme light = ColorScheme.fromSeed(
      seedColor: kSeed,
      brightness: Brightness.light,
    );
    final ColorScheme dark = ColorScheme.fromSeed(
      seedColor: kSeed,
      brightness: Brightness.dark,
    );
    final ThemeData l = buildLightTheme();
    final ThemeData d = buildDarkTheme();

    expect(l.colorScheme.primary, light.primary);
    expect(l.scaffoldBackgroundColor, light.surface);
    expect(d.colorScheme.primary, dark.primary);
    expect(d.scaffoldBackgroundColor, dark.surface);
    expect(
      l.cardTheme.color,
      light.surfaceContainerHighest.withValues(alpha: 0.5),
    );
    expect(d.appBarTheme.backgroundColor, dark.surface);
  });

  test('프리셋을 명시해도 기본 프리셋과 같은 테마가 나온다', () {
    expect(
      buildLightTheme(AppThemePreset.classic).colorScheme.primary,
      buildLightTheme().colorScheme.primary,
    );
    expect(
      buildDarkTheme(AppThemePreset.classic).scaffoldBackgroundColor,
      buildDarkTheme().scaffoldBackgroundColor,
    );
  });

  double cardRadius(CardThemeData t) =>
      ((t.shape! as RoundedRectangleBorder).borderRadius as BorderRadius)
          .topLeft
          .x;

  test('부드러움 프리셋은 배경 틴트·둥근 카드·알약 표시를 쓴다', () {
    final ColorScheme scheme = buildLightTheme().colorScheme;
    final ColorScheme darkScheme = buildDarkTheme().colorScheme;
    final ThemeData soft = buildLightTheme(AppThemePreset.soft);
    final ThemeData softDark = buildDarkTheme(AppThemePreset.soft);

    expect(soft.scaffoldBackgroundColor, scheme.surfaceContainerLow);
    expect(softDark.scaffoldBackgroundColor, darkScheme.surfaceContainerLow);
    expect(cardRadius(soft.cardTheme), 28);
    expect(cardRadius(buildLightTheme().cardTheme), 20);
    expect(soft.navigationBarTheme.indicatorShape, isA<StadiumBorder>());
    expect(soft.appBarTheme.backgroundColor, scheme.surfaceContainerLow);
  });

  test('컴팩트 프리셋은 밀도·글자 크기를 조이고 카드를 각지게 한다', () {
    final ThemeData compact = buildLightTheme(AppThemePreset.compact);

    expect(compact.visualDensity, VisualDensity.compact);
    expect(cardRadius(compact.cardTheme), 12);
    expect(compact.appBarTheme.titleTextStyle!.fontSize, 19);
    expect(compact.navigationBarTheme.height, 64);
    expect(
      (compact.navigationBarTheme.labelTextStyle!
              .resolve(const <WidgetState>{})!
              .fontSize ??
          12) <
          12,
      isTrue,
      reason: '내비 라벨 글자가 작아야 한다',
    );
  });

  test('선명 프리셋은 가장 밝은 배경·진한 포인트·진한 제목 글자를 쓴다', () {
    final ThemeData vivid = buildLightTheme(AppThemePreset.vivid);
    final ColorScheme scheme = vivid.colorScheme;

    expect(vivid.scaffoldBackgroundColor, scheme.surfaceContainerLowest);
    expect(vivid.appBarTheme.backgroundColor, scheme.surfaceContainerLowest);
    expect(vivid.appBarTheme.titleTextStyle!.fontWeight, FontWeight.w800);
    expect(vivid.navigationBarTheme.indicatorColor!.a, greaterThan(0.25));
    expect(cardRadius(vivid.cardTheme), 16);
  });

  test('모든 프리셋이 라이트·다크 모두에서 서로 다른 모습을 가진다', () {
    bool hasCardOutline(CardThemeData t) =>
        (t.shape! as RoundedRectangleBorder).side != BorderSide.none;
    for (final Brightness b in Brightness.values) {
      final ThemeData Function(AppThemePreset) build =
          b == Brightness.light ? buildLightTheme : buildDarkTheme;
      final Set<(Color, double, bool)> looks = <(Color, double, bool)>{
        for (final AppThemePreset p in AppThemePreset.values)
          (
            build(p).scaffoldBackgroundColor,
            cardRadius(build(p).cardTheme),
            hasCardOutline(build(p).cardTheme),
          ),
      };
      expect(
        looks.length,
        AppThemePreset.values.length,
        reason: '$b 프리셋들이 서로 달라야 한다',
      );
    }
  });

  bool hasCardOutline(CardThemeData t) =>
      (t.shape! as RoundedRectangleBorder).side != BorderSide.none;

  test('고대비 프리셋은 대비 높은 스킴과 카드 테두리를 쓴다', () {
    final ThemeData hc = buildLightTheme(AppThemePreset.highContrast);
    final ThemeData classic = buildLightTheme();
    final ThemeData hcDark = buildDarkTheme(AppThemePreset.highContrast);

    // 글자도 한 단계 굵아진다(기본 스타일은 fontWeight가 null=w400이다).
    expect(
      hc.textTheme.bodyMedium!.fontWeight!.value,
      greaterThan(
        classic.textTheme.bodyMedium!.fontWeight?.value ??
            FontWeight.w400.value,
      ),
    );
    expect(
      hcDark.textTheme.bodyLarge!.fontWeight!.value,
      greaterThan(
        buildDarkTheme().textTheme.bodyLarge!.fontWeight?.value ??
            FontWeight.w400.value,
      ),
    );

    expect(hasCardOutline(hc.cardTheme), isTrue);
    expect(hasCardOutline(classic.cardTheme), isFalse);
    expect(hc.colorScheme.onSurface, isNot(classic.colorScheme.onSurface));
    expect(hc.dividerTheme.color, hc.colorScheme.outline);
    expect(hc.navigationBarTheme.indicatorColor!.a, greaterThan(0.4));
    expect(hcDark.colorScheme.brightness, Brightness.dark);
    // 대화 상자·바텀시트에도 테두리가 붙는다.
    final ShapeBorder hcDialog =
        hc.dialogTheme.shape ?? const RoundedRectangleBorder();
    expect((hcDialog as RoundedRectangleBorder).side, isNot(BorderSide.none));
    expect(
      hc.dialogTheme.shape,
      isNot(buildLightTheme(AppThemePreset.soft).dialogTheme.shape),
    );
  });

  test('프리셋마다 대화 상자·바텀시트·스낵바·슬라이더·레일이 다르다', () {
    double? sheetRadius(AppThemePreset p) {
      final ShapeBorder? s = buildLightTheme(p).bottomSheetTheme.shape;
      if (s == null) return null;
      return ((s as RoundedRectangleBorder).borderRadius as BorderRadius)
          .topRight
          .x;
    }

    expect(sheetRadius(AppThemePreset.classic), isNull);
    expect(sheetRadius(AppThemePreset.soft), 28);
    expect(sheetRadius(AppThemePreset.compact), 16);
    expect(sheetRadius(AppThemePreset.vivid), 20);

    expect(
      buildLightTheme(AppThemePreset.soft).snackBarTheme.behavior,
      SnackBarBehavior.floating,
    );
    expect(
      buildLightTheme(AppThemePreset.compact).sliderTheme.trackHeight,
      3,
    );
    expect(
      buildLightTheme(AppThemePreset.vivid).sliderTheme.trackHeight,
      4,
    );
    expect(
      buildLightTheme(AppThemePreset.soft).navigationRailTheme.backgroundColor,
      buildLightTheme().colorScheme.surfaceContainerLow,
    );
    expect(
      buildLightTheme(AppThemePreset.classic).dialogTheme.shape,
      isNull,
      reason: '기본 프리셋은 기본 다이얼로그 모양을 유지한다',
    );
  });

  test('저장된 프리셋을 복원하고 범위 밖 인덱스는 기본으로 돌아간다', () async {
    await _initStores(<String, Object>{'themePreset': 99});
    expect(SettingsStore.instance.themePreset, AppThemePreset.classic);

    // 값이 바뀌지 않으면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setThemePreset(AppThemePreset.classic);
    expect(notified, 0, reason: '같은 프리셋은 알림 없음');

    // 저장은 다른 설정 변경 시 함께 이루어진다.
    SettingsStore.instance.setThemeMode(ThemeMode.dark);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('themePreset'), AppThemePreset.classic.index);

    await _initStores(<String, Object>{
      'themePreset': AppThemePreset.classic.index,
      'themeMode': ThemeMode.dark.index,
    });
    expect(SettingsStore.instance.themePreset, AppThemePreset.classic);

    // 저장된 프리셋 인덱스도 정확히 복원된다.
    await _initStores(<String, Object>{
      'themePreset': AppThemePreset.vivid.index,
    });
    expect(SettingsStore.instance.themePreset, AppThemePreset.vivid);
    await _initStores(<String, Object>{
      'themePreset': AppThemePreset.highContrast.index,
    });
    expect(SettingsStore.instance.themePreset, AppThemePreset.highContrast);
    await _initStores(<String, Object>{'themePreset': -1});
    expect(SettingsStore.instance.themePreset, AppThemePreset.classic);
  });

  testWidgets('앱은 선택한 프리셋의 라이트/다크 테마를 쓴다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'themePreset': AppThemePreset.soft.index,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    expect(
      app().theme!.scaffoldBackgroundColor,
      buildLightTheme(AppThemePreset.soft).scaffoldBackgroundColor,
    );
    expect(
      app().darkTheme!.scaffoldBackgroundColor,
      buildDarkTheme(AppThemePreset.soft).scaffoldBackgroundColor,
    );
    expect(app().themeMode, ThemeMode.system);
  });

  test('시드 색을 바꾸면 포인트 색이 바뀌고 기본 시드는 모습을 유지한다', () {
    // 기본 시드(인덱스 0)는 기존 모습 그대로다.
    expect(
      buildLightTheme(AppThemePreset.classic, seedColorAt(0)).colorScheme.primary,
      buildLightTheme().colorScheme.primary,
    );
    expect(
      buildDarkTheme(AppThemePreset.classic, seedColorAt(0)).colorScheme.primary,
      buildDarkTheme().colorScheme.primary,
    );
    // 다른 시드는 모든 프리셋의 포인트 색을 바꾼다.
    for (final AppThemePreset p in AppThemePreset.values) {
      expect(
        buildLightTheme(p, seedColorAt(3)).colorScheme.primary,
        isNot(buildLightTheme(p).colorScheme.primary),
        reason: '$p 라이트',
      );
      expect(
        buildDarkTheme(p, seedColorAt(4)).colorScheme.primary,
        isNot(buildDarkTheme(p).colorScheme.primary),
        reason: '$p 다크',
      );
    }
    // 범위 밖 인덱스도 순환한다.
    expect(seedColorAt(-1), kSeedColors[kSeedColors.length - 1]);
    expect(seedColorAt(99), kSeedColors[99 % kSeedColors.length]);
  });

  test('저장된 강조 색을 복원하고 범위 밖 인덱스는 기본으로 돌아간다', () async {
    await _initStores(<String, Object>{'themeSeed': 99});
    expect(SettingsStore.instance.themeSeed, 0);

    SettingsStore.instance.setThemeSeed(2);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('themeSeed'), 2);

    await _initStores(<String, Object>{'themeSeed': 5});
    expect(SettingsStore.instance.themeSeed, 5);
    await _initStores(<String, Object>{'themeSeed': -1});
    expect(SettingsStore.instance.themeSeed, 0);
  });

  testWidgets('설정 화면에서 강조 색을 고른다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    expect(find.text('강조 색'), findsOneWidget);
    await tester.tap(find.text('강조 색'));
    await tester.pumpAndSettle();

    for (int i = 0; i < kSeedColors.length; i++) {
      expect(find.byKey(Key('theme_seed_swatch_$i')), findsOneWidget);
      expect(find.text(seedColorLabel(i)), findsWidgets);
    }
    await tester.tap(find.byKey(Key('theme_seed_swatch_2')));
    await tester.pumpAndSettle();
    expect(SettingsStore.instance.themeSeed, 2);
  });

  testWidgets('설정 화면에서 테마 스타일을 고른다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    expect(find.text('테마 스타일'), findsOneWidget);
    await tester.tap(find.text('테마 스타일'));
    await tester.pumpAndSettle();

    // 선택 시트에 모든 프리셋이 있고 현재 값에 표시가 붙는다.
    for (final AppThemePreset p in AppThemePreset.values) {
      expect(find.text(themePresetLabel(p)), findsWidgets);
      expect(find.text(themePresetDescription(p)), findsOneWidget);
      expect(find.byKey(Key('theme_preset_preview_${p.name}')), findsOneWidget);
    }
    await tester.tap(find.text(themePresetLabel(AppThemePreset.soft)).last);
    await tester.pumpAndSettle();
    expect(SettingsStore.instance.themePreset, AppThemePreset.soft);
    // 퀵 카드 값도 바뀐 프리셋을 보여준다.
    final Finder card = find.ancestor(
      of: find.text(themePresetLabel(AppThemePreset.soft)),
      matching: find.byType(SettingsQuickChoice),
    );
    expect(card, findsOneWidget);
  });

  test('UI 글자 배율을 저장·복원하고 범위 밖 값은 제한한다', () async {
    await _initStores();
    expect(SettingsStore.instance.uiTextScale, 1);

    SettingsStore.instance.setUiTextScale(1.2);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('uiTextScale'), 1.2);

    await _initStores(<String, Object>{'uiTextScale': 1.3});
    expect(SettingsStore.instance.uiTextScale, 1.3);
    await _initStores(<String, Object>{'uiTextScale': 2.5});
    expect(SettingsStore.instance.uiTextScale, 1.3);
    await _initStores(<String, Object>{'uiTextScale': 0.1});
    expect(SettingsStore.instance.uiTextScale, 0.8);
    await _initStores(<String, Object>{'uiTextScale': -1.0});
    expect(SettingsStore.instance.uiTextScale, 1);
  });

  testWidgets('설정 화면에서 UI 글자 크기를 조절한다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    expect(find.byKey(const Key('ui_text_scale_slider')), findsOneWidget);
    Finder pct(String t) => find.descendant(
      of: find.byKey(const Key('ui_text_scale_slider')),
      matching: find.text(t),
    );
    expect(pct('100%'), findsOneWidget);
    final Slider slider = tester.widget<Slider>(
      find.descendant(
        of: find.byKey(const Key('ui_text_scale_slider')),
        matching: find.byType(Slider),
      ),
    );
    slider.onChanged!(1.25);
    await tester.pump();
    expect(SettingsStore.instance.uiTextScale, 1.25);
    expect(pct('125%'), findsOneWidget);
  });

  testWidgets('앱 전체 글자 배율이 시스템 글자 크기 제한에 곱해진다', (
    WidgetTester tester,
  ) async {
    await _initStores();
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    tester.view.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.view.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    double effectiveScale() => MediaQuery.of(
      tester.element(find.byType(HomeShell)),
    ).textScaler.scale(10) / 10;

    // 기본 배율 1.0이면 기존처럼 시스템 1.3이 1.15로 제한된다.
    expect(effectiveScale(), closeTo(1.15, 0.001));

    // 배율 1.3이면 시스템 1.3이 그대로 적용된다(제한 범위 1.3~1.495).
    SettingsStore.instance.setUiTextScale(1.3);
    await tester.pump();
    expect(effectiveScale(), closeTo(1.3, 0.001));
  });

  test('테마 전환 애니메이션 설정을 저장·복원한다', () async {
    await _initStores();
    expect(SettingsStore.instance.themeAnimation, isFalse);

    SettingsStore.instance.setThemeAnimation(true);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('themeAnimation'), isTrue);

    await _initStores(<String, Object>{'themeAnimation': true});
    expect(SettingsStore.instance.themeAnimation, isTrue);
    await _initStores(<String, Object>{'themeAnimation': false});
    expect(SettingsStore.instance.themeAnimation, isFalse);
  });

  testWidgets('설정 화면에서 테마 전환 애니메이션을 켠다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    expect(find.byKey(const Key('theme_animation_toggle')), findsOneWidget);
    expect(find.text('테마 전환 애니메이션'), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme_animation_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.themeAnimation, isTrue);
  });

  testWidgets('애니메이션이 켜져 있으면 테마 전환 도중 색이 양 끝과 다르다', (
    WidgetTester tester,
  ) async {
    // 라이트로 고정하고 애니메이션을 켠 상태로 시작한다.
    await _initStores(<String, Object>{
      'themeAnimation': true,
      'themeMode': ThemeMode.light.index,
    });
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    Color primary() => Theme.of(
      tester.element(find.byType(HomeShell)),
    ).colorScheme.primary;

    final Color lightPrimary = primary();
    expect(lightPrimary, buildLightTheme().colorScheme.primary);
    final Color darkPrimary = buildDarkTheme().colorScheme.primary;
    expect(lightPrimary, isNot(darkPrimary));

    // 다크로 바꾸면 250ms 애니메이션 도중에는 양 끝 색과 모두 다르다.
    SettingsStore.instance.setThemeMode(ThemeMode.dark);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final Color mid = primary();
    expect(mid, isNot(lightPrimary));
    expect(mid, isNot(darkPrimary));

    // 애니메이션이 끝나면 다크 테마 색과 같다.
    await tester.pump(const Duration(milliseconds: 300));
    expect(primary(), darkPrimary);
  });

  testWidgets('애니메이션이 꺼져 있으면 테마 변경이 즉시 적용된다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'themeAnimation': false,
      'themeMode': ThemeMode.light.index,
    });
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    SettingsStore.instance.setThemeMode(ThemeMode.dark);
    await tester.pump();
    expect(
      Theme.of(tester.element(find.byType(HomeShell))).colorScheme.primary,
      buildDarkTheme().colorScheme.primary,
    );
  });

  test('카드 모서리 둥글기를 저장·복원하고 범위 밖 값은 프리셋 기본값으로 돌아간다', () async {
    await _initStores();
    expect(SettingsStore.instance.cardRadius, -1);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setCardRadius(-1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setCardRadius(10);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('cardRadius'), 10);

    await _initStores(<String, Object>{'cardRadius': 28.0});
    expect(SettingsStore.instance.cardRadius, 28);
    await _initStores(<String, Object>{'cardRadius': 99.0});
    expect(SettingsStore.instance.cardRadius, 28);
    await _initStores(<String, Object>{'cardRadius': -5.0});
    expect(SettingsStore.instance.cardRadius, -1);
    await _initStores(<String, Object>{'cardRadius': 0.0});
    expect(SettingsStore.instance.cardRadius, 0);
  });

  test('직접 지정한 카드 모서리가 카드·대화 상자·바텀시트에 적용되고 테두리는 유지된다', () {
    double shapeRadius(ShapeBorder? s) =>
        ((s! as RoundedRectangleBorder).borderRadius as BorderRadius).topLeft.x;

    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData t = buildLightTheme(p, kSeed, 8);
      final ThemeData td = buildDarkTheme(p, kSeed, 8);
      expect(shapeRadius(t.cardTheme.shape), 8, reason: '$p 라이트 카드');
      expect(shapeRadius(td.cardTheme.shape), 8, reason: '$p 다크 카드');
      expect(shapeRadius(t.dialogTheme.shape), 8, reason: '$p 대화 상자');
      expect(shapeRadius(t.bottomSheetTheme.shape), 8, reason: '$p 바텀시트');
      // 고대비 프리셋의 테두리 선은 유지된다.
      if (p == AppThemePreset.highContrast) {
        expect(
          (t.cardTheme.shape! as RoundedRectangleBorder).side,
          isNot(BorderSide.none),
        );
      }
      // null이나 음수면 프리셋 기본 모서리를 그대로 쓴다.
      expect(
        cardRadius(buildLightTheme(p, kSeed, null).cardTheme),
        presetCardRadius(p),
        reason: '$p null',
      );
      expect(
        cardRadius(buildDarkTheme(p, kSeed, -1).cardTheme),
        presetCardRadius(p),
        reason: '$p 음수',
      );
    }
    // 프리셋 기본 카드 모서리와 presetCardRadius()가 일치한다.
    for (final AppThemePreset p in AppThemePreset.values) {
      expect(cardRadius(buildLightTheme(p).cardTheme), presetCardRadius(p));
      expect(cardRadius(buildDarkTheme(p).cardTheme), presetCardRadius(p));
    }
  });

  testWidgets('앱은 직접 지정한 카드 모서리를 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{'cardRadius': 8.0});
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    double shapeRadius(ShapeBorder? s) =>
        ((s! as RoundedRectangleBorder).borderRadius as BorderRadius).topLeft.x;
    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    expect(shapeRadius(app().theme!.cardTheme.shape), 8);
    expect(shapeRadius(app().darkTheme!.cardTheme.shape), 8);
    expect(shapeRadius(app().theme!.dialogTheme.shape), 8);
    expect(shapeRadius(app().theme!.bottomSheetTheme.shape), 8);
  });

  testWidgets('설정 화면에서 카드 모서리 프리셋 기본값을 끄고 둥글기를 조절한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'themePreset': AppThemePreset.soft.index,
    });
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    Slider slider() => tester.widget<Slider>(
      find.descendant(
        of: find.byKey(const Key('card_radius_slider')),
        matching: find.byType(Slider),
      ),
    );
    Finder sliderText(String t) => find.descendant(
      of: find.byKey(const Key('card_radius_slider')),
      matching: find.text(t),
    );

    // 기본은 프리셋 기본값(켜짐), 슬라이더는 비활성화된다.
    expect(find.byKey(const Key('card_radius_preset_toggle')), findsOneWidget);
    expect(sliderText('프리셋 기본'), findsOneWidget);
    expect(slider().onChanged, isNull);

    // 끄면 현재 프리셋(부드러움=28)의 기본 모서리가 들어가고 슬라이더가 활성화된다.
    await tester.tap(find.byKey(const Key('card_radius_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.cardRadius, 28);
    expect(slider().onChanged, isNotNull);
    expect(sliderText('28'), findsOneWidget);

    slider().onChanged!(6);
    await tester.pump();
    expect(SettingsStore.instance.cardRadius, 6);
    expect(sliderText('6'), findsOneWidget);

    // 다시 켜면 프리셋 기본값(-1)으로 돌아간다.
    await tester.tap(find.byKey(const Key('card_radius_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.cardRadius, -1);
    expect(sliderText('프리셋 기본'), findsOneWidget);
    expect(slider().onChanged, isNull);
  });

  test('다크 모드 완전한 검정 설정을 저장·복원한다', () async {
    await _initStores();
    expect(SettingsStore.instance.darkAmoled, isFalse);

    SettingsStore.instance.setDarkAmoled(true);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('darkAmoled'), isTrue);

    await _initStores(<String, Object>{'darkAmoled': true});
    expect(SettingsStore.instance.darkAmoled, isTrue);
    await _initStores(<String, Object>{'darkAmoled': false});
    expect(SettingsStore.instance.darkAmoled, isFalse);
  });

  test('amoledDarkTheme는 다크 테마의 배경 계열만 검정으로 바꾼다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildDarkTheme(p);
      final ThemeData d = amoledDarkTheme(base);
      expect(d.scaffoldBackgroundColor, Colors.black, reason: '$p 스캐폴드');
      expect(d.appBarTheme.backgroundColor, Colors.black, reason: '$p 앱바');
      expect(d.navigationBarTheme.backgroundColor, Colors.black, reason: '$p 내비바');
      expect(
        d.navigationRailTheme.backgroundColor,
        Colors.black,
        reason: '$p 레일',
      );
      // 카드 색은 원래 표면 기반 색을 유지한다.
      expect(d.cardTheme.color, base.cardTheme.color, reason: '$p 카드 색 유지');
      // 라이트 테마는 검정이 아니다.
      expect(buildLightTheme(p).scaffoldBackgroundColor, isNot(Colors.black));
    }
  });

  testWidgets('앱은 다크 모드 완전한 검정을 다크 테마에만 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'darkAmoled': true,
      'themeMode': ThemeMode.dark.index,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    expect(app().darkTheme!.scaffoldBackgroundColor, Colors.black);
    expect(app().theme!.scaffoldBackgroundColor, isNot(Colors.black));
    // 실제 적용된 테마(다크 모드)도 검정이다.
    expect(
      Theme.of(tester.element(find.byType(HomeShell))).scaffoldBackgroundColor,
      Colors.black,
    );
  });

  testWidgets('설정 화면에서 다크 모드 완전한 검정을 켠다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    expect(find.byKey(const Key('dark_amoled_toggle')), findsOneWidget);
    expect(find.text('다크 모드 완전한 검정'), findsOneWidget);
    await tester.tap(find.byKey(const Key('dark_amoled_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.darkAmoled, isTrue);
  });

  test('강조 색 채도 설정을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.seedSaturation, 1);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setSeedSaturation(1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setSeedSaturation(1.2);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('seedSaturation'), 1.2);

    await _initStores(<String, Object>{'seedSaturation': 0.1});
    expect(SettingsStore.instance.seedSaturation, 0.4);
    await _initStores(<String, Object>{'seedSaturation': 99.0});
    expect(SettingsStore.instance.seedSaturation, 1.6);
    await _initStores(<String, Object>{'seedSaturation': 0.8});
    expect(SettingsStore.instance.seedSaturation, 0.8);
  });

  test('scaleSeedSaturation은 채도만 바꾸고 색조는 유지한다', () {
    const Color seed = Color(0xFF3D6BFF);
    // 1.0이면 원래 색 그대로다.
    expect(scaleSeedSaturation(seed, 1), seed);
    // 0이면 무채색, 2배 이상은 1로 클램프된다.
    expect(HSLColor.fromColor(scaleSeedSaturation(seed, 0)).saturation, 0);
    expect(HSLColor.fromColor(scaleSeedSaturation(seed, 2)).saturation, 1);
    // 색조·명도는 유지된다.
    final HSLColor base = HSLColor.fromColor(seed);
    final HSLColor half = HSLColor.fromColor(scaleSeedSaturation(seed, 0.5));
    expect(half.hue, moreOrLessEquals(base.hue, epsilon: 0.5));
    // RGB 양자화 때문에 명도는 소폭만 달라진다.
    expect(half.lightness, moreOrLessEquals(base.lightness, epsilon: 0.01));
    expect(half.saturation, moreOrLessEquals(base.saturation * 0.5, epsilon: 0.01));
  });

  test('내비게이션 인디케이터 모양 설정을 저장·복원한다', () async {
    await _initStores();
    expect(SettingsStore.instance.navIndicatorShape, NavIndicatorShape.pill);

    SettingsStore.instance.setNavIndicatorShape(NavIndicatorShape.square);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('navIndicator'), NavIndicatorShape.square.index);

    await _initStores(<String, Object>{'navIndicator': 1});
    expect(SettingsStore.instance.navIndicatorShape, NavIndicatorShape.rounded);
    await _initStores(<String, Object>{'navIndicator': 99});
    expect(SettingsStore.instance.navIndicatorShape, NavIndicatorShape.pill);
    await _initStores(<String, Object>{'navIndicator': -1});
    expect(SettingsStore.instance.navIndicatorShape, NavIndicatorShape.pill);
  });

  test('withNavIndicatorShape은 내비바·레일 인디케이터만 바꾼다', () {
    double radiusOf(ShapeBorder? s) =>
        ((s! as RoundedRectangleBorder).borderRadius as BorderRadius).topLeft.x;

    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildDarkTheme(p);
      final ThemeData sq = withNavIndicatorShape(base, NavIndicatorShape.square);
      expect(sq.navigationBarTheme.indicatorShape, isA<RoundedRectangleBorder>());
      expect(radiusOf(sq.navigationBarTheme.indicatorShape), 0);
      expect(radiusOf(sq.navigationRailTheme.indicatorShape), 0);
      expect(sq.cardTheme.color, base.cardTheme.color);
      expect(sq.scaffoldBackgroundColor, base.scaffoldBackgroundColor);
      final ThemeData pill = withNavIndicatorShape(base, NavIndicatorShape.pill);
      expect(pill.navigationBarTheme.indicatorShape, isA<StadiumBorder>());
      final ThemeData rounded = withNavIndicatorShape(
        base,
        NavIndicatorShape.rounded,
      );
      expect(
        rounded.navigationBarTheme.indicatorShape,
        isA<RoundedRectangleBorder>(),
      );
      expect(radiusOf(rounded.navigationBarTheme.indicatorShape), 12);
    }
  });

  testWidgets('앱은 채도와 인디케이터 모양을 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'seedSaturation': 0.5,
      'navIndicator': NavIndicatorShape.square.index,
      'themeMode': ThemeMode.dark.index,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    final Color baseSeed = seedColorAt(SettingsStore.instance.themeSeed);
    final Color expectedSeed = scaleSeedSaturation(baseSeed, 0.5);
    expect(app().theme!.colorScheme.primary, ColorScheme.fromSeed(
      seedColor: expectedSeed,
      brightness: Brightness.light,
    ).primary);
    expect(app().darkTheme!.colorScheme.primary, ColorScheme.fromSeed(
      seedColor: expectedSeed,
      brightness: Brightness.dark,
    ).primary);
    expect(
      app().theme!.navigationBarTheme.indicatorShape,
      isA<RoundedRectangleBorder>(),
    );
    expect(
      ((app().theme!.navigationBarTheme.indicatorShape!
              as RoundedRectangleBorder)
          .borderRadius as BorderRadius)
          .topLeft
          .x,
      0,
    );
    expect(
      app().darkTheme!.navigationRailTheme.indicatorShape,
      isA<RoundedRectangleBorder>(),
    );
  });

  testWidgets('설정 화면에서 강조 색 채도와 내비게이션 표시 모양을 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    // 채도 슬라이더로 값을 바꾼다.
    expect(find.byKey(const Key('seed_saturation_slider')), findsOneWidget);
    SettingsSliderRow slider() =>
        tester.widget(find.byKey(const Key('seed_saturation_slider')));
    expect(slider().value, 1);
    slider().onChanged!(0.8);
    await tester.pump();
    expect(SettingsStore.instance.seedSaturation, 0.8);

    // 내비게이션 표시 모양 선택 시트를 연다.
    expect(find.byKey(const Key('nav_indicator_choice')), findsOneWidget);
    expect(find.text('내비게이션 표시 모양'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav_indicator_choice')));
    await tester.pumpAndSettle();
    expect(find.text('알약'), findsWidgets);
    await tester.tap(find.text('사각형').last);
    await tester.pumpAndSettle();
    expect(SettingsStore.instance.navIndicatorShape, NavIndicatorShape.square);
  });

  test('카드 그림자를 저장·복원하고 범위 밖 값은 프리셋 기본값으로 돌아간다', () async {
    await _initStores();
    expect(SettingsStore.instance.cardElevation, -1);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setCardElevation(-1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setCardElevation(5);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('cardElevation'), 5);

    await _initStores(<String, Object>{'cardElevation': 3.0});
    expect(SettingsStore.instance.cardElevation, 3);
    await _initStores(<String, Object>{'cardElevation': 99.0});
    expect(SettingsStore.instance.cardElevation, 8);
    await _initStores(<String, Object>{'cardElevation': -5.0});
    expect(SettingsStore.instance.cardElevation, -1);
    await _initStores(<String, Object>{'cardElevation': 0.0});
    expect(SettingsStore.instance.cardElevation, 0);
  });

  test('직접 지정한 카드 그림자가 카드·대화 상자에 적용되고 모양은 유지된다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData t = buildLightTheme(p, kSeed, null, 6);
      final ThemeData td = buildDarkTheme(p, kSeed, null, 6);
      expect(t.cardTheme.elevation, 6, reason: '$p 라이트 카드');
      expect(td.cardTheme.elevation, 6, reason: '$p 다크 카드');
      expect(t.dialogTheme.elevation, 6, reason: '$p 라이트 대화 상자');
      expect(td.dialogTheme.elevation, 6, reason: '$p 다크 대화 상자');
      // 모양·테두리 선은 그대로다.
      expect(
        cardRadius(t.cardTheme),
        cardRadius(buildLightTheme(p).cardTheme),
        reason: '$p 카드 모양 유지',
      );
      // null이나 음수면 프리셋 기본 그림자를 그대로 쓴다.
      expect(
        buildLightTheme(p, kSeed, null, null).cardTheme.elevation,
        presetCardElevation(p),
        reason: '$p null',
      );
      expect(
        buildDarkTheme(p, kSeed, null, -1).cardTheme.elevation,
        presetCardElevation(p),
        reason: '$p 음수',
      );
    }
    // 프리셋 기본 카드 그림자와 presetCardElevation()가 일치한다.
    for (final AppThemePreset p in AppThemePreset.values) {
      expect(buildLightTheme(p).cardTheme.elevation, presetCardElevation(p));
      expect(buildDarkTheme(p).cardTheme.elevation, presetCardElevation(p));
    }
  });

  testWidgets('앱은 직접 지정한 카드 그림자를 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{'cardElevation': 5.0});
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    expect(app().theme!.cardTheme.elevation, 5);
    expect(app().darkTheme!.cardTheme.elevation, 5);
    expect(app().theme!.dialogTheme.elevation, 5);
    expect(app().darkTheme!.dialogTheme.elevation, 5);
  });

  testWidgets('설정 화면에서 카드 그림자 프리셋 기본값을 끄고 크기를 조절한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'themePreset': AppThemePreset.soft.index,
    });
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    Slider slider() => tester.widget<Slider>(
      find.descendant(
        of: find.byKey(const Key('card_elevation_slider')),
        matching: find.byType(Slider),
      ),
    );
    Finder sliderText(String t) => find.descendant(
      of: find.byKey(const Key('card_elevation_slider')),
      matching: find.text(t),
    );

    // 기본은 프리셋 기본값(켜짐), 슬라이더는 비활성화된다.
    expect(find.byKey(const Key('card_elevation_preset_toggle')), findsOneWidget);
    expect(sliderText('프리셋 기본'), findsOneWidget);
    expect(slider().onChanged, isNull);

    // 끄면 현재 프리셋(부드러움=2)의 기본 그림자가 들어가고 슬라이더가 활성화된다.
    await tester.tap(find.byKey(const Key('card_elevation_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.cardElevation, 2);
    expect(slider().onChanged, isNotNull);
    expect(sliderText('2'), findsOneWidget);

    slider().onChanged!(6);
    await tester.pump();
    expect(SettingsStore.instance.cardElevation, 6);
    expect(sliderText('6'), findsOneWidget);

    // 다시 켜면 프리셋 기본값(-1)으로 돌아간다.
    await tester.tap(find.byKey(const Key('card_elevation_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.cardElevation, -1);
    expect(sliderText('프리셋 기본'), findsOneWidget);
    expect(slider().onChanged, isNull);
  });

  test('배경 틴트·라벨 표시·리플 설정을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.bgTint, 0);
    expect(SettingsStore.instance.navLabelBehavior, NavLabelBehavior.always);
    expect(SettingsStore.instance.ripple, isTrue);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setBgTint(0);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setBgTint(0.08);
    SettingsStore.instance.setNavLabelBehavior(NavLabelBehavior.never);
    SettingsStore.instance.setRipple(false);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('bgTint'), 0.08);
    expect(prefs.getInt('navLabel'), NavLabelBehavior.never.index);
    expect(prefs.getBool('ripple'), isFalse);

    await _initStores(<String, Object>{'bgTint': 0.05});
    expect(SettingsStore.instance.bgTint, 0.05);
    await _initStores(<String, Object>{'bgTint': 99.0});
    expect(SettingsStore.instance.bgTint, 0.12);
    await _initStores(<String, Object>{'bgTint': -1.0});
    expect(SettingsStore.instance.bgTint, 0);
    await _initStores(<String, Object>{'navLabel': 1});
    expect(SettingsStore.instance.navLabelBehavior, NavLabelBehavior.selected);
    await _initStores(<String, Object>{'navLabel': 99});
    expect(SettingsStore.instance.navLabelBehavior, NavLabelBehavior.always);
    await _initStores(<String, Object>{'ripple': false});
    expect(SettingsStore.instance.ripple, isFalse);
    await _initStores(<String, Object>{'ripple': true});
    expect(SettingsStore.instance.ripple, isTrue);
  });

  test('withBackgroundTint는 배경 계열만 시드 색으로 물들이고 0이면 변화 없다', () {
    const Color seed = Color(0xFF3D6BFF);
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      final ThemeData darkBase = buildDarkTheme(p);

      // 0이면 테마를 그대로 쓴다(현재 모습 유지).
      expect(withBackgroundTint(base, seed, 0).scaffoldBackgroundColor,
          base.scaffoldBackgroundColor);

      final ThemeData tinted = withBackgroundTint(base, seed, 0.1);
      final ThemeData tintedDark = withBackgroundTint(darkBase, seed, 0.1);
      Color blend(Color c) => Color.alphaBlend(seed.withValues(alpha: 0.1), c);
      expect(tinted.scaffoldBackgroundColor, blend(base.scaffoldBackgroundColor),
          reason: '$p 라이트 스캐폴드');
      expect(
        tinted.appBarTheme.backgroundColor,
        blend(base.appBarTheme.backgroundColor!),
        reason: '$p 앱바',
      );
      expect(
        tinted.navigationBarTheme.backgroundColor,
        blend(base.navigationBarTheme.backgroundColor!),
        reason: '$p 내비바',
      );
      // 레일 배경은 프리셋에 따라 null일 수 있다(null이면 그대로 null).
      if (base.navigationRailTheme.backgroundColor == null) {
        expect(tinted.navigationRailTheme.backgroundColor, isNull,
            reason: '$p 레일');
      } else {
        expect(
          tinted.navigationRailTheme.backgroundColor,
          blend(base.navigationRailTheme.backgroundColor!),
          reason: '$p 레일',
        );
      }
      expect(tintedDark.scaffoldBackgroundColor,
          blend(darkBase.scaffoldBackgroundColor), reason: '$p 다크 스캐폴드');
      // 카드 색·강조 색은 그대로다.
      expect(tinted.cardTheme.color, base.cardTheme.color, reason: '$p 카드 색 유지');
      expect(tinted.colorScheme.primary, base.colorScheme.primary,
          reason: '$p 강조 색 유지');
    }
  });

  test('withNavLabelBehavior는 탭 바 라벨만 바꾸고 기본(항상)은 레일을 건드리지 않는다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      final ThemeData always = withNavLabelBehavior(base, NavLabelBehavior.always);
      expect(
        always.navigationBarTheme.labelBehavior,
        NavigationDestinationLabelBehavior.alwaysShow,
      );
      // '항상'일 때 레일 labelType은 원래(null)를 유지한다.
      expect(always.navigationRailTheme.labelType, base.navigationRailTheme.labelType);

      final ThemeData selected =
          withNavLabelBehavior(base, NavLabelBehavior.selected);
      expect(
        selected.navigationBarTheme.labelBehavior,
        NavigationDestinationLabelBehavior.onlyShowSelected,
      );
      expect(selected.navigationRailTheme.labelType, NavigationRailLabelType.selected);

      final ThemeData never = withNavLabelBehavior(base, NavLabelBehavior.never);
      expect(
        never.navigationBarTheme.labelBehavior,
        NavigationDestinationLabelBehavior.alwaysHide,
      );
      expect(never.navigationRailTheme.labelType, NavigationRailLabelType.none);
      // 배경·카드 색은 그대로다.
      expect(never.scaffoldBackgroundColor, base.scaffoldBackgroundColor);
      expect(never.cardTheme.color, base.cardTheme.color);
    }
  });

  test('withRipple은 꺼질 때만 스플래시 팩토리를 바꾼다', () {
    final ThemeData base = buildLightTheme();
    // 켜짐(기본)은 테마를 그대로 쓴다.
    expect(withRipple(base, true).splashFactory, base.splashFactory);
    expect(withRipple(base, false).splashFactory, NoSplash.splashFactory);
  });

  testWidgets('앱은 배경 틴트·라벨 표시·리플 설정을 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'bgTint': 0.1,
      'navLabel': NavLabelBehavior.never.index,
      'ripple': false,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    final Color seed = scaleSeedSaturation(
      seedColorAt(SettingsStore.instance.themeSeed),
      SettingsStore.instance.seedSaturation,
    );
    final ThemeData baseLight = buildLightTheme();
    final ThemeData baseDark = buildDarkTheme();
    Color blend(Color c) => Color.alphaBlend(seed.withValues(alpha: 0.1), c);
    expect(app().theme!.scaffoldBackgroundColor, blend(baseLight.scaffoldBackgroundColor));
    expect(
      app().darkTheme!.scaffoldBackgroundColor,
      blend(baseDark.scaffoldBackgroundColor),
    );
    expect(
      app().theme!.navigationBarTheme.labelBehavior,
      NavigationDestinationLabelBehavior.alwaysHide,
    );
    expect(
      app().darkTheme!.navigationRailTheme.labelType,
      NavigationRailLabelType.none,
    );
    expect(app().theme!.splashFactory, NoSplash.splashFactory);
    expect(app().darkTheme!.splashFactory, NoSplash.splashFactory);
  });

  testWidgets('설정 화면에서 배경 틴트·라벨 표시·리플을 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    // 배경 틴트 슬라이더로 값을 바꾼다.
    expect(find.byKey(const Key('bg_tint_slider')), findsOneWidget);
    SettingsSliderRow tint() =>
        tester.widget(find.byKey(const Key('bg_tint_slider')));
    expect(tint().value, 0);
    tint().onChanged!(0.08);
    await tester.pump();
    expect(SettingsStore.instance.bgTint, 0.08);
    expect(
      find.descendant(
        of: find.byKey(const Key('bg_tint_slider')),
        matching: find.text('8%'),
      ),
      findsOneWidget,
    );

    // 라벨 표시 선택 시트를 연다.
    expect(find.byKey(const Key('nav_label_choice')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav_label_choice')));
    await tester.pumpAndSettle();
    expect(find.text('선택한 항목만'), findsWidgets);
    await tester.tap(find.text('숨김').last);
    await tester.pumpAndSettle();
    expect(SettingsStore.instance.navLabelBehavior, NavLabelBehavior.never);

    // 리플 토글을 끈다.
    expect(find.byKey(const Key('ripple_toggle')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ripple_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.ripple, isFalse);
  });

  test('명도·아이콘 크기·밀도 설정을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.seedLightness, 1);
    expect(SettingsStore.instance.iconScale, 1);
    expect(SettingsStore.instance.density, 0);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setDensity(0);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setSeedLightness(0.8);
    SettingsStore.instance.setIconScale(1.2);
    SettingsStore.instance.setDensity(-1.5);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('seedLightness'), 0.8);
    expect(prefs.getDouble('iconScale'), 1.2);
    expect(prefs.getDouble('density'), -1.5);

    await _initStores(<String, Object>{'seedLightness': 0.7});
    expect(SettingsStore.instance.seedLightness, 0.7);
    await _initStores(<String, Object>{'seedLightness': 99.0});
    expect(SettingsStore.instance.seedLightness, 1.3);
    await _initStores(<String, Object>{'seedLightness': 0.1});
    expect(SettingsStore.instance.seedLightness, 0.7);
    await _initStores(<String, Object>{'iconScale': 5.0});
    expect(SettingsStore.instance.iconScale, 1.3);
    await _initStores(<String, Object>{'iconScale': 0.1});
    expect(SettingsStore.instance.iconScale, 0.8);
    await _initStores(<String, Object>{'density': 9.0});
    expect(SettingsStore.instance.density, 2);
    await _initStores(<String, Object>{'density': -9.0});
    expect(SettingsStore.instance.density, -2);
  });

  test('scaleSeedLightness는 명도만 배율로 바꾸고 1.0이면 원래 색 그대로다', () {
    const Color seed = Color(0xFF6750A4);
    expect(scaleSeedLightness(seed, 1), seed);
    final HSLColor hsl = HSLColor.fromColor(seed);
    final HSLColor half = HSLColor.fromColor(scaleSeedLightness(seed, 0.5));
    expect(half.lightness, closeTo(hsl.lightness * 0.5, 1e-9));
    // 색조·채도는 8비트 RGB 왕복 오차 안에서만 달라진다.
    expect(half.hue, closeTo(hsl.hue, 2.0));
    expect(half.saturation, closeTo(hsl.saturation, 0.01));
    // 아주 큰 배수는 명도 1.0으로 잘려 흰색이 된다.
    expect(HSLColor.fromColor(scaleSeedLightness(seed, 2)).lightness,
        closeTo(hsl.lightness * 2, 1e-9));
    expect(scaleSeedLightness(seed, 99), const Color(0xFFFFFFFF));
  });

  test('withIconScale은 1.0이면 테마 그대로, 배율을 아이콘 크기에 반영한다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      expect(withIconScale(base, 1), base);
      final ThemeData scaled = withIconScale(base, 1.2);
      expect(scaled.iconTheme.size, (base.iconTheme.size ?? 24) * 1.2);
      expect(
        scaled.primaryIconTheme.size,
        (base.primaryIconTheme.size ?? 24) * 1.2,
      );
      // 색·배경은 그대로다.
      expect(scaled.scaffoldBackgroundColor, base.scaffoldBackgroundColor);
      expect(scaled.colorScheme.primary, base.colorScheme.primary);
    }
  });

  test('withDensity는 0이면 테마 그대로, 값을 수평·수직 밀도에 반영한다', () {
    final ThemeData base = buildLightTheme();
    expect(withDensity(base, 0), base);
    final ThemeData dense = withDensity(base, -2);
    expect(dense.visualDensity.horizontal, -2);
    expect(dense.visualDensity.vertical, -2);
    expect(withDensity(base, 1.5).visualDensity.horizontal, 1.5);
    expect(withDensity(base, 1.5).visualDensity.vertical, 1.5);
    expect(dense.scaffoldBackgroundColor, base.scaffoldBackgroundColor);
  });

  testWidgets('앱은 명도·아이콘 크기·밀도 설정을 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'seedLightness': 0.8,
      'iconScale': 1.2,
      'density': -1.5,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    final Color expectedSeed = scaleSeedLightness(
      scaleSeedSaturation(
        seedColorAt(SettingsStore.instance.themeSeed),
        SettingsStore.instance.seedSaturation,
      ),
      0.8,
    );
    final ThemeData baseLight = buildLightTheme(
      SettingsStore.instance.themePreset,
      expectedSeed,
    );
    final ThemeData baseDark = buildDarkTheme(
      SettingsStore.instance.themePreset,
      expectedSeed,
    );
    expect(app().theme!.colorScheme.primary, baseLight.colorScheme.primary);
    expect(app().darkTheme!.colorScheme.primary, baseDark.colorScheme.primary);
    expect(
      app().theme!.iconTheme.size,
      (baseLight.iconTheme.size ?? 24) * 1.2,
    );
    expect(
      app().darkTheme!.primaryIconTheme.size,
      (baseDark.primaryIconTheme.size ?? 24) * 1.2,
    );
    expect(app().theme!.visualDensity.horizontal, -1.5);
    expect(app().darkTheme!.visualDensity.vertical, -1.5);
  });

  testWidgets('설정 화면에서 강조 색 밝기·아이콘 크기·밀도를 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    // 강조 색 밝기 슬라이더.
    expect(find.byKey(const Key('seed_lightness_slider')), findsOneWidget);
    SettingsSliderRow light() =>
        tester.widget(find.byKey(const Key('seed_lightness_slider')));
    expect(light().value, 1);
    light().onChanged!(0.8);
    await tester.pump();
    expect(SettingsStore.instance.seedLightness, 0.8);
    expect(
      find.descendant(
        of: find.byKey(const Key('seed_lightness_slider')),
        matching: find.text('80%'),
      ),
      findsOneWidget,
    );

    // 아이콘 크기 슬라이더.
    expect(find.byKey(const Key('icon_scale_slider')), findsOneWidget);
    SettingsSliderRow icons() =>
        tester.widget(find.byKey(const Key('icon_scale_slider')));
    icons().onChanged!(1.2);
    await tester.pump();
    expect(SettingsStore.instance.iconScale, 1.2);

    // 밀도 슬라이더.
    expect(find.byKey(const Key('density_slider')), findsOneWidget);
    SettingsSliderRow density() =>
        tester.widget(find.byKey(const Key('density_slider')));
    expect(density().value, 0);
    density().onChanged!(-1.5);
    await tester.pump();
    expect(SettingsStore.instance.density, -1.5);
    expect(
      find.descendant(
        of: find.byKey(const Key('density_slider')),
        matching: find.text('-1.5'),
      ),
      findsOneWidget,
    );
  });

  test('내비 바 높이·버튼 모서리·구분선 설정을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.navBarHeight, -1);
    expect(SettingsStore.instance.buttonRadius, -1);
    expect(SettingsStore.instance.showDividers, isTrue);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setNavBarHeight(-1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setNavBarHeight(72);
    SettingsStore.instance.setButtonRadius(12);
    SettingsStore.instance.setShowDividers(false);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('navBarHeight'), 72);
    expect(prefs.getDouble('buttonRadius'), 12);
    expect(prefs.getBool('showDividers'), isFalse);

    await _initStores(<String, Object>{'navBarHeight': 70.0});
    expect(SettingsStore.instance.navBarHeight, 70);
    await _initStores(<String, Object>{'navBarHeight': 999.0});
    expect(SettingsStore.instance.navBarHeight, 96);
    await _initStores(<String, Object>{'navBarHeight': 1.0});
    expect(SettingsStore.instance.navBarHeight, 56);
    await _initStores(<String, Object>{'navBarHeight': -5.0});
    expect(SettingsStore.instance.navBarHeight, -1);
    await _initStores(<String, Object>{'buttonRadius': 10.0});
    expect(SettingsStore.instance.buttonRadius, 10);
    await _initStores(<String, Object>{'buttonRadius': 99.0});
    expect(SettingsStore.instance.buttonRadius, 28);
    await _initStores(<String, Object>{'buttonRadius': -3.0});
    expect(SettingsStore.instance.buttonRadius, -1);
    await _initStores(<String, Object>{'showDividers': false});
    expect(SettingsStore.instance.showDividers, isFalse);
  });

  test('withNavBarHeight·withButtonRadius·withDividers는 기본값이면 테마 그대로다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      // 음수(-1)는 프리셋 기본값을 그대로 쓴다.
      expect(withNavBarHeight(base, -1), base);
      expect(withButtonRadius(base, -1), base);
      expect(withDividers(base, true), base);

      final ThemeData taller = withNavBarHeight(base, 72);
      expect(taller.navigationBarTheme.height, 72);
      expect(taller.scaffoldBackgroundColor, base.scaffoldBackgroundColor);

      final ThemeData btn = withButtonRadius(base, 12);
      ShapeBorder? shapeOf(ButtonStyle? s) =>
          s?.shape?.resolve(<WidgetState>{});
      final ShapeBorder? filled = shapeOf(btn.filledButtonTheme.style);
      expect(filled, isA<RoundedRectangleBorder>());
      expect(
        (filled as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(12),
      );
      final ShapeBorder? outlined = shapeOf(btn.outlinedButtonTheme.style);
      expect(outlined, isA<RoundedRectangleBorder>());
      expect(
        (outlined as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(12),
      );
      // 외곽선 버튼의 기본 테두리 색(강조 색)은 유지한다.
      expect(outlined.side, BorderSide(color: base.colorScheme.primary));
      final ShapeBorder? text = shapeOf(btn.textButtonTheme.style);
      expect(
        (text as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(12),
      );
      // 배경·강조 색은 그대로다.
      expect(btn.scaffoldBackgroundColor, base.scaffoldBackgroundColor);
      expect(btn.colorScheme.primary, base.colorScheme.primary);

      final ThemeData noDiv = withDividers(base, false);
      expect(noDiv.dividerColor, Colors.transparent);
      expect(noDiv.dividerTheme.color, Colors.transparent);
      expect(noDiv.scaffoldBackgroundColor, base.scaffoldBackgroundColor);
    }
  });

  test('presetNavBarHeight는 컴팩트만 64, 나머지 프리셋은 Material 기본 80이다', () {
    expect(presetNavBarHeight(AppThemePreset.compact), 64);
    for (final AppThemePreset p in AppThemePreset.values) {
      if (p == AppThemePreset.compact) continue;
      expect(presetNavBarHeight(p), 80);
    }
  });

  testWidgets('앱은 내비 바 높이·버튼 모서리·구분선 설정을 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'navBarHeight': 72.0,
      'buttonRadius': 12.0,
      'showDividers': false,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    expect(app().theme!.navigationBarTheme.height, 72);
    expect(app().darkTheme!.navigationBarTheme.height, 72);
    ShapeBorder? shapeOf(ButtonStyle? s) =>
        s?.shape?.resolve(<WidgetState>{});
    final ShapeBorder? filled =
        shapeOf(app().theme!.filledButtonTheme.style);
    expect(
      (filled as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(12),
    );
    expect(
      (shapeOf(app().darkTheme!.elevatedButtonTheme.style)
              as RoundedRectangleBorder)
          .borderRadius,
      BorderRadius.circular(12),
    );
    expect(app().theme!.dividerColor, Colors.transparent);
    expect(app().darkTheme!.dividerTheme.color, Colors.transparent);
  });

  testWidgets('설정 화면에서 내비 바 높이·버튼 모서리·구분선을 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    // 프리셋 기본 토글을 껐다가 켠다.
    expect(find.byKey(const Key('nav_height_preset_toggle')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav_height_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.navBarHeight, presetNavBarHeight(AppThemePreset.classic));
    expect(find.byKey(const Key('nav_height_slider')), findsOneWidget);
    SettingsSliderRow navH() =>
        tester.widget(find.byKey(const Key('nav_height_slider')));
    navH().onChanged!(72);
    await tester.pump();
    expect(SettingsStore.instance.navBarHeight, 72);
    expect(
      find.descendant(
        of: find.byKey(const Key('nav_height_slider')),
        matching: find.text('72dp'),
      ),
      findsOneWidget,
    );

    // 버튼 모서리: 기본 토글을 끄고 슬라이더로 바꾼다.
    await tester.tap(find.byKey(const Key('button_radius_default_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.buttonRadius, defaultButtonRadius);
    SettingsSliderRow btnR() =>
        tester.widget(find.byKey(const Key('button_radius_slider')));
    btnR().onChanged!(12);
    await tester.pump();
    expect(SettingsStore.instance.buttonRadius, 12);

    // 구분선 토글을 끈다.
    expect(find.byKey(const Key('dividers_toggle')), findsOneWidget);
    await tester.tap(find.byKey(const Key('dividers_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.showDividers, isFalse);
  });

  test('앱바 높이·앱바 제목 크기·카드 테두리 설정을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.appBarHeight, -1);
    expect(SettingsStore.instance.appBarTitleSize, -1);
    expect(SettingsStore.instance.cardBorder, isFalse);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setAppBarHeight(-1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setAppBarHeight(72);
    SettingsStore.instance.setAppBarTitleSize(26);
    SettingsStore.instance.setCardBorder(true);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('appBarHeight'), 72);
    expect(prefs.getDouble('appBarTitleSize'), 26);
    expect(prefs.getBool('cardBorder'), isTrue);

    await _initStores(<String, Object>{'appBarHeight': 64.0});
    expect(SettingsStore.instance.appBarHeight, 64);
    await _initStores(<String, Object>{'appBarHeight': 999.0});
    expect(SettingsStore.instance.appBarHeight, 96);
    await _initStores(<String, Object>{'appBarHeight': 10.0});
    expect(SettingsStore.instance.appBarHeight, 48);
    await _initStores(<String, Object>{'appBarHeight': -5.0});
    expect(SettingsStore.instance.appBarHeight, -1);
    await _initStores(<String, Object>{'appBarTitleSize': 20.0});
    expect(SettingsStore.instance.appBarTitleSize, 20);
    await _initStores(<String, Object>{'appBarTitleSize': 99.0});
    expect(SettingsStore.instance.appBarTitleSize, 30);
    await _initStores(<String, Object>{'appBarTitleSize': 1.0});
    expect(SettingsStore.instance.appBarTitleSize, 16);
    await _initStores(<String, Object>{'appBarTitleSize': -3.0});
    expect(SettingsStore.instance.appBarTitleSize, -1);
    await _initStores(<String, Object>{'cardBorder': true});
    expect(SettingsStore.instance.cardBorder, isTrue);
  });

  test('withAppBarHeight·withAppBarTitleSize·withCardBorder는 기본값이면 테마 그대로다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      // 음수(-1)나 꺼짐(false)은 프리셋 기본을 그대로 쓴다.
      expect(withAppBarHeight(base, -1), base);
      expect(withAppBarTitleSize(base, -1), base);
      expect(withCardBorder(base, false), base);

      final ThemeData taller = withAppBarHeight(base, 72);
      expect(taller.appBarTheme.toolbarHeight, 72);
      expect(taller.scaffoldBackgroundColor, base.scaffoldBackgroundColor);

      final ThemeData titled = withAppBarTitleSize(base, 26);
      expect(titled.appBarTheme.titleTextStyle?.fontSize, 26);
      // 제목 색은 기존 스타일을 유지한다.
      expect(
        titled.appBarTheme.titleTextStyle?.color,
        base.appBarTheme.titleTextStyle?.color,
      );

      final ThemeData bordered = withCardBorder(base, true);
      final ShapeBorder? shape = bordered.cardTheme.shape;
      expect(shape, isA<RoundedRectangleBorder>());
      final BorderSide side = (shape! as RoundedRectangleBorder).side;
      // 이미 테두리가 있던 프리셋(고대비)은 기존 선 색을 유지한다.
      final BorderSide baseSide =
          (base.cardTheme.shape! as RoundedRectangleBorder).side;
      if (baseSide == BorderSide.none) {
        expect(side.color, base.colorScheme.outlineVariant);
      } else {
        expect(side, baseSide);
      }
      // 모양(둥글기)과 배경 색은 그대로다.
      expect(
        (shape as RoundedRectangleBorder).borderRadius,
        (base.cardTheme.shape! as RoundedRectangleBorder).borderRadius,
      );
      expect(bordered.cardTheme.color, base.cardTheme.color);
    }
  });

  test('presetAppBarHeight는 모두 Material 기본 56, presetAppBarTitleSize는 컴팩트만 19다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      expect(presetAppBarHeight(p), 56);
      expect(presetAppBarTitleSize(p), p == AppThemePreset.compact ? 19 : 22);
    }
  });

  testWidgets('앱은 앱바 높이·제목 크기·카드 테두리 설정을 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'appBarHeight': 72.0,
      'appBarTitleSize': 26.0,
      'cardBorder': true,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));

    expect(app().theme!.appBarTheme.toolbarHeight, 72);
    expect(app().darkTheme!.appBarTheme.toolbarHeight, 72);
    expect(app().theme!.appBarTheme.titleTextStyle?.fontSize, 26);
    expect(app().darkTheme!.appBarTheme.titleTextStyle?.fontSize, 26);
    final ShapeBorder? shape = app().theme!.cardTheme.shape;
    expect(shape, isA<RoundedRectangleBorder>());
    expect(
      (shape! as RoundedRectangleBorder).side.color,
      app().theme!.colorScheme.outlineVariant,
    );
    expect(
      (app().darkTheme!.cardTheme.shape! as RoundedRectangleBorder)
          .side
          .color,
      app().darkTheme!.colorScheme.outlineVariant,
    );
  });

  testWidgets('설정 화면에서 앱바 높이·제목 크기·카드 테두리를 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    // 앱바 높이: 프리셋 기본 토글을 껐다가 켠다.
    expect(find.byKey(const Key('appbar_height_preset_toggle')), findsOneWidget);
    await tester.tap(find.byKey(const Key('appbar_height_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.appBarHeight, presetAppBarHeight(AppThemePreset.classic));

    SettingsSliderRow appH() =>
        tester.widget(find.byKey(const Key('appbar_height_slider')));
    appH().onChanged!(72);
    await tester.pump();
    expect(SettingsStore.instance.appBarHeight, 72);
    expect(
      find.descendant(
        of: find.byKey(const Key('appbar_height_slider')),
        matching: find.text('72dp'),
      ),
      findsOneWidget,
    );

    // 앱바 제목 크기: 기본 토글을 끄고 슬라이더로 바꾼다.
    await tester.tap(find.byKey(const Key('appbar_title_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.appBarTitleSize, presetAppBarTitleSize(AppThemePreset.classic));
    SettingsSliderRow appT() =>
        tester.widget(find.byKey(const Key('appbar_title_slider')));
    appT().onChanged!(26);
    await tester.pump();
    expect(SettingsStore.instance.appBarTitleSize, 26);

    // 카드 테두리 토글을 켠다.
    expect(find.byKey(const Key('card_border_toggle')), findsOneWidget);
    await tester.tap(find.byKey(const Key('card_border_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.cardBorder, isTrue);
  });

  test('내비 라벨 크기·슬라이더 트랙 높이·카드 여백 설정을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.navLabelScale, 1);
    expect(SettingsStore.instance.sliderTrackHeight, 4);
    expect(SettingsStore.instance.cardMarginScale, 1);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setNavLabelScale(1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setNavLabelScale(1.2);
    SettingsStore.instance.setSliderTrackHeight(6);
    SettingsStore.instance.setCardMarginScale(1.1);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('navLabelScale'), 1.2);
    expect(prefs.getDouble('sliderTrackHeight'), 6);
    expect(prefs.getDouble('cardMarginScale'), 1.1);

    await _initStores(<String, Object>{'navLabelScale': 0.5});
    expect(SettingsStore.instance.navLabelScale, 0.7);
    await _initStores(<String, Object>{'navLabelScale': 9.0});
    expect(SettingsStore.instance.navLabelScale, 1.3);
    await _initStores(<String, Object>{'sliderTrackHeight': 0.0});
    expect(SettingsStore.instance.sliderTrackHeight, 2);
    await _initStores(<String, Object>{'sliderTrackHeight': 99.0});
    expect(SettingsStore.instance.sliderTrackHeight, 8);
    await _initStores(<String, Object>{'cardMarginScale': 0.1});
    expect(SettingsStore.instance.cardMarginScale, 0.8);
    await _initStores(<String, Object>{'cardMarginScale': 5.0});
    expect(SettingsStore.instance.cardMarginScale, 1.3);
  });

  test('withNavLabelScale·withSliderTrackHeight·withCardMarginScale는 기본값이면 테마 그대로다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      expect(withNavLabelScale(base, 1), base);
      expect(withSliderTrackHeight(base, defaultSliderTrackHeight), base);
      expect(withCardMarginScale(base, 1), base);

      final ThemeData scaled = withNavLabelScale(base, 1.2);
      final double? baseNavSize = base.navigationBarTheme.labelTextStyle
          ?.resolve(<WidgetState>{})?.fontSize;
      expect(
        scaled.navigationBarTheme.labelTextStyle
            ?.resolve(<WidgetState>{})?.fontSize,
        baseNavSize! * 1.2,
      );
      final double? baseRailSize =
          base.navigationRailTheme.unselectedLabelTextStyle?.fontSize;
      if (baseRailSize != null) {
        expect(
          scaled.navigationRailTheme.unselectedLabelTextStyle?.fontSize,
          baseRailSize * 1.2,
        );
      }

      expect(withSliderTrackHeight(base, 6).sliderTheme.trackHeight, 6);

      final ThemeData spaced = withCardMarginScale(base, 1.2);
      final EdgeInsetsGeometry bg =
          base.cardTheme.margin ?? const EdgeInsets.all(4);
      final EdgeInsets bm = bg is EdgeInsets ? bg : const EdgeInsets.all(4);
      final EdgeInsetsGeometry sg =
          spaced.cardTheme.margin ?? const EdgeInsets.all(4);
      final EdgeInsets sm = sg is EdgeInsets ? sg : const EdgeInsets.all(4);
      expect(sm.left, closeTo(bm.left * 1.2, 1e-9));
      expect(sm.top, closeTo(bm.top * 1.2, 1e-9));
      // 카드 색·모양은 그대로다.
      expect(spaced.cardTheme.color, base.cardTheme.color);
      expect(spaced.cardTheme.shape, base.cardTheme.shape);
    }
  });

  testWidgets('앱은 내비 라벨 크기·슬라이더 트랙 높이·카드 여백 설정을 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'navLabelScale': 1.2,
      'sliderTrackHeight': 6.0,
      'cardMarginScale': 1.1,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));

    final double? baseNavSize = buildLightTheme(
      SettingsStore.instance.themePreset,
    ).navigationBarTheme.labelTextStyle?.resolve(<WidgetState>{})?.fontSize;
    expect(
      app().theme!.navigationBarTheme.labelTextStyle
          ?.resolve(<WidgetState>{})?.fontSize,
      closeTo(baseNavSize! * 1.2, 1e-9),
    );
    expect(
      app().darkTheme!.navigationBarTheme.labelTextStyle
          ?.resolve(<WidgetState>{})?.fontSize,
      closeTo(baseNavSize * 1.2, 1e-9),
    );
    expect(app().theme!.sliderTheme.trackHeight, 6);
    expect(app().darkTheme!.sliderTheme.trackHeight, 6);
    final EdgeInsetsGeometry tm =
        app().theme!.cardTheme.margin ?? const EdgeInsets.all(4);
    expect((tm as EdgeInsets).left, closeTo(4 * 1.1, 1e-9));
    final EdgeInsetsGeometry dm =
        app().darkTheme!.cardTheme.margin ?? const EdgeInsets.all(4);
    expect((dm as EdgeInsets).left, closeTo(4 * 1.1, 1e-9));
  });

  testWidgets('설정 화면에서 내비 라벨 크기·슬라이더 트랙 높이·카드 여백을 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    expect(find.byKey(const Key('nav_label_scale_slider')), findsOneWidget);
    SettingsSliderRow navLabel() =>
        tester.widget(find.byKey(const Key('nav_label_scale_slider')));
    navLabel().onChanged!(1.2);
    await tester.pump();
    expect(SettingsStore.instance.navLabelScale, 1.2);

    SettingsSliderRow track() =>
        tester.widget(find.byKey(const Key('slider_track_height_slider')));
    track().onChanged!(6);
    await tester.pump();
    expect(SettingsStore.instance.sliderTrackHeight, 6);
    expect(
      find.descendant(
        of: find.byKey(const Key('slider_track_height_slider')),
        matching: find.text('6dp'),
      ),
      findsOneWidget,
    );

    SettingsSliderRow margin() =>
        tester.widget(find.byKey(const Key('card_margin_scale_slider')));
    margin().onChanged!(1.1);
    await tester.pump();
    expect(SettingsStore.instance.cardMarginScale, 1.1);
  });

  test('스낵바·FAB 모서리와 앱바 스크롤 그림자 설정을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.snackBarRadius, -1);
    expect(SettingsStore.instance.fabRadius, -1);
    expect(SettingsStore.instance.appBarScrolledElevation, -1);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setSnackBarRadius(-1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setSnackBarRadius(24);
    SettingsStore.instance.setFabRadius(8);
    SettingsStore.instance.setAppBarScrolledElevation(6);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('snackBarRadius'), 24);
    expect(prefs.getDouble('fabRadius'), 8);
    expect(prefs.getDouble('appBarScrolledElevation'), 6);

    await _initStores(<String, Object>{'snackBarRadius': 99.0});
    expect(SettingsStore.instance.snackBarRadius, 28);
    await _initStores(<String, Object>{'snackBarRadius': -5.0});
    expect(SettingsStore.instance.snackBarRadius, -1);
    await _initStores(<String, Object>{'fabRadius': 100.0});
    expect(SettingsStore.instance.fabRadius, 28);
    await _initStores(<String, Object>{'fabRadius': -3.0});
    expect(SettingsStore.instance.fabRadius, -1);
    await _initStores(<String, Object>{'appBarScrolledElevation': 42.0});
    expect(SettingsStore.instance.appBarScrolledElevation, 8);
    await _initStores(<String, Object>{'appBarScrolledElevation': -2.0});
    expect(SettingsStore.instance.appBarScrolledElevation, -1);
  });

  test('withSnackBarRadius·withFabRadius·withAppBarScrolledElevation은 음수면 테마 그대로다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      expect(withSnackBarRadius(base, -1), base);
      expect(withFabRadius(base, -1), base);
      expect(withAppBarScrolledElevation(base, -1), base);

      final ThemeData snack = withSnackBarRadius(base, 24);
      final ShapeBorder ss = snack.snackBarTheme.shape!;
      expect(ss, isA<RoundedRectangleBorder>());
      expect(
        (ss as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(24),
      );
      // 배경색은 그대로다.
      expect(
        snack.snackBarTheme.backgroundColor,
        base.snackBarTheme.backgroundColor,
      );

      final ShapeBorder fs =
          withFabRadius(base, 8).floatingActionButtonTheme.shape!;
      expect(
        (fs as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(8),
      );

      final ThemeData scrolled = withAppBarScrolledElevation(base, 6);
      expect(scrolled.appBarTheme.scrolledUnderElevation, 6);
      // 앱바 평상시 그림자는 그대로다.
      expect(scrolled.appBarTheme.elevation, base.appBarTheme.elevation);

      // 프리셋 기본값 읽기가 sane하다.
      expect(presetSnackBarRadius(p), greaterThanOrEqualTo(0));
      expect(presetFabRadius(p), greaterThanOrEqualTo(0));
      expect(presetAppBarScrolledElevation(p), 3);
    }
  });

  testWidgets('앱은 스낵바·FAB 모서리와 앱바 스크롤 그림자를 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'snackBarRadius': 24.0,
      'fabRadius': 8.0,
      'appBarScrolledElevation': 6.0,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    for (final ThemeData t in <ThemeData>[app().theme!, app().darkTheme!]) {
      expect(
        (t.snackBarTheme.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(24),
      );
      expect(
        (t.floatingActionButtonTheme.shape! as RoundedRectangleBorder)
            .borderRadius,
        BorderRadius.circular(8),
      );
      expect(t.appBarTheme.scrolledUnderElevation, 6);
    }
  });

  testWidgets('설정 화면에서 스낵바·FAB 모서리와 앱바 스크롤 그림자를 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    // 프리셋 기본 토글을 끄면 슬라이더가 활성화된다.
    await tester.tap(find.byKey(const Key('snackbar_radius_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.snackBarRadius, isNot(-1));

    SettingsSliderRow snack() =>
        tester.widget(find.byKey(const Key('snackbar_radius_slider')));
    snack().onChanged!(24);
    await tester.pump();
    expect(SettingsStore.instance.snackBarRadius, 24);

    await tester.tap(find.byKey(const Key('fab_radius_preset_toggle')));
    await tester.pump();
    SettingsSliderRow fab() =>
        tester.widget(find.byKey(const Key('fab_radius_slider')));
    fab().onChanged!(8);
    await tester.pump();
    expect(SettingsStore.instance.fabRadius, 8);

    await tester.tap(
      find.byKey(const Key('appbar_scrolled_elevation_preset_toggle')),
    );
    await tester.pump();
    SettingsSliderRow scrolled() =>
        tester.widget(find.byKey(const Key('appbar_scrolled_elevation_slider')));
    scrolled().onChanged!(6);
    await tester.pump();
    expect(SettingsStore.instance.appBarScrolledElevation, 6);
    expect(
      find.descendant(
        of: find.byKey(const Key('appbar_scrolled_elevation_slider')),
        matching: find.text('6dp'),
      ),
      findsOneWidget,
    );
  });

  test('칩·바텀시트 모서리와 내비바 그림자 설정을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.chipRadius, -1);
    expect(SettingsStore.instance.bottomSheetRadius, -1);
    expect(SettingsStore.instance.navBarElevation, -1);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setChipRadius(-1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setChipRadius(20);
    SettingsStore.instance.setBottomSheetRadius(28);
    SettingsStore.instance.setNavBarElevation(5);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('chipRadius'), 20);
    expect(prefs.getDouble('bottomSheetRadius'), 28);
    expect(prefs.getDouble('navBarElevation'), 5);

    await _initStores(<String, Object>{'chipRadius': 99.0});
    expect(SettingsStore.instance.chipRadius, 28);
    await _initStores(<String, Object>{'chipRadius': -5.0});
    expect(SettingsStore.instance.chipRadius, -1);
    await _initStores(<String, Object>{'bottomSheetRadius': 100.0});
    expect(SettingsStore.instance.bottomSheetRadius, 32);
    await _initStores(<String, Object>{'bottomSheetRadius': -3.0});
    expect(SettingsStore.instance.bottomSheetRadius, -1);
    await _initStores(<String, Object>{'navBarElevation': 42.0});
    expect(SettingsStore.instance.navBarElevation, 8);
    await _initStores(<String, Object>{'navBarElevation': -2.0});
    expect(SettingsStore.instance.navBarElevation, -1);
  });

  test('withChipRadius·withBottomSheetRadius·withNavBarElevation은 음수면 테마 그대로다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      expect(withChipRadius(base, -1), base);
      expect(withBottomSheetRadius(base, -1), base);
      expect(withNavBarElevation(base, -1), base);

      final ShapeBorder cs = withChipRadius(base, 20).chipTheme.shape!;
      expect(cs, isA<RoundedRectangleBorder>());
      expect(
        (cs as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(20),
      );

      final ShapeBorder bs =
          withBottomSheetRadius(base, 28).bottomSheetTheme.shape!;
      expect(
        (bs as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(28),
      );

      final ThemeData nav = withNavBarElevation(base, 5);
      expect(nav.navigationBarTheme.elevation, 5);
      // 내비바 높이 등 나머지 설정은 그대로다.
      expect(nav.navigationBarTheme.height, base.navigationBarTheme.height);

      // 프리셋 기본값 읽기가 sane하다.
      expect(presetChipRadius(p), greaterThanOrEqualTo(0));
      expect(presetBottomSheetRadius(p), greaterThanOrEqualTo(0));
      expect(presetNavBarElevation(p), greaterThanOrEqualTo(0));
    }
  });

  testWidgets('앱은 칩·바텀시트 모서리와 내비바 그림자를 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'chipRadius': 20.0,
      'bottomSheetRadius': 28.0,
      'navBarElevation': 5.0,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    for (final ThemeData t in <ThemeData>[app().theme!, app().darkTheme!]) {
      expect(
        (t.chipTheme.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(20),
      );
      expect(
        (t.bottomSheetTheme.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(28),
      );
      expect(t.navigationBarTheme.elevation, 5);
    }
  });

  testWidgets('설정 화면에서 칩·바텀시트 모서리와 내비바 그림자를 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    // 프리셋 기본 토글을 끄면 슬라이더가 활성화된다.
    await tester.tap(find.byKey(const Key('chip_radius_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.chipRadius, isNot(-1));

    SettingsSliderRow chip() =>
        tester.widget(find.byKey(const Key('chip_radius_slider')));
    chip().onChanged!(20);
    await tester.pump();
    expect(SettingsStore.instance.chipRadius, 20);

    await tester.tap(find.byKey(const Key('bottomsheet_radius_preset_toggle')));
    await tester.pump();
    SettingsSliderRow sheet() =>
        tester.widget(find.byKey(const Key('bottomsheet_radius_slider')));
    sheet().onChanged!(28);
    await tester.pump();
    expect(SettingsStore.instance.bottomSheetRadius, 28);

    await tester.tap(find.byKey(const Key('navbar_elevation_preset_toggle')));
    await tester.pump();
    SettingsSliderRow nav() =>
        tester.widget(find.byKey(const Key('navbar_elevation_slider')));
    nav().onChanged!(5);
    await tester.pump();
    expect(SettingsStore.instance.navBarElevation, 5);
    expect(
      find.descendant(
        of: find.byKey(const Key('navbar_elevation_slider')),
        matching: find.text('5dp'),
      ),
      findsOneWidget,
    );
  });

  test('다이얼로그 모서리·스낵바 그림자·탭 라벨 배율을 저장·복원하고 범위를 자른다', () async {
    await _initStores();
    expect(SettingsStore.instance.dialogRadius, -1);
    expect(SettingsStore.instance.snackBarElevation, -1);
    expect(SettingsStore.instance.tabLabelScale, 1);

    // 같은 값이면 알림이 없다.
    int notified = 0;
    void listener() => notified++;
    SettingsStore.instance.addListener(listener);
    SettingsStore.instance.setDialogRadius(-1);
    expect(notified, 0, reason: '같은 값은 알림 없음');

    SettingsStore.instance.setDialogRadius(24);
    SettingsStore.instance.setSnackBarElevation(8);
    SettingsStore.instance.setTabLabelScale(1.2);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('dialogRadius'), 24);
    expect(prefs.getDouble('snackBarElevation'), 8);
    expect(prefs.getDouble('tabLabelScale'), 1.2);

    await _initStores(<String, Object>{'dialogRadius': 99.0});
    expect(SettingsStore.instance.dialogRadius, 36);
    await _initStores(<String, Object>{'dialogRadius': -5.0});
    expect(SettingsStore.instance.dialogRadius, -1);
    await _initStores(<String, Object>{'snackBarElevation': 42.0});
    expect(SettingsStore.instance.snackBarElevation, 12);
    await _initStores(<String, Object>{'snackBarElevation': -2.0});
    expect(SettingsStore.instance.snackBarElevation, -1);
    await _initStores(<String, Object>{'tabLabelScale': 9.0});
    expect(SettingsStore.instance.tabLabelScale, 1.3);
    await _initStores(<String, Object>{'tabLabelScale': 0.1});
    expect(SettingsStore.instance.tabLabelScale, 0.7);
  });

  test('withDialogRadius·withSnackBarElevation·withTabLabelScale은 기본값이면 테마 그대로다', () {
    for (final AppThemePreset p in AppThemePreset.values) {
      final ThemeData base = buildLightTheme(p);
      expect(withDialogRadius(base, -1), base);
      expect(withSnackBarElevation(base, -1), base);
      expect(withTabLabelScale(base, 1), base);

      final ShapeBorder ds = withDialogRadius(base, 20).dialogTheme.shape!;
      expect(ds, isA<RoundedRectangleBorder>());
      expect(
        (ds as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(20),
      );

      final ThemeData sb = withSnackBarElevation(base, 8);
      expect(sb.snackBarTheme.elevation, 8);
      // 스낵바 모양·배경색 등 나머지 설정은 그대로다.
      expect(sb.snackBarTheme.shape, base.snackBarTheme.shape);
      expect(sb.snackBarTheme.backgroundColor, base.snackBarTheme.backgroundColor);

      final ThemeData tb = withTabLabelScale(base, 1.2);
      expect(tb.tabBarTheme.labelStyle!.fontSize, closeTo(14 * 1.2, 0.001));
      expect(tb.tabBarTheme.unselectedLabelStyle!.fontSize, closeTo(12 * 1.2, 0.001));

      // 프리셋 기본값 읽기가 sane하다.
      expect(presetDialogRadius(p), greaterThanOrEqualTo(0));
      expect(presetSnackBarElevation(p), greaterThanOrEqualTo(0));
    }
  });

  testWidgets('앱은 다이얼로그 모서리·스낵바 그림자·탭 라벨 배율을 라이트/다크 테마에 적용한다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'dialogRadius': 20.0,
      'snackBarElevation': 8.0,
      'tabLabelScale': 1.2,
    });
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    MaterialApp app() => tester.widget(find.byType(MaterialApp));
    for (final ThemeData t in <ThemeData>[app().theme!, app().darkTheme!]) {
      expect(
        (t.dialogTheme.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(20),
      );
      expect(t.snackBarTheme.elevation, 8);
      expect(t.tabBarTheme.labelStyle!.fontSize, closeTo(14 * 1.2, 0.001));
    }
  });

  testWidgets('설정 화면에서 다이얼로그 모서리·스낵바 그림자·탭 라벨을 바꾼다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DisplaySettingsScreen(initialSection: 0)),
    );
    await tester.pump();

    // 프리셋 기본 토글을 끄면 값이 프리셋 기본으로 바뀌고 슬라이더가 활성화된다.
    await tester.tap(find.byKey(const Key('dialog_radius_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.dialogRadius, greaterThanOrEqualTo(0));
    await tester.tap(find.byKey(const Key('snackbar_elevation_preset_toggle')));
    await tester.pump();
    expect(SettingsStore.instance.snackBarElevation, greaterThanOrEqualTo(0));

    expect(find.byKey(const Key('dialog_radius_slider')), findsOneWidget);
    expect(find.byKey(const Key('snackbar_elevation_slider')), findsOneWidget);
    expect(find.byKey(const Key('tab_label_scale_slider')), findsOneWidget);
  });
}
