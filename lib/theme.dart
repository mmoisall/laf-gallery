import 'package:flutter/material.dart';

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

ThemeData _base(ColorScheme scheme) {
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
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
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primary.withValues(alpha: 0.16),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

ThemeData buildLightTheme() =>
    _base(ColorScheme.fromSeed(seedColor: kSeed, brightness: Brightness.light));

ThemeData buildDarkTheme() =>
    _base(ColorScheme.fromSeed(seedColor: kSeed, brightness: Brightness.dark));
