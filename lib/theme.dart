import 'package:flutter/material.dart';

import 'data/app_text.dart';

const Color kSeed = Color(0xFF3D6BFF);

const List<List<Color>> kPalettes = <List<Color>>[
  <Color>[Color(0xFF5B8DEF), Color(0xFF2A4D8F)],
  <Color>[Color(0xFFFF8A65), Color(0xFFC2410C)],
  <Color>[Color(0xFF66BB6A), Color(0xFF1B5E20)],
  <Color>[Color(0xFFAB47BC), Color(0xFF4A148C)],
  <Color>[Color(0xFF26C6DA), Color(0xFF006064)],
  <Color>[Color(0xFFFFCA28), Color(0xFFB45309)],
  <Color>[Color(0xFFEC407A), Color(0xFF880E4F)],
  <Color>[Color(0xFF7E57C2), Color(0xFF311B92)],
  <Color>[Color(0xFF42A5F5), Color(0xFF0D47A1)],
  <Color>[Color(0xFF9CCC65), Color(0xFF33691E)],
];

List<Color> paletteAt(int i) => kPalettes[i % kPalettes.length];

/// 앱 테마 프리셋.
///
/// [classic]은 지금까지의 기본 모습 그대로다(호환 보존). 변형 프리셋은
/// [SettingsStore.themeMode](시스템/라이트/다크)와 곂쳐 쓰며, 색·글자·
/// 컴포넌트 모양을 한 번에 바꾼다.
enum AppThemePreset {
  /// 기본(현재 모습 보존).
  classic,

  /// 부드러움: 더 둥근 카드·네비게이션 알약 표시·은은한 배경 틴트.
  soft,

  /// 컴팩트: 촘촘한 글자와 여백으로 한 화면에 더 많이 담는다.
  compact,

  /// 선명: 가장 밝은 배경·진한 포인트 색·각진 카드.
  vivid,
}

/// 프리셋 표시 이름(설정 화면·선택 시트에서 쓴다).
String themePresetLabel(AppThemePreset p) => switch (p) {
  AppThemePreset.classic => tr('기본'),
  AppThemePreset.soft => tr('부드러움'),
  AppThemePreset.compact => tr('컴팩트'),
  AppThemePreset.vivid => tr('선명'),
};

/// 라이트 테마. [preset]을 생략하면 기본 프리셋(기존 호출 호환).
ThemeData buildLightTheme([AppThemePreset preset = AppThemePreset.classic]) =>
    _presetTheme(preset, Brightness.light);

/// 다크 테마. [preset]을 생략하면 기본 프리셋(기존 호출 호환).
ThemeData buildDarkTheme([AppThemePreset preset = AppThemePreset.classic]) =>
    _presetTheme(preset, Brightness.dark);

ThemeData _presetTheme(AppThemePreset preset, Brightness brightness) {
  switch (preset) {
    case AppThemePreset.classic:
      return _base(_seedScheme(kSeed, brightness));
    case AppThemePreset.soft:
      return _softTheme(brightness);
    case AppThemePreset.compact:
      return _compactTheme(brightness);
    case AppThemePreset.vivid:
      return _vividTheme(brightness);
  }
}

ColorScheme _seedScheme(Color seed, Brightness brightness) =>
    ColorScheme.fromSeed(seedColor: seed, brightness: brightness);

/// 부드러움: 배경을 한 단계 틴트하고 카드·알약 표시를 더 둥글게 한다.
ThemeData _softTheme(Brightness brightness) {
  final ColorScheme scheme = _seedScheme(kSeed, brightness);
  final Color background = scheme.surfaceContainerLow;
  return _base(
    scheme,
    scaffold: background,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 22,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: background,
      indicatorColor: scheme.primary.withValues(alpha: 0.22),
      indicatorShape: const StadiumBorder(),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
  );
}

/// 컴팩트: 밀도를 조이고 카드를 각지게 해 한 화면에 더 많이 담는다.
ThemeData _compactTheme(Brightness brightness) {
  final ThemeData base = _base(_seedScheme(kSeed, brightness));
  final TextStyle? title = base.appBarTheme.titleTextStyle;
  return base.copyWith(
    visualDensity: VisualDensity.compact,
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: title?.copyWith(fontSize: 19),
    ),
    cardTheme: base.cardTheme.copyWith(
      color: base.colorScheme.surfaceContainerHigh.withValues(alpha: 0.55),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: base.navigationBarTheme.copyWith(
      height: 64,
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

/// 선명: 가장 밝은 배경 대비를 주고 카드 색을 포인트톤으로 채운다.
ThemeData _vividTheme(Brightness brightness) {
  final ColorScheme scheme = _seedScheme(kSeed, brightness);
  final Color background = scheme.surfaceContainerLowest;
  return _base(
    scheme,
    scaffold: background,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 22,
        fontWeight: FontWeight.w800,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: background,
      indicatorColor: scheme.primary.withValues(alpha: 0.32),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.secondaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// 공통 테마 뼈대. 변형 프리셋은 컴포넌트 테마를 갈아 끼워 모양을 바꾼다.
ThemeData _base(
  ColorScheme scheme, {
  Color? scaffold,
  AppBarTheme? appBarTheme,
  NavigationBarThemeData? navigationBarTheme,
  CardThemeData? cardTheme,
  TextTheme? textTheme,
}) {
  final Color background = scaffold ?? scheme.surface;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    textTheme: textTheme,
    appBarTheme:
        appBarTheme ??
        AppBarTheme(
          backgroundColor: background,
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
          elevation: 0,
          titleTextStyle: TextStyle(
            color: scheme.onSurface,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
    navigationBarTheme:
        navigationBarTheme ??
        NavigationBarThemeData(
          backgroundColor: background,
          indicatorColor: scheme.primary.withValues(alpha: 0.16),
          labelTextStyle: WidgetStateProperty.all(
            const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
    cardTheme:
        cardTheme ??
        CardThemeData(
          elevation: 0,
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
  );
}
