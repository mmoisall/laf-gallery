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

/// 선택 가능한 시드(강조) 색 목록. 첫 항목이 기본값이며 현재 모습을 유지한다.
const List<Color> kSeedColors = <Color>[
  Color(0xFF3D6BFF),
  Color(0xFF7C3AED),
  Color(0xFF059669),
  Color(0xFFD97706),
  Color(0xFFDB2777),
  Color(0xFF0D9488),
  Color(0xFFDC2626),
  Color(0xFF475569),
];

/// 시드 색 인덱스로 실제 색을 돌려준다(범위 밖은 순환).
Color seedColorAt(int i) => kSeedColors[i % kSeedColors.length];

/// 시드 색 표시 이름(설정 화면·선택 시트에서 쓴다).
String seedColorLabel(int i) {
  const List<String> names = <String>[
    '기본',
    '보라',
    '초록',
    '주황',
    '분홍',
    '청록',
    '빨강',
    '회색',
  ];
  return tr(names[i % names.length]);
}

/// 시드 색의 채도를 [sat]배로 조절한다(1.0 = 원래 색, 0에 가까울수록 무채색).
/// 색조·명도는 그대로 둔다.
Color scaleSeedSaturation(Color seed, double sat) {
  final HSLColor hsl = HSLColor.fromColor(seed);
  return hsl.withSaturation((hsl.saturation * sat).clamp(0.0, 1.0)).toColor();
}

/// 시드 색의 명도(밝기)를 [light]배로 조절한다(1.0 = 원래 색).
/// 색조·채도는 그대로 둔다.
Color scaleSeedLightness(Color seed, double light) {
  if (light == 1) return seed;
  final HSLColor hsl = HSLColor.fromColor(seed);
  return hsl.withLightness((hsl.lightness * light).clamp(0.0, 1.0)).toColor();
}

/// 내비게이션 바·레일의 선택 표시(인디케이터) 모양.
enum NavIndicatorShape {
  /// 알약(현재 기본 모습).
  pill,

  /// 둥근 사각형.
  rounded,

  /// 각진 사각형.
  square,
}

/// 인디케이터 모양 표시 이름(설정 화면·선택 시트에서 쓴다).
String navIndicatorShapeLabel(NavIndicatorShape v) => switch (v) {
  NavIndicatorShape.pill => tr('알약'),
  NavIndicatorShape.rounded => tr('둥근 사각형'),
  NavIndicatorShape.square => tr('사각형'),
};

/// 내비게이션 바·레일의 인디케이터 모양을 바꾼다(알약이 기본 = 현재 모습).
ThemeData withNavIndicatorShape(ThemeData t, NavIndicatorShape shape) {
  final ShapeBorder border = switch (shape) {
    NavIndicatorShape.pill => const StadiumBorder(),
    NavIndicatorShape.rounded => RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    ),
    NavIndicatorShape.square => const RoundedRectangleBorder(),
  };
  return t.copyWith(
    navigationBarTheme: t.navigationBarTheme.copyWith(indicatorShape: border),
    navigationRailTheme: t.navigationRailTheme.copyWith(indicatorShape: border),
  );
}

/// 내비게이션(탭 바·레일)의 라벨 표시 방식.
enum NavLabelBehavior {
  /// 항상 표시(현재 기본 모습: 탭 바는 항상, 레일은 확장 여부에 따름).
  always,

  /// 선택한 항목만 표시.
  selected,

  /// 표시하지 않음.
  never,
}

/// 라벨 표시 방식 이름(설정 화면·선택 시트에서 쓴다).
String navLabelBehaviorLabel(NavLabelBehavior v) => switch (v) {
  NavLabelBehavior.always => tr('항상'),
  NavLabelBehavior.selected => tr('선택한 항목만'),
  NavLabelBehavior.never => tr('숨김'),
};

/// 내비게이션 바·레일의 라벨 표시 방식을 바꾼다(항상이 기본 = 현재 모습).
ThemeData withNavLabelBehavior(ThemeData t, NavLabelBehavior b) {
  final NavigationDestinationLabelBehavior navBehavior = switch (b) {
    NavLabelBehavior.always => NavigationDestinationLabelBehavior.alwaysShow,
    NavLabelBehavior.selected =>
      NavigationDestinationLabelBehavior.onlyShowSelected,
    NavLabelBehavior.never => NavigationDestinationLabelBehavior.alwaysHide,
  };
  // '항상'일 때는 레일을 건드리지 않는다(확장 레일은 라벨 없음이 기본이라 null을 유지해야 한다).
  NavigationRailThemeData rail = t.navigationRailTheme;
  if (b != NavLabelBehavior.always) {
    rail = rail.copyWith(
      labelType: b == NavLabelBehavior.selected
          ? NavigationRailLabelType.selected
          : NavigationRailLabelType.none,
    );
  }
  return t.copyWith(
    navigationBarTheme: t.navigationBarTheme.copyWith(
      labelBehavior: navBehavior,
    ),
    navigationRailTheme: rail,
  );
}

/// 배경 계열(스캐폴드·앱바·내비바·레일)을 시드 색으로 [tint](0~1)만큼 물들인다.
/// 0이면(기본) 테마를 그대로 돌려 현재 모습을 유지한다.
ThemeData withBackgroundTint(ThemeData t, Color seed, double tint) {
  if (tint <= 0) return t;
  final Color overlay = seed.withValues(alpha: tint.clamp(0.0, 1.0));
  Color? blend(Color? c) => c == null ? null : Color.alphaBlend(overlay, c);
  return t.copyWith(
    scaffoldBackgroundColor: blend(t.scaffoldBackgroundColor),
    appBarTheme: t.appBarTheme.copyWith(
      backgroundColor: blend(t.appBarTheme.backgroundColor),
    ),
    navigationBarTheme: t.navigationBarTheme.copyWith(
      backgroundColor: blend(t.navigationBarTheme.backgroundColor),
    ),
    navigationRailTheme: t.navigationRailTheme.copyWith(
      backgroundColor: blend(t.navigationRailTheme.backgroundColor),
    ),
  );
}

/// 터치 스플래시(리플) 효과를 켜고 끈다. 켜짐(기본)이면 테마를 그대로 돌려 현재 모습을 유지한다.
ThemeData withRipple(ThemeData t, bool enabled) =>
    enabled ? t : t.copyWith(splashFactory: NoSplash.splashFactory);

/// 아이콘 크기를 [scale]배로 키운다(1.0이 기본 = 현재 모습).
/// 일반 아이콘 테마와 주요 아이콘 테마에 같은 배율을 적용한다.
ThemeData withIconScale(ThemeData t, double scale) {
  if (scale == 1) return t;
  return t.copyWith(
    iconTheme: t.iconTheme.copyWith(size: (t.iconTheme.size ?? 24) * scale),
    primaryIconTheme: t.primaryIconTheme.copyWith(
      size: (t.primaryIconTheme.size ?? 24) * scale,
    ),
  );
}

/// UI 밀도(VisualDensity)를 [d]로 맞춘다(0이 기본 = 현재 모습).
/// 수평·수직 축에 같은 값을 적용한다.
ThemeData withDensity(ThemeData t, double d) {
  if (d == 0) return t;
  return t.copyWith(
    visualDensity: VisualDensity(horizontal: d, vertical: d),
  );
}

/// Material 3 기본 버튼 모서리 둥글기(프리셋이 버튼을 건드리지 않아 공통 기본값).
const double defaultButtonRadius = 20;

/// 프리셋이 기본으로 쓰는 내비게이션 바 높이(설정 화면에서 프리셋 기본값 표시에 쓴다).
/// 컴팩트만 64로 낮추고 나머지는 Material 기본(80)을 쓴다.
double presetNavBarHeight(AppThemePreset p) =>
    p == AppThemePreset.compact ? 64 : 80;

/// 내비게이션 바 높이를 [h]로 맞춘다. 음수면 프리셋 기본값을 그대로 쓴다(현재 모습).
ThemeData withNavBarHeight(ThemeData t, double h) {
  if (h < 0) return t;
  return t.copyWith(
    navigationBarTheme: t.navigationBarTheme.copyWith(height: h),
  );
}

/// 버튼(채움·외곽선·텍스트·엘리베이티드) 모서리를 [r]로 통일한다(외곽선 테두리 선은 유지).
/// 음수면 기본 모양을 그대로 쓴다(현재 모습).
ThemeData withButtonRadius(ThemeData t, double r) {
  if (r < 0) return t;
  RoundedRectangleBorder border(ShapeBorder? s, {BorderSide? fallbackSide}) {
    if (s is RoundedRectangleBorder) {
      return RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(r),
        side: s.side,
      );
    }
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(r),
      side: fallbackSide ?? BorderSide.none,
    );
  }

  ButtonStyle style(ButtonStyle? s, {BorderSide? fallbackSide}) =>
      (s ?? const ButtonStyle()).copyWith(
        shape: WidgetStateProperty.all(
          border(s?.shape?.resolve(<WidgetState>{}), fallbackSide: fallbackSide),
        ),
      );
  return t.copyWith(
    filledButtonTheme: FilledButtonThemeData(
      style: style(t.filledButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: style(
        t.outlinedButtonTheme.style,
        // 테마가 직접 정하지 않은 외곽선 버튼은 M3 기본 테두리 색을 유지한다.
        fallbackSide: BorderSide(color: t.colorScheme.primary),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: style(t.textButtonTheme.style)),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: style(t.elevatedButtonTheme.style),
    ),
  );
}

/// 구분선을 표시할지 정한다. 켜짐(기본)이면 테마를 그대로 돌려 현재 모습을 유지한다.
ThemeData withDividers(ThemeData t, bool show) => show
    ? t
    : t.copyWith(
        dividerColor: Colors.transparent,
        dividerTheme: t.dividerTheme.copyWith(color: Colors.transparent),
      );

/// Material 3 기본 앱 바 높이(프리셋이 앱 바 높이를 건드리지 않아 공통 기본값).
const double defaultAppBarHeight = 56;

/// 내비게이션 바 높이와 달리 모든 프리셋이 Material 기본(56)을 쓰므로 프리셋별 기본값은 같다.
double presetAppBarHeight(AppThemePreset p) => defaultAppBarHeight;

/// 앱 바(툴바) 높이를 [h]로 맞춘다. 음수면 프리셋 기본값을 그대로 쓴다(현재 모습).
ThemeData withAppBarHeight(ThemeData t, double h) {
  if (h < 0) return t;
  return t.copyWith(appBarTheme: t.appBarTheme.copyWith(toolbarHeight: h));
}

/// 프리셋이 기본으로 쓰는 앱 바 제목 글자 크기(설정 화면에서 프리셋 기본값 표시에 쓴다).
/// 컴팩트만 19로 줄이고 나머지는 22를 쓴다.
double presetAppBarTitleSize(AppThemePreset p) =>
    p == AppThemePreset.compact ? 19 : 22;

/// 앱 바 제목 글자 크기를 [s]로 맞춘다. 음수면 프리셋 기본값을 그대로 쓴다(현재 모습).
ThemeData withAppBarTitleSize(ThemeData t, double s) {
  if (s < 0) return t;
  final TextStyle? title = t.appBarTheme.titleTextStyle;
  return t.copyWith(
    appBarTheme: t.appBarTheme.copyWith(
      titleTextStyle: (title ?? TextStyle(color: t.colorScheme.onSurface))
          .copyWith(fontSize: s),
    ),
  );
}

/// 카드에 옅은 테두리 선을 표시한다. 꺼짐(기본)이면 테마를 그대로 돌려 현재 모습을 유지한다.
/// 이미 테두리가 있는 모양(고대비 프리셋 등)은 기존 선 색을 그대로 쓴다.
ThemeData withCardBorder(ThemeData t, bool show) {
  if (!show) return t;
  ShapeBorder bordered(ShapeBorder? s) {
    if (s is RoundedRectangleBorder) {
      return RoundedRectangleBorder(
        borderRadius: s.borderRadius,
        side: s.side == BorderSide.none
            ? BorderSide(color: t.colorScheme.outlineVariant)
            : s.side,
      );
    }
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(presetCardRadius(AppThemePreset.classic)),
      side: BorderSide(color: t.colorScheme.outlineVariant),
    );
  }
  return t.copyWith(
    cardTheme: t.cardTheme.copyWith(shape: bordered(t.cardTheme.shape)),
  );
}

/// 내비게이션 바·레일 라벨 글자 크기를 [scale]배로 키운다(1.0이 기본 = 현재 모습).
ThemeData withNavLabelScale(ThemeData t, double scale) {
  if (scale == 1) return t;
  TextStyle scaled(TextStyle? s) => (s ?? const TextStyle()).copyWith(
    fontSize: (s?.fontSize ?? 12) * scale,
  );
  NavigationRailThemeData rail = t.navigationRailTheme;
  if (rail.unselectedLabelTextStyle != null) {
    rail = rail.copyWith(
      unselectedLabelTextStyle: scaled(rail.unselectedLabelTextStyle),
    );
  }
  if (rail.selectedLabelTextStyle != null) {
    rail = rail.copyWith(
      selectedLabelTextStyle: scaled(rail.selectedLabelTextStyle),
    );
  }
  return t.copyWith(
    navigationBarTheme: t.navigationBarTheme.copyWith(
      labelTextStyle: WidgetStateProperty.all(
        scaled(t.navigationBarTheme.labelTextStyle?.resolve(<WidgetState>{})),
      ),
    ),
    navigationRailTheme: rail,
  );
}

/// Material 3 기본 슬라이더 트랙 높이(프리셋이 건드리지 않아 공통 기본값).
const double defaultSliderTrackHeight = 4;

/// 슬라이더 트랙(바) 높이를 [h]dp로 맞춘다(기본 4 = 현재 모습).
ThemeData withSliderTrackHeight(ThemeData t, double h) {
  if (h == defaultSliderTrackHeight) return t;
  return t.copyWith(sliderTheme: t.sliderTheme.copyWith(trackHeight: h));
}

/// 카드 바깥 여백을 [scale]배로 키운다(1.0이 기본 = 현재 모습).
/// Material 기본 카드 여백은 4dp.
ThemeData withCardMarginScale(ThemeData t, double scale) {
  if (scale == 1) return t;
  final EdgeInsetsGeometry g = t.cardTheme.margin ?? const EdgeInsets.all(4);
  final EdgeInsets m = g is EdgeInsets ? g : const EdgeInsets.all(4);
  return t.copyWith(
    cardTheme: t.cardTheme.copyWith(
      margin: EdgeInsets.only(
        left: m.left * scale,
        top: m.top * scale,
        right: m.right * scale,
        bottom: m.bottom * scale,
      ),
    ),
  );
}

/// 모서리 둥글기 [r]의 RoundedRectangleBorder를 만든다(기존 테두리 선은 유지).
RoundedRectangleBorder _roundedShape(ShapeBorder? s, double r) =>
    s is RoundedRectangleBorder
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(r),
            side: s.side,
          )
        : RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

/// [s]의 모서리 둥글기를 읽는다. RoundedRectangleBorder가 아니면 [fallback].
double _shapeRadius(ShapeBorder? s, double fallback) {
  if (s is RoundedRectangleBorder && s.borderRadius is BorderRadius) {
    return (s.borderRadius as BorderRadius).topLeft.x;
  }
  return fallback;
}

/// Material 3 기본 FAB 모서리 둥글기(프리셋이 FAB 모양을 건드리지 않아 공통 기본값).
const double defaultFabRadius = 16;

/// Material 3 기본 앱바 스크롤 그림자(프리셋이 건드리지 않아 공통 기본값).
const double defaultAppBarScrolledElevation = 3;

/// 프리셋이 기본으로 쓰는 스낵바 모서리 둥글기(설정 화면 표시용). classic은 Material 기본 4.
double presetSnackBarRadius(AppThemePreset p) =>
    _shapeRadius(buildLightTheme(p).snackBarTheme.shape, 4);

/// 프리셋이 기본으로 쓰는 FAB 모서리 둥글기(설정 화면 표시용).
double presetFabRadius(AppThemePreset p) => _shapeRadius(
  buildLightTheme(p).floatingActionButtonTheme.shape,
  defaultFabRadius,
);

/// 프리셋이 기본으로 쓰는 앱바 스크롤 시 그림자(설정 화면 표시용).
double presetAppBarScrolledElevation(AppThemePreset p) =>
    buildLightTheme(p).appBarTheme.scrolledUnderElevation ??
    defaultAppBarScrolledElevation;

/// 스낵바 모서리를 [r]로 맞춘다(테두리 선은 유지). 음수면 프리셋 기본값 유지(현재 모습).
ThemeData withSnackBarRadius(ThemeData t, double r) {
  if (r < 0) return t;
  return t.copyWith(
    snackBarTheme: t.snackBarTheme.copyWith(
      shape: _roundedShape(t.snackBarTheme.shape, r),
    ),
  );
}

/// FAB 모서리를 [r]로 맞춘다(테두리 선은 유지). 음수면 프리셋 기본값 유지(현재 모습).
ThemeData withFabRadius(ThemeData t, double r) {
  if (r < 0) return t;
  return t.copyWith(
    floatingActionButtonTheme: t.floatingActionButtonTheme.copyWith(
      shape: _roundedShape(t.floatingActionButtonTheme.shape, r),
    ),
  );
}

/// 앱바 아래 내용이 스크롤되어 가려질 때의 그림자를 [e]로 맞춘다.
/// 음수면 프리셋 기본값 유지(현재 모습).
ThemeData withAppBarScrolledElevation(ThemeData t, double e) {
  if (e < 0) return t;
  return t.copyWith(
    appBarTheme: t.appBarTheme.copyWith(scrolledUnderElevation: e),
  );
}

/// Material 3 기본 바텀시트 모서리 둥글기(프리셋이 건드리지 않아 공통 기본값).
const double defaultBottomSheetRadius = 28;

/// 프리셋이 기본으로 쓰는 칩 모서리 둥글기(설정 화면 표시용). M3 기본 8.
double presetChipRadius(AppThemePreset p) =>
    _shapeRadius(buildLightTheme(p).chipTheme.shape, 8);

/// 프리셋이 기본으로 쓰는 바텀시트 모서리 둥글기(설정 화면 표시용).
double presetBottomSheetRadius(AppThemePreset p) => _shapeRadius(
  buildLightTheme(p).bottomSheetTheme.shape,
  defaultBottomSheetRadius,
);

/// 프리셋이 기본으로 쓰는 내비게이션 바 그림자(설정 화면 표시용).
double presetNavBarElevation(AppThemePreset p) =>
    buildLightTheme(p).navigationBarTheme.elevation ?? 3;

/// 칩 모서리를 [r]로 맞춘다(테두리 선은 유지). 음수면 프리셋 기본값 유지(현재 모습).
ThemeData withChipRadius(ThemeData t, double r) {
  if (r < 0) return t;
  return t.copyWith(
    chipTheme: t.chipTheme.copyWith(shape: _roundedShape(t.chipTheme.shape, r)),
  );
}

/// 바텀시트 모서리를 [r]로 맞춘다(테두리 선은 유지). 음수면 프리셋 기본값 유지(현재 모습).
ThemeData withBottomSheetRadius(ThemeData t, double r) {
  if (r < 0) return t;
  return t.copyWith(
    bottomSheetTheme: t.bottomSheetTheme.copyWith(
      shape: _roundedShape(t.bottomSheetTheme.shape, r),
    ),
  );
}

/// 내비게이션 바 그림자를 [e]로 맞춘다. 음수면 프리셋 기본값 유지(현재 모습).
ThemeData withNavBarElevation(ThemeData t, double e) {
  if (e < 0) return t;
  return t.copyWith(
    navigationBarTheme: t.navigationBarTheme.copyWith(elevation: e),
  );
}

/// Material 3 기본 다이얼로그 모서리 둥글기(프리셋이 건드리지 않는 공통 기본값은 28).
const double defaultDialogRadius = 28;

/// Material 3 기본 스낵바 그림자(프리셋이 건드리지 않아 공통 기본값).
const double defaultSnackBarElevation = 6;

/// 프리셋이 기본으로 쓰는 다이얼로그 모서리 둥글기(설정 화면 표시용).
double presetDialogRadius(AppThemePreset p) => _shapeRadius(
  buildLightTheme(p).dialogTheme.shape,
  defaultDialogRadius,
);

/// 프리셋이 기본으로 쓰는 스낵바 그림자(설정 화면 표시용).
double presetSnackBarElevation(AppThemePreset p) =>
    buildLightTheme(p).snackBarTheme.elevation ?? defaultSnackBarElevation;

/// 다이얼로그 모서리를 [r]로 맞춘다(테두리 선은 유지). 음수면 프리셋 기본값 유지(현재 모습).
ThemeData withDialogRadius(ThemeData t, double r) {
  if (r < 0) return t;
  return t.copyWith(
    dialogTheme: t.dialogTheme.copyWith(
      shape: _roundedShape(t.dialogTheme.shape, r),
    ),
  );
}

/// 스낵바 그림자를 [e]로 맞춘다(모양·테두리·배경색은 유지). 음수면 프리셋 기본값 유지(현재 모습).
ThemeData withSnackBarElevation(ThemeData t, double e) {
  if (e < 0) return t;
  return t.copyWith(snackBarTheme: t.snackBarTheme.copyWith(elevation: e));
}

/// 탭 바 라벨 글자 크기를 [scale]배로 키운다(1.0이 기본 = 현재 모습).
/// Material TabBar가 쓰이지 않는 커스텀 상단 탭 바와 함께 쓰기 위해
/// tabBarTheme의 라벨 스타일도 함께 맞춘다.
ThemeData withTabLabelScale(ThemeData t, double scale) {
  if (scale == 1) return t;
  TextStyle scaled(TextStyle? s, double fallback) =>
      (s ?? TextStyle(fontSize: fallback)).copyWith(
        fontSize: (s?.fontSize ?? fallback) * scale,
      );
  return t.copyWith(
    tabBarTheme: t.tabBarTheme.copyWith(
      labelStyle: scaled(t.tabBarTheme.labelStyle, 14),
      unselectedLabelStyle: scaled(t.tabBarTheme.unselectedLabelStyle, 12),
    ),
  );
}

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

  /// 고대비: 대비 높은 색 스킴과 카드 테두리로 접근성을 높인다.
  highContrast,
}

/// 프리셋 표시 이름(설정 화면·선택 시트에서 쓴다).
String themePresetLabel(AppThemePreset p) => switch (p) {
  AppThemePreset.classic => tr('기본'),
  AppThemePreset.soft => tr('부드러움'),
  AppThemePreset.compact => tr('컴팩트'),
  AppThemePreset.vivid => tr('선명'),
  AppThemePreset.highContrast => tr('고대비'),
};

/// 프리셋 한 줄 설명(선택 시트에서 쓴다).
String themePresetDescription(AppThemePreset p) => switch (p) {
  AppThemePreset.classic => tr('익숙한 기본 모습 그대로'),
  AppThemePreset.soft => tr('둥근 카드와 은은한 배경 틴트'),
  AppThemePreset.compact => tr('촘촘한 여백으로 한 화면에 더 많이'),
  AppThemePreset.vivid => tr('밝은 배경과 진한 포인트 색'),
  AppThemePreset.highContrast => tr('높은 대비와 굵은 글자로 가독성 향상'),
};

/// 프리셋이 기본으로 쓰는 카드 모서리 둥글기(설정 화면에서 프리셋 기본값 표시에 쓴다).
double presetCardRadius(AppThemePreset p) => switch (p) {
  AppThemePreset.classic => 20,
  AppThemePreset.soft => 28,
  AppThemePreset.compact => 12,
  AppThemePreset.vivid => 16,
  AppThemePreset.highContrast => 20,
};

/// 프리셋이 기본으로 쓰는 카드·대화 상자 그림자 크기(설정 화면에서 프리셋 기본값 표시에 쓴다).
/// 기본 프리셋은 0이라 현재 모습 그대로다.
double presetCardElevation(AppThemePreset p) => switch (p) {
  AppThemePreset.classic => 0,
  AppThemePreset.soft => 2,
  AppThemePreset.compact => 0,
  AppThemePreset.vivid => 4,
  AppThemePreset.highContrast => 0,
};

/// 라이트 테마. [preset]/[seed]/[cardRadius]/[cardElevation]를 생략하면
/// 기본 프리셋·기본 시드·프리셋 기본 모서리·그림자(기존 호출 호환).
ThemeData buildLightTheme([
  AppThemePreset preset = AppThemePreset.classic,
  Color seed = kSeed,
  double? cardRadius,
  double? cardElevation,
]) => _presetTheme(preset, Brightness.light, seed, cardRadius, cardElevation);

/// 다크 테마. [preset]/[seed]/[cardRadius]/[cardElevation]를 생략하면
/// 기본 프리셋·기본 시드·프리셋 기본 모서리·그림자(기존 호출 호환).
ThemeData buildDarkTheme([
  AppThemePreset preset = AppThemePreset.classic,
  Color seed = kSeed,
  double? cardRadius,
  double? cardElevation,
]) => _presetTheme(preset, Brightness.dark, seed, cardRadius, cardElevation);

ThemeData _presetTheme(
  AppThemePreset preset,
  Brightness brightness,
  Color seed, [
  double? cardRadius,
  double? cardElevation,
]) {
  ThemeData t = switch (preset) {
    AppThemePreset.classic => _base(_seedScheme(seed, brightness)),
    AppThemePreset.soft => _softTheme(brightness, seed),
    AppThemePreset.compact => _compactTheme(brightness, seed),
    AppThemePreset.vivid => _vividTheme(brightness, seed),
    AppThemePreset.highContrast => _highContrastTheme(brightness, seed),
  };
  // cardRadius가 null이거나 음수면 프리셋 기본 모서리를 그대로 쓴다.
  if (cardRadius != null && cardRadius >= 0) {
    t = _withCornerRadius(t, cardRadius);
  }
  // cardElevation이 null이거나 음수면 프리셋 기본 그림자를 그대로 쓴다.
  if (cardElevation != null && cardElevation >= 0) {
    t = _withCardElevation(t, cardElevation);
  }
  return t;
}

/// 다크 테마의 배경 계열을 완전한 검정(AMOLED)으로 바꾼다.
/// 카드·대화 상자 등 표면 컴포넌트 색은 그대로 둬 검정 배경 위에서도 구분되게 한다.
ThemeData amoledDarkTheme(ThemeData t) => t.copyWith(
  scaffoldBackgroundColor: Colors.black,
  appBarTheme: t.appBarTheme.copyWith(backgroundColor: Colors.black),
  navigationBarTheme: t.navigationBarTheme.copyWith(
    backgroundColor: Colors.black,
  ),
  navigationRailTheme: t.navigationRailTheme.copyWith(
    backgroundColor: Colors.black,
  ),
);

/// 카드·대화 상자의 그림자 크기(입체감)를 [e]로 맞춘다(모양·테두리 선은 유지).
ThemeData _withCardElevation(ThemeData t, double e) => t.copyWith(
  cardTheme: t.cardTheme.copyWith(elevation: e),
  dialogTheme: t.dialogTheme.copyWith(elevation: e),
);

/// 카드·대화 상자·바텀시트 모서리를 [r]로 통일한다(테두리 선은 유지).
ThemeData _withCornerRadius(ThemeData t, double r) {
  RoundedRectangleBorder rounded(ShapeBorder? s) => s is RoundedRectangleBorder
      ? RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: s.side,
        )
      : RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
  return t.copyWith(
    cardTheme: t.cardTheme.copyWith(shape: rounded(t.cardTheme.shape)),
    dialogTheme: t.dialogTheme.copyWith(shape: rounded(t.dialogTheme.shape)),
    bottomSheetTheme: t.bottomSheetTheme.copyWith(
      shape: rounded(t.bottomSheetTheme.shape),
    ),
  );
}

ColorScheme _seedScheme(Color seed, Brightness brightness) =>
    ColorScheme.fromSeed(seedColor: seed, brightness: brightness);

/// 부드러움: 배경을 한 단계 틴트하고 카드·알약 표시를 더 둥글게 한다.
ThemeData _softTheme(Brightness brightness, Color seed) {
  final ColorScheme scheme = _seedScheme(seed, brightness);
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
      elevation: 2,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: background,
      indicatorColor: scheme.primary.withValues(alpha: 0.22),
      indicatorShape: const StadiumBorder(),
    ),
    dialogTheme: DialogThemeData(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// 컴팩트: 밀도를 조이고 카드를 각지게 해 한 화면에 더 많이 담는다.
ThemeData _compactTheme(Brightness brightness, Color seed) {
  final ThemeData base = _base(_seedScheme(seed, brightness));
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
    navigationRailTheme: base.navigationRailTheme.copyWith(
      backgroundColor: base.scaffoldBackgroundColor,
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: SnackBarThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    ),
  );
}

/// 선명: 가장 밝은 배경 대비를 주고 카드 색을 포인트톤으로 채운다.
ThemeData _vividTheme(Brightness brightness, Color seed) {
  final ColorScheme scheme = _seedScheme(seed, brightness);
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
      elevation: 4,
      color: scheme.secondaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: background,
      indicatorColor: scheme.primary.withValues(alpha: 0.32),
    ),
    dialogTheme: DialogThemeData(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    sliderTheme: SliderThemeData(trackHeight: 4),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant),
  );
}

/// 고대비: 대비 높은 색 스킴·카드/대화 상자 테두리·뚜렷한 구분선.
ThemeData _highContrastTheme(Brightness brightness, Color seed) {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    contrastLevel: 1.0,
  );
  final Color background = scheme.surface;
  final ThemeData base = _base(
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
      indicatorColor: scheme.primary.withValues(alpha: 0.5),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerHigh.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outline),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: background,
      indicatorColor: scheme.primary.withValues(alpha: 0.5),
      indicatorShape: const StadiumBorder(),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.inverseSurface,
    ),
    dividerTheme: DividerThemeData(color: scheme.outline),
  );
  return base.copyWith(
    // 글자를 한 단계 굵게 해 가독성을 더 높인다.
    textTheme: _bolderTextTheme(base.textTheme),
  );
}

/// 모든 텍스트 스타일의 굵기를 한 단계 올린 텍스트 테마(고대비용).
TextTheme _bolderTextTheme(TextTheme t) {
  TextStyle? bump(TextStyle? s) {
    // 한 단계 굵게 한다(최대 w900). FontWeight.values[i]의 값은 (i + 1) * 100.
    final int cur = s?.fontWeight?.value ?? FontWeight.w400.value;
    final int next = (cur < 800 ? cur + 100 : 900) ~/ 100 - 1;
    return s?.copyWith(fontWeight: FontWeight.values[next]);
  }
  return t.copyWith(
    displayLarge: bump(t.displayLarge),
    displayMedium: bump(t.displayMedium),
    displaySmall: bump(t.displaySmall),
    headlineLarge: bump(t.headlineLarge),
    headlineMedium: bump(t.headlineMedium),
    headlineSmall: bump(t.headlineSmall),
    titleLarge: bump(t.titleLarge),
    titleMedium: bump(t.titleMedium),
    titleSmall: bump(t.titleSmall),
    bodyLarge: bump(t.bodyLarge),
    bodyMedium: bump(t.bodyMedium),
    bodySmall: bump(t.bodySmall),
    labelLarge: bump(t.labelLarge),
    labelMedium: bump(t.labelMedium),
    labelSmall: bump(t.labelSmall),
  );
}

/// 공통 테마 뼈대. 변형 프리셋은 컴포넌트 테마를 갈아 끼워 모양을 바꾼다.
ThemeData _base(
  ColorScheme scheme, {
  Color? scaffold,
  AppBarTheme? appBarTheme,
  NavigationBarThemeData? navigationBarTheme,
  CardThemeData? cardTheme,
  NavigationRailThemeData? navigationRailTheme,
  DialogThemeData? dialogTheme,
  BottomSheetThemeData? bottomSheetTheme,
  SnackBarThemeData? snackBarTheme,
  SliderThemeData? sliderTheme,
  DividerThemeData? dividerTheme,
}) {
  final Color background = scaffold ?? scheme.surface;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    navigationRailTheme: navigationRailTheme,
    dialogTheme: dialogTheme,
    bottomSheetTheme: bottomSheetTheme,
    snackBarTheme: snackBarTheme,
    sliderTheme: sliderTheme,
    dividerTheme: dividerTheme,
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
