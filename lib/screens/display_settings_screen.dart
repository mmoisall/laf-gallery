import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/folder_prefs_store.dart';
import '../data/settings_store.dart';
import '../theme.dart';
import '../widgets/breakpoints.dart';
import '../widgets/settings_controls.dart';
import '../widgets/shell_insets.dart';

/// 보이는 방식(테마·탭·탐색기·폴더·리더·미리보기)을 모아 둔 표시 설정 화면.
///
/// 모바일에서는 섹션을 위에서 아래로 이어 붙인 단순 목록이고, 확장 폭에서는
/// 왼쪽 섹션 목록 + 오른쪽 옵션의 두 단으로 나눈다. 값은 [SettingsStore]의
/// 기존 키를 그대로 쓰므로 저장/복원 동작은 바뀌지 않는다.
class DisplaySettingsScreen extends StatefulWidget {
  /// null이면 전체 섹션, 값이 있으면 그 섹션만 연다.
  /// (Settings의 분류 링크는 해당 섹션만 연다.)
  final int? initialSection;

  const DisplaySettingsScreen({super.key, this.initialSection});

  @override
  State<DisplaySettingsScreen> createState() => _DisplaySettingsScreenState();
}

class _DisplaySettingsScreenState extends State<DisplaySettingsScreen> {
  static const List<String> _sectionIds = <String>[
    'screen',
    'tabs',
    'explorer',
    'folders',
    'reader',
    'video',
    'previews',
  ];

  late int _section;

  @override
  void initState() {
    super.initState();
    _section = (widget.initialSection ?? 0).clamp(0, _sectionIds.length - 1);
  }

  static String _sectionTitle(String id) => switch (id) {
    'screen' => tr('화면'),
    'tabs' => tr('탭 구성'),
    'explorer' => tr('탐색기(갤러리모드)'),
    'folders' => tr('폴더별 설정'),
    'reader' => tr('리딩(리더)'),
    'video' => tr('동영상'),
    _ => tr('미리보기'),
  };

  static String _themeLabel(ThemeMode m) => switch (m) {
    ThemeMode.system => tr('시스템'),
    ThemeMode.light => tr('라이트'),
    ThemeMode.dark => tr('다크'),
  };

  static String _photoLabelLabel(PhotoLabel v) => switch (v) {
    PhotoLabel.none => tr('표시 안 함'),
    PhotoLabel.time => tr('시간'),
    PhotoLabel.name => tr('이름'),
  };

  static double _sensitivitySliderValue(double percent) =>
      ((math.log(percent) / math.ln10 + 2) / 4).clamp(0.0, 1.0);

  static double _sensitivityFromSlider(double value) =>
      math.pow(10, -2 + 4 * value).toDouble();

  static String _scrubberCurveLabel(int index) => switch (index) {
    0 => tr('지수(권장)'),
    1 => tr('제곱'),
    _ => tr('세제곱'),
  };

  static String _sensitivityLabel(double percent) =>
      '${percent.toStringAsFixed(percent < 1 ? 2 : (percent < 10 ? 1 : 0))}%';

  /// 종류별 라벨 감춤 단계 문구.
  static String _limitText(int columns) =>
      columns == 0 ? tr('제한 없음') : '$columns${tr('열')}${tr(' 이상')}';

  static String _explorerRootLabel(ExplorerRootMode v) => switch (v) {
    ExplorerRootMode.localRoot => tr('내장 저장소 루트'),
    ExplorerRootMode.devicePhotos => tr('기기 사진 전체'),
    ExplorerRootMode.lastView => tr('마지막에 보던 위치'),
  };

  static String _tabLabel(String id) => switch (id) {
    AppTab.home => tr('홈'),
    AppTab.explorer => tr('탐색기'),
    AppTab.history => tr('히스토리'),
    AppTab.favorites => tr('즐겨찾기'),
    AppTab.custom => tr('커스텀'),
    _ => id,
  };

  static List<String> _swap(List<String> order, String a, String b) {
    final List<String> out = <String>[...order];
    final int ia = out.indexOf(a);
    final int ib = out.indexOf(b);
    if (ia < 0 || ib < 0) return out;
    out[ia] = b;
    out[ib] = a;
    return out;
  }

  List<Widget> _screenSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickChoice(
            icon: Icons.brightness_6_outlined,
            title: tr('테마'),
            value: _themeLabel(s.themeMode),
            info: tr('시스템은 기기 설정을 따르고, 라이트/다크는 앱에 고정합니다.'),
            onTap: () async {
              final ThemeMode? v = await showSettingsChoiceSheet<ThemeMode>(
                context,
                title: tr('테마'),
                selected: s.themeMode,
                options: <(ThemeMode, String)>[
                  for (final ThemeMode v in ThemeMode.values)
                    (v, _themeLabel(v)),
                ],
              );
              if (v != null) s.setThemeMode(v);
            },
          ),
          SettingsQuickChoice(
            icon: Icons.style_outlined,
            title: tr('테마 스타일'),
            value: themePresetLabel(s.themePreset),
            info: tr('색·글자·카드 모양 묶음입니다. 밝기(시스템/라이트/다크)와 함께 적용됩니다.'),
            onTap: () async {
              final AppThemePreset? v = await _showThemePresetSheet(
                context,
                selected: s.themePreset,
                seed: scaleSeedLightness(
                  scaleSeedSaturation(
                    seedColorAt(s.themeSeed),
                    s.seedSaturation,
                  ),
                  s.seedLightness,
                ),
                cardRadius: s.cardRadius >= 0 ? s.cardRadius : null,
                cardElevation: s.cardElevation >= 0 ? s.cardElevation : null,
                bgTint: s.bgTint,
              );
              if (v != null) s.setThemePreset(v);
            },
          ),
          SettingsQuickChoice(
            icon: Icons.palette_outlined,
            title: tr('강조 색'),
            value: seedColorLabel(s.themeSeed),
            info: tr('포인트 색과 아이콘 색이 바뀝니다. 모든 테마 스타일과 함께 적용됩니다.'),
            onTap: () async {
              final int? v = await _showSeedColorSheet(
                context,
                selected: s.themeSeed,
              );
              if (v != null) s.setThemeSeed(v);
            },
          ),
          SettingsQuickToggle(
            key: const Key('theme_animation_toggle'),
            icon: Icons.animation_outlined,
            title: tr('테마 전환 애니메이션'),
            value: s.themeAnimation ? tr('켜짐') : tr('꺼짐'),
            on: s.themeAnimation,
            info: tr('밝기·스타일·강조 색을 바꿀 때 색이 부드럽게 이어집니다.'),
            onTap: () => s.setThemeAnimation(!s.themeAnimation),
          ),
          SettingsQuickToggle(
            key: const Key('card_radius_preset_toggle'),
            icon: Icons.rounded_corner_outlined,
            title: tr('카드 모서리 프리셋 기본값'),
            value: s.cardRadius < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.cardRadius < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 기본 모서리를 따릅니다.'),
            onTap: () => s.setCardRadius(
              // 꺼질 때는 현재 프리셋의 기본 모서리로 시작해 모습이 뛰지 않게 한다.
              s.cardRadius < 0 ? presetCardRadius(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('card_elevation_preset_toggle'),
            icon: Icons.layers_outlined,
            title: tr('카드 그림자 프리셋 기본값'),
            value: s.cardElevation < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.cardElevation < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 기본 그림자를 따릅니다.'),
            onTap: () => s.setCardElevation(
              // 꺼질 때는 현재 프리셋의 기본 그림자로 시작해 모습이 뛰지 않게 한다.
              s.cardElevation < 0 ? presetCardElevation(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('nav_height_preset_toggle'),
            icon: Icons.height_outlined,
            title: tr('내비게이션 바 높이 프리셋 기본값'),
            value: s.navBarHeight < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.navBarHeight < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 기본 높이를 따릅니다.'),
            onTap: () => s.setNavBarHeight(
              // 꺼질 때는 현재 프리셋의 기본 높이로 시작해 모습이 뛰지 않게 한다.
              s.navBarHeight < 0 ? presetNavBarHeight(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('button_radius_default_toggle'),
            icon: Icons.smart_button_outlined,
            title: tr('버튼 모서리 기본값'),
            value: s.buttonRadius < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.buttonRadius < 0,
            info: tr('켜져 있으면 버튼의 기본 모서리를 따릅니다.'),
            onTap: () => s.setButtonRadius(
              // 꺼질 때는 기본 모서리로 시작해 모습이 뛰지 않게 한다.
              s.buttonRadius < 0 ? defaultButtonRadius : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('dividers_toggle'),
            icon: Icons.horizontal_rule_outlined,
            title: tr('구분선 표시'),
            value: s.showDividers ? tr('켜짐') : tr('꺼짐'),
            on: s.showDividers,
            info: tr('목록과 설정 항목 사이의 가로 선을 표시합니다.'),
            onTap: () => s.setShowDividers(!s.showDividers),
          ),
          SettingsQuickToggle(
            key: const Key('appbar_height_preset_toggle'),
            icon: Icons.vertical_align_top_outlined,
            title: tr('앱바 높이 프리셋 기본값'),
            value: s.appBarHeight < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.appBarHeight < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 기본 높이를 따릅니다.'),
            onTap: () => s.setAppBarHeight(
              // 꺼질 때는 현재 프리셋의 기본 높이로 시작해 모습이 뛰지 않게 한다.
              s.appBarHeight < 0 ? presetAppBarHeight(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('appbar_title_preset_toggle'),
            icon: Icons.title_outlined,
            title: tr('앱바 제목 크기 프리셋 기본값'),
            value: s.appBarTitleSize < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.appBarTitleSize < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 기본 제목 크기를 따릅니다.'),
            onTap: () => s.setAppBarTitleSize(
              // 꺼질 때는 현재 프리셋의 기본 크기로 시작해 모습이 뛰지 않게 한다.
              s.appBarTitleSize < 0 ? presetAppBarTitleSize(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('snackbar_radius_preset_toggle'),
            icon: Icons.chat_bubble_outline,
            title: tr('스낵바 모서리 프리셋 기본값'),
            value: s.snackBarRadius < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.snackBarRadius < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 스낵바 기본 모서리를 따릅니다.'),
            onTap: () => s.setSnackBarRadius(
              // 꺼질 때는 현재 프리셋의 기본 모서리로 시작해 모습이 뛰지 않게 한다.
              s.snackBarRadius < 0 ? presetSnackBarRadius(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('fab_radius_preset_toggle'),
            icon: Icons.add_circle_outline,
            title: tr('FAB 모서리 프리셋 기본값'),
            value: s.fabRadius < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.fabRadius < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 FAB 기본 모서리를 따릅니다.'),
            onTap: () => s.setFabRadius(
              // 꺼질 때는 현재 프리셋의 기본 모서리로 시작해 모습이 뛰지 않게 한다.
              s.fabRadius < 0 ? presetFabRadius(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('appbar_scrolled_elevation_preset_toggle'),
            icon: Icons.layers_outlined,
            title: tr('앱바 스크롤 그림자 프리셋 기본값'),
            value: s.appBarScrolledElevation < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.appBarScrolledElevation < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 기본 스크롤 그림자를 따릅니다.'),
            onTap: () => s.setAppBarScrolledElevation(
              // 꺼질 때는 현재 프리셋의 기본 그림자로 시작해 모습이 뛰지 않게 한다.
              s.appBarScrolledElevation < 0
                  ? presetAppBarScrolledElevation(s.themePreset)
                  : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('chip_radius_preset_toggle'),
            icon: Icons.label_outline,
            title: tr('칩 모서리 프리셋 기본값'),
            value: s.chipRadius < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.chipRadius < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 칩 기본 모서리를 따릅니다.'),
            onTap: () => s.setChipRadius(
              // 꺼질 때는 현재 프리셋의 기본 모서리로 시작해 모습이 뛰지 않게 한다.
              s.chipRadius < 0 ? presetChipRadius(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('bottomsheet_radius_preset_toggle'),
            icon: Icons.vertical_align_bottom,
            title: tr('바텀시트 모서리 프리셋 기본값'),
            value: s.bottomSheetRadius < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.bottomSheetRadius < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 바텀시트 기본 모서리를 따릅니다.'),
            onTap: () => s.setBottomSheetRadius(
              // 꺼질 때는 현재 프리셋의 기본 모서리로 시작해 모습이 뛰지 않게 한다.
              s.bottomSheetRadius < 0
                  ? presetBottomSheetRadius(s.themePreset)
                  : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('navbar_elevation_preset_toggle'),
            icon: Icons.border_bottom,
            title: tr('내비게이션 바 그림자 프리셋 기본값'),
            value: s.navBarElevation < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.navBarElevation < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 기본 내비게이션 바 그림자를 따릅니다.'),
            onTap: () => s.setNavBarElevation(
              // 꺼질 때는 현재 프리셋의 기본 그림자로 시작해 모습이 뛰지 않게 한다.
              s.navBarElevation < 0 ? presetNavBarElevation(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('dialog_radius_preset_toggle'),
            icon: Icons.rectangle_outlined,
            title: tr('다이얼로그 모서리 프리셋 기본값'),
            value: s.dialogRadius < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.dialogRadius < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 다이얼로그 기본 모서리를 따릅니다.'),
            onTap: () => s.setDialogRadius(
              // 꺼질 때는 현재 프리셋의 기본 모서리로 시작해 모습이 뛰지 않게 한다.
              s.dialogRadius < 0 ? presetDialogRadius(s.themePreset) : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('snackbar_elevation_preset_toggle'),
            icon: Icons.mode_comment_outlined,
            title: tr('스낵바 그림자 프리셋 기본값'),
            value: s.snackBarElevation < 0 ? tr('켜짐') : tr('꺼짐'),
            on: s.snackBarElevation < 0,
            info: tr('켜져 있으면 선택한 테마 스타일의 기본 스낵바 그림자를 따릅니다.'),
            onTap: () => s.setSnackBarElevation(
              // 꺼질 때는 현재 프리셋의 기본 그림자로 시작해 모습이 뛰지 않게 한다.
              s.snackBarElevation < 0
                  ? presetSnackBarElevation(s.themePreset)
                  : -1,
            ),
          ),
          SettingsQuickToggle(
            key: const Key('card_border_toggle'),
            icon: Icons.check_box_outline_blank,
            title: tr('카드 테두리 표시'),
            value: s.cardBorder ? tr('켜짐') : tr('꺼짐'),
            on: s.cardBorder,
            info: tr('카드에 옅은 테두리 선을 표시합니다.'),
            onTap: () => s.setCardBorder(!s.cardBorder),
          ),
          SettingsQuickToggle(
            key: const Key('dark_amoled_toggle'),
            icon: Icons.contrast_outlined,
            title: tr('다크 모드 완전한 검정'),
            value: s.darkAmoled ? tr('켜짐') : tr('꺼짐'),
            on: s.darkAmoled,
            info: tr('다크 모드에서 배경을 완전한 검정으로 바꿔 OLED 화면의 배터리를 아낍니다.'),
            onTap: () => s.setDarkAmoled(!s.darkAmoled),
          ),
          SettingsQuickChoice(
            key: const Key('nav_indicator_choice'),
            icon: Icons.navigation_outlined,
            title: tr('내비게이션 표시 모양'),
            value: navIndicatorShapeLabel(s.navIndicatorShape),
            info: tr('아래 탭 바와 옆 레일의 선택 표시 모양입니다.'),
            onTap: () async {
              final NavIndicatorShape? v =
                  await showSettingsChoiceSheet<NavIndicatorShape>(
                    context,
                    title: tr('내비게이션 표시 모양'),
                    selected: s.navIndicatorShape,
                    options: <(NavIndicatorShape, String)>[
                      for (final NavIndicatorShape v in NavIndicatorShape.values)
                        (v, navIndicatorShapeLabel(v)),
                    ],
                  );
              if (v != null) s.setNavIndicatorShape(v);
            },
          ),
          SettingsQuickChoice(
            key: const Key('nav_label_choice'),
            icon: Icons.short_text_outlined,
            title: tr('내비게이션 라벨 표시'),
            value: navLabelBehaviorLabel(s.navLabelBehavior),
            info: tr('아래 탭 바와 옆 레일의 글자 표시 방식입니다.'),
            onTap: () async {
              final NavLabelBehavior? v =
                  await showSettingsChoiceSheet<NavLabelBehavior>(
                    context,
                    title: tr('내비게이션 라벨 표시'),
                    selected: s.navLabelBehavior,
                    options: <(NavLabelBehavior, String)>[
                      for (final NavLabelBehavior v in NavLabelBehavior.values)
                        (v, navLabelBehaviorLabel(v)),
                    ],
                  );
              if (v != null) s.setNavLabelBehavior(v);
            },
          ),
          SettingsQuickToggle(
            key: const Key('ripple_toggle'),
            icon: Icons.water_drop,
            title: tr('터치 효과(리플)'),
            value: s.ripple ? tr('켜짐') : tr('꺼짐'),
            on: s.ripple,
            info: tr('탭할 때 퍼지는 물결 효과를 켜고 끕니다.'),
            onTap: () => s.setRipple(!s.ripple),
          ),
        ],
      ),
      SettingsSliderRow(
        key: const Key('ui_text_scale_slider'),
        icon: Icons.text_fields,
        title: tr('UI 글자 크기'),
        valueText: '${(s.uiTextScale * 100).round()}%',
        value: s.uiTextScale,
        min: 0.8,
        max: 1.3,
        divisions: 10,
        sliderLabel: tr('UI 글자 크기'),
        hint: tr('앱 안의 모든 글자 크기를 키우거나 줄입니다.'),
        onChanged: s.setUiTextScale,
      ),
      SettingsSliderRow(
        key: const Key('card_radius_slider'),
        icon: Icons.rounded_corner,
        title: tr('카드 모서리 둥글기'),
        valueText: s.cardRadius < 0
            ? tr('프리셋 기본')
            : '${s.cardRadius.round()}',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.cardRadius < 0 ? presetCardRadius(s.themePreset) : s.cardRadius,
        min: 0,
        max: 28,
        divisions: 28,
        sliderLabel: tr('카드 모서리 둥글기'),
        hint: tr('카드·대화 상자·바텀시트 모서리의 둥글기를 조절합니다.'),
        onChanged: s.cardRadius < 0 ? null : s.setCardRadius,
      ),
      SettingsSliderRow(
        key: const Key('seed_saturation_slider'),
        icon: Icons.water_drop_outlined,
        title: tr('강조 색 채도'),
        valueText: '${(s.seedSaturation * 100).round()}%',
        value: s.seedSaturation,
        min: 0.4,
        max: 1.6,
        divisions: 12,
        sliderLabel: tr('강조 색 채도'),
        hint: tr('강조 색의 선명도를 조절합니다. 100%가 원래 색입니다.'),
        onChanged: s.setSeedSaturation,
      ),
      SettingsSliderRow(
        key: const Key('card_elevation_slider'),
        icon: Icons.filter_none_outlined,
        title: tr('카드 그림자'),
        valueText: s.cardElevation < 0
            ? tr('프리셋 기본')
            : '${s.cardElevation.round()}',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.cardElevation < 0
            ? presetCardElevation(s.themePreset)
            : s.cardElevation,
        min: 0,
        max: 8,
        divisions: 8,
        sliderLabel: tr('카드 그림자'),
        hint: tr('카드·대화 상자의 입체감(그림자 크기)을 조절합니다.'),
        onChanged: s.cardElevation < 0 ? null : s.setCardElevation,
      ),
      SettingsSliderRow(
        key: const Key('bg_tint_slider'),
        icon: Icons.format_color_fill_outlined,
        title: tr('배경 틴트'),
        valueText: '${(s.bgTint * 100).round()}%',
        value: s.bgTint,
        min: 0,
        max: 0.12,
        divisions: 12,
        sliderLabel: tr('배경 틴트'),
        hint: tr('배경을 강조 색으로 살짝 물들입니다. 0%가 원래 배경입니다.'),
        onChanged: s.setBgTint,
      ),
      SettingsSliderRow(
        key: const Key('seed_lightness_slider'),
        icon: Icons.brightness_6_outlined,
        title: tr('강조 색 밝기'),
        valueText: '${(s.seedLightness * 100).round()}%',
        value: s.seedLightness,
        min: 0.7,
        max: 1.3,
        divisions: 12,
        sliderLabel: tr('강조 색 밝기'),
        hint: tr('강조 색의 밝기를 조절합니다. 100%가 원래 색입니다.'),
        onChanged: s.setSeedLightness,
      ),
      SettingsSliderRow(
        key: const Key('icon_scale_slider'),
        icon: Icons.photo_size_select_small_outlined,
        title: tr('아이콘 크기'),
        valueText: '${(s.iconScale * 100).round()}%',
        value: s.iconScale,
        min: 0.8,
        max: 1.3,
        divisions: 10,
        sliderLabel: tr('아이콘 크기'),
        hint: tr('앱 안의 모든 아이콘 크기를 키우거나 줄입니다. 100%가 원래 크기입니다.'),
        onChanged: s.setIconScale,
      ),
      SettingsSliderRow(
        key: const Key('density_slider'),
        icon: Icons.density_medium_outlined,
        title: tr('UI 밀도'),
        valueText: s.density == 0
            ? tr('기본')
            : (s.density > 0 ? '+${s.density}' : '${s.density}'),
        value: s.density,
        min: -2,
        max: 2,
        divisions: 8,
        sliderLabel: tr('UI 밀도'),
        hint: tr('목록과 버튼의 여백을 조밀하게(-) 또는 여유롭게(+) 합니다. 0이 현재 모습입니다.'),
        onChanged: s.setDensity,
      ),
      SettingsSliderRow(
        key: const Key('nav_height_slider'),
        icon: Icons.height_outlined,
        title: tr('내비게이션 바 높이'),
        valueText: s.navBarHeight < 0
            ? tr('프리셋 기본')
            : '${s.navBarHeight.round()}dp',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.navBarHeight < 0
            ? presetNavBarHeight(s.themePreset)
            : s.navBarHeight,
        min: 56,
        max: 96,
        divisions: 8,
        sliderLabel: tr('내비게이션 바 높이'),
        hint: tr('아래 탭 바의 높이를 조절합니다.'),
        onChanged: s.navBarHeight < 0 ? null : s.setNavBarHeight,
      ),
      SettingsSliderRow(
        key: const Key('button_radius_slider'),
        icon: Icons.smart_button_outlined,
        title: tr('버튼 모서리 둥글기'),
        valueText: s.buttonRadius < 0
            ? tr('기본')
            : '${s.buttonRadius.round()}',
        // 기본 모드에서는 기본값을 보여 주고 슬라이더는 비활성화한다.
        value: s.buttonRadius < 0 ? defaultButtonRadius : s.buttonRadius,
        min: 0,
        max: 28,
        divisions: 28,
        sliderLabel: tr('버튼 모서리 둥글기'),
        hint: tr('버튼의 모서리 둥글기를 조절합니다.'),
        onChanged: s.buttonRadius < 0 ? null : s.setButtonRadius,
      ),
      SettingsSliderRow(
        key: const Key('appbar_height_slider'),
        icon: Icons.vertical_align_top_outlined,
        title: tr('앱바 높이'),
        valueText: s.appBarHeight < 0
            ? tr('프리셋 기본')
            : '${s.appBarHeight.round()}dp',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.appBarHeight < 0
            ? presetAppBarHeight(s.themePreset)
            : s.appBarHeight,
        min: 48,
        max: 96,
        divisions: 12,
        sliderLabel: tr('앱바 높이'),
        hint: tr('상단 앱 바의 높이를 조절합니다.'),
        onChanged: s.appBarHeight < 0 ? null : s.setAppBarHeight,
      ),
      SettingsSliderRow(
        key: const Key('appbar_title_slider'),
        icon: Icons.title_outlined,
        title: tr('앱바 제목 크기'),
        valueText: s.appBarTitleSize < 0
            ? tr('프리셋 기본')
            : '${s.appBarTitleSize.round()}',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.appBarTitleSize < 0
            ? presetAppBarTitleSize(s.themePreset)
            : s.appBarTitleSize,
        min: 16,
        max: 30,
        divisions: 14,
        sliderLabel: tr('앱바 제목 크기'),
        hint: tr('상단 앱 바 제목 글자 크기를 조절합니다.'),
        onChanged: s.appBarTitleSize < 0 ? null : s.setAppBarTitleSize,
      ),
      SettingsSliderRow(
        key: const Key('nav_label_scale_slider'),
        icon: Icons.short_text,
        title: tr('내비게이션 라벨 크기'),
        valueText: '${(s.navLabelScale * 100).round()}%',
        value: s.navLabelScale,
        min: 0.7,
        max: 1.3,
        divisions: 12,
        sliderLabel: tr('내비게이션 라벨 크기'),
        hint: tr('아래 탭 바와 내비게이션 레일의 글자 크기를 조절합니다. 100%가 원래 크기입니다.'),
        onChanged: s.setNavLabelScale,
      ),
      SettingsSliderRow(
        key: const Key('tab_label_scale_slider'),
        icon: Icons.text_fields,
        title: tr('탭 라벨 크기'),
        valueText: '${(s.tabLabelScale * 100).round()}%',
        value: s.tabLabelScale,
        min: 0.7,
        max: 1.3,
        divisions: 12,
        sliderLabel: tr('탭 라벨 크기'),
        hint: tr('상단 탭 바의 글자 크기를 조절합니다. 100%가 원래 크기입니다.'),
        onChanged: s.setTabLabelScale,
      ),
      SettingsSliderRow(
        key: const Key('slider_track_height_slider'),
        icon: Icons.linear_scale,
        title: tr('슬라이더 트랙 높이'),
        valueText: '${s.sliderTrackHeight.round()}dp',
        value: s.sliderTrackHeight,
        min: 2,
        max: 8,
        divisions: 6,
        sliderLabel: tr('슬라이더 트랙 높이'),
        hint: tr('슬라이더의 바(트랙) 두께를 조절합니다. 4dp가 현재 모습입니다.'),
        onChanged: s.setSliderTrackHeight,
      ),
      SettingsSliderRow(
        key: const Key('card_margin_scale_slider'),
        icon: Icons.margin,
        title: tr('카드 여백'),
        valueText: '${(s.cardMarginScale * 100).round()}%',
        value: s.cardMarginScale,
        min: 0.8,
        max: 1.3,
        divisions: 10,
        sliderLabel: tr('카드 여백'),
        hint: tr('카드 바깥 여백(간격)을 키우거나 줄입니다. 100%가 원래 여백입니다.'),
        onChanged: s.setCardMarginScale,
      ),
      SettingsSliderRow(
        key: const Key('snackbar_radius_slider'),
        icon: Icons.chat_bubble_outline,
        title: tr('스낵바 모서리 둥글기'),
        valueText: s.snackBarRadius < 0
            ? tr('프리셋 기본')
            : '${s.snackBarRadius.round()}',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.snackBarRadius < 0
            ? presetSnackBarRadius(s.themePreset)
            : s.snackBarRadius,
        min: 0,
        max: 28,
        divisions: 28,
        sliderLabel: tr('스낵바 모서리 둥글기'),
        hint: tr('하단 알림 바(스낵바)의 모서리 둥글기를 조절합니다.'),
        onChanged: s.snackBarRadius < 0 ? null : s.setSnackBarRadius,
      ),
      SettingsSliderRow(
        key: const Key('fab_radius_slider'),
        icon: Icons.add_circle_outline,
        title: tr('FAB 모서리 둥글기'),
        valueText: s.fabRadius < 0
            ? tr('프리셋 기본')
            : '${s.fabRadius.round()}',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.fabRadius < 0 ? presetFabRadius(s.themePreset) : s.fabRadius,
        min: 0,
        max: 28,
        divisions: 28,
        sliderLabel: tr('FAB 모서리 둥글기'),
        hint: tr('플로팅 액션 버튼의 모서리 둥글기를 조절합니다.'),
        onChanged: s.fabRadius < 0 ? null : s.setFabRadius,
      ),
      SettingsSliderRow(
        key: const Key('appbar_scrolled_elevation_slider'),
        icon: Icons.layers_outlined,
        title: tr('앱바 스크롤 그림자'),
        valueText: s.appBarScrolledElevation < 0
            ? tr('프리셋 기본')
            : '${s.appBarScrolledElevation.round()}dp',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.appBarScrolledElevation < 0
            ? presetAppBarScrolledElevation(s.themePreset)
            : s.appBarScrolledElevation,
        min: 0,
        max: 8,
        divisions: 8,
        sliderLabel: tr('앱바 스크롤 그림자'),
        hint: tr('스크롤 시 앱바 아래로 내용이 비칠 때의 그림자 크기입니다.'),
        onChanged: s.appBarScrolledElevation < 0
            ? null
            : s.setAppBarScrolledElevation,
      ),
      SettingsSliderRow(
        key: const Key('chip_radius_slider'),
        icon: Icons.label_outline,
        title: tr('칩 모서리 둥글기'),
        valueText: s.chipRadius < 0 ? tr('프리셋 기본') : '${s.chipRadius.round()}',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.chipRadius < 0 ? presetChipRadius(s.themePreset) : s.chipRadius,
        min: 0,
        max: 28,
        divisions: 28,
        sliderLabel: tr('칩 모서리 둥글기'),
        hint: tr('칩(필터·태그)의 모서리 둥글기를 조절합니다.'),
        onChanged: s.chipRadius < 0 ? null : s.setChipRadius,
      ),
      SettingsSliderRow(
        key: const Key('bottomsheet_radius_slider'),
        icon: Icons.vertical_align_bottom,
        title: tr('바텀시트 모서리 둥글기'),
        valueText: s.bottomSheetRadius < 0
            ? tr('프리셋 기본')
            : '${s.bottomSheetRadius.round()}',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.bottomSheetRadius < 0
            ? presetBottomSheetRadius(s.themePreset)
            : s.bottomSheetRadius,
        min: 0,
        max: 32,
        divisions: 32,
        sliderLabel: tr('바텀시트 모서리 둥글기'),
        hint: tr('하단에서 올라오는 시트(바텀시트)의 모서리 둥글기를 조절합니다.'),
        onChanged: s.bottomSheetRadius < 0 ? null : s.setBottomSheetRadius,
      ),
      SettingsSliderRow(
        key: const Key('navbar_elevation_slider'),
        icon: Icons.border_bottom,
        title: tr('내비게이션 바 그림자'),
        valueText: s.navBarElevation < 0
            ? tr('프리셋 기본')
            : '${s.navBarElevation.round()}dp',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.navBarElevation < 0
            ? presetNavBarElevation(s.themePreset)
            : s.navBarElevation,
        min: 0,
        max: 8,
        divisions: 8,
        sliderLabel: tr('내비게이션 바 그림자'),
        hint: tr('하단 내비게이션 바의 그림자(입체감) 크기입니다.'),
        onChanged: s.navBarElevation < 0 ? null : s.setNavBarElevation,
      ),
      SettingsSliderRow(
        key: const Key('dialog_radius_slider'),
        icon: Icons.rectangle_outlined,
        title: tr('다이얼로그 모서리 둥글기'),
        valueText: s.dialogRadius < 0 ? tr('프리셋 기본') : '${s.dialogRadius.round()}',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.dialogRadius < 0 ? presetDialogRadius(s.themePreset) : s.dialogRadius,
        min: 0,
        max: 36,
        divisions: 36,
        sliderLabel: tr('다이얼로그 모서리 둥글기'),
        hint: tr('대화 상자(다이얼로그)의 모서리 둥글기를 조절합니다.'),
        onChanged: s.dialogRadius < 0 ? null : s.setDialogRadius,
      ),
      SettingsSliderRow(
        key: const Key('snackbar_elevation_slider'),
        icon: Icons.mode_comment_outlined,
        title: tr('스낵바 그림자'),
        valueText: s.snackBarElevation < 0
            ? tr('프리셋 기본')
            : '${s.snackBarElevation.round()}dp',
        // 프리셋 기본 모드에서는 현재 프리셋 값을 보여 주고 슬라이더는 비활성화한다.
        value: s.snackBarElevation < 0
            ? presetSnackBarElevation(s.themePreset)
            : s.snackBarElevation,
        min: 0,
        max: 12,
        divisions: 12,
        sliderLabel: tr('스낵바 그림자'),
        hint: tr('하단에 잠깐 나타나는 알림(스낵바)의 그림자(입체감) 크기입니다.'),
        onChanged: s.snackBarElevation < 0 ? null : s.setSnackBarElevation,
      ),
    ];
  }

  /// 강조 색(시드) 선택 시트. 색 견본을 격자로 보여 준다.
  Future<int?> _showSeedColorSheet(
    BuildContext context, {
    required int selected,
  }) {
    return showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('강조 색'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  for (int i = 0; i < kSeedColors.length; i++)
                    GestureDetector(
                      key: Key('theme_seed_swatch_$i'),
                      onTap: () => Navigator.of(sheet).pop(i),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: kSeedColors[i],
                              shape: BoxShape.circle,
                              border: i == selected
                                  ? Border.all(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                      width: 2.5,
                                    )
                                  : null,
                            ),
                            child: i == selected
                                ? const Icon(
                                    Icons.check,
                                    color: Colors.white,
                                    size: 22,
                                  )
                                : null,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            seedColorLabel(i),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 테마 스타일 선택 시트. 미니 프리뷰와 한 줄 설명을 함께 보여 준다.
  ///
  /// 미리보기는 현재 밝기(라이트/다크)로 그려 실제로 보게 될 모습과
  /// 일치시킨다.
  Future<AppThemePreset?> _showThemePresetSheet(
    BuildContext context, {
    required AppThemePreset selected,
    required Color seed,
    double? cardRadius,
    double? cardElevation,
    double? bgTint,
  }) {
    final Brightness brightness = Theme.of(context).brightness;
    return showModalBottomSheet<AppThemePreset>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('테마 스타일'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            for (final AppThemePreset p in AppThemePreset.values)
              ListTile(
                leading: _ThemePresetPreview(
                  preset: p,
                  brightness: brightness,
                  seed: seed,
                  customRadius: cardRadius,
                  customElevation: cardElevation,
                  bgTint: bgTint,
                ),
                title: Text(themePresetLabel(p)),
                subtitle: Text(themePresetDescription(p)),
                trailing: p == selected ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(sheet).pop(p),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  List<Widget> _tabConfig(BuildContext context, SettingsStore s) {
    // 숨긴 탭도 목록에 남겨야 앱 안에서 다시 켤 수 있다. visibleTabs만
    // 순회하면 숨김 행 자체가 사라져 복구 경로가 없어진다.
    final List<String> all = s.tabOrder;
    final List<String> startOptions = <String>[...all];
    if (!startOptions.contains(s.startTabId)) startOptions.add(s.startTabId);
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          tr('갤러리·라이브러리·앨범은 홈에서 엽니다.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      for (int i = 0; i < all.length; i++)
        ListTile(
          leading: Icon(
            Icons.tab,
            color: s.hiddenTabs.contains(all[i])
                ? Theme.of(context).disabledColor
                : null,
          ),
          title: Text(
            _tabLabel(all[i]),
            style: s.hiddenTabs.contains(all[i])
                ? TextStyle(color: Theme.of(context).disabledColor)
                : null,
          ),
          subtitle: all[i] == AppTab.home
              ? Text(tr('항상 표시'))
              : s.hiddenTabs.contains(all[i])
              ? Text(tr('숨김'))
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(
                tooltip: s.hiddenTabs.contains(all[i]) ? tr('표시') : tr('숨김'),
                icon: Icon(
                  s.hiddenTabs.contains(all[i])
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                ),
                onPressed: all[i] == AppTab.home
                    ? null
                    : () => s.setTabHidden(
                        all[i],
                        !s.hiddenTabs.contains(all[i]),
                      ),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_upward, size: 20),
                tooltip: tr('위로'),
                onPressed: i == 0
                    ? null
                    : () =>
                          s.setTabOrder(_swap(s.tabOrder, all[i], all[i - 1])),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward, size: 20),
                tooltip: tr('아래로'),
                onPressed: i == all.length - 1
                    ? null
                    : () =>
                          s.setTabOrder(_swap(s.tabOrder, all[i], all[i + 1])),
              ),
            ],
          ),
        ),
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickToggle(
            icon: Icons.restore,
            title: tr('마지막에 보던 탭으로 시작'),
            value: s.startWithLastTab ? tr('켜짐') : tr('꺼짐'),
            on: s.startWithLastTab,
            onTap: () => s.setStartWithLastTab(!s.startWithLastTab),
            info: tr('앱을 다시 열면 마지막에 보던 탭에서 시작합니다.'),
          ),
          SettingsQuickToggle(
            icon: Icons.home_outlined,
            title: tr('뒤로가기로 홈 탭으로'),
            value: s.backToHome ? tr('켜짐') : tr('꺼짐'),
            on: s.backToHome,
            onTap: () => s.setBackToHome(!s.backToHome),
            info: tr('홈이 아닌 탭에서 더 뒤로 갈 곳이 없으면 홈 탭으로 돌아갑니다.'),
          ),
          SettingsQuickChoice(
            icon: Icons.play_arrow_outlined,
            title: tr('시작 탭'),
            value: _tabLabel(s.startTabId),
            onTap: () async {
              if (s.startWithLastTab) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('마지막 탭 시작을 끄면 선택할 수 있습니다'))),
                );
                return;
              }
              final String? v = await showSettingsChoiceSheet<String>(
                context,
                title: tr('시작 탭'),
                selected: s.startTabId,
                options: <(String, String)>[
                  for (final String id in startOptions) (id, _tabLabel(id)),
                ],
              );
              if (v != null) s.setStartTabId(v);
            },
          ),
        ],
      ),
    ];
  }

  List<Widget> _explorerSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          tr('목록 보기·라벨·스크러버 등 갤러리모드 표시 설정입니다.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickChoice(
            icon: Icons.folder_open_outlined,
            title: tr('기본 화면'),
            value: _explorerRootLabel(s.explorerRootMode),
            info: tr('탐색기를 열었을 때 처음 보여 줄 위치입니다.'),
            onTap: () async {
              final ExplorerRootMode? v =
                  await showSettingsChoiceSheet<ExplorerRootMode>(
                    context,
                    title: tr('기본 화면'),
                    selected: s.explorerRootMode,
                    options: <(ExplorerRootMode, String)>[
                      for (final ExplorerRootMode e in ExplorerRootMode.values)
                        (e, _explorerRootLabel(e)),
                    ],
                  );
              if (v != null) s.setExplorerRootMode(v);
            },
          ),
        ],
      ),
      SettingsSliderRow(
        icon: Icons.grid_view_outlined,
        title: tr('목록 열 개수'),
        valueText: '${s.entryColumns}${tr('열')}',
        value: s.entryColumns.toDouble(),
        min: 2,
        max: 8,
        divisions: 6,
        sliderLabel: '${s.entryColumns}${tr('열')}',
        onChanged:
            (s.entryViewMode == EntryViewMode.detail ||
                s.entryViewMode == EntryViewMode.compact)
            ? null
            : (double v) => s.setEntryColumns(v.round()),
      ),
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickToggle(
            icon: Icons.invert_colors_on,
            title: tr('밝은 배경이면 색 반전'),
            value: s.invertLabelOnBright ? tr('켜짐') : tr('꺼짐'),
            on: s.invertLabelOnBright,
            onTap: () => s.setInvertLabelOnBright(!s.invertLabelOnBright),
            info: tr('타일이 밝으면 라벨 글자를 어둡게 바꿉니다.'),
          ),
          SettingsQuickToggle(
            icon: Icons.text_fields,
            title: tr('탭마다 라벨 크기 따로 조절'),
            value: s.labelFontPerTab ? tr('켜짐') : tr('꺼짐'),
            on: s.labelFontPerTab,
            onTap: () => s.setLabelFontPerTab(!s.labelFontPerTab),
            info: tr('끄면 하나의 값이 모든 탭에, 켜면 갤러리/즐겨찾기를 따로 조절합니다.'),
          ),
        ],
      ),
      if (!s.labelFontPerTab)
        SettingsSliderRow(
          icon: Icons.format_size,
          title: tr('라벨 글자 크기(모든 탭)'),
          valueText: '${(s.labelFontScale * 100).round()}%',
          value: s.labelFontScale,
          min: 0.7,
          max: 1.8,
          divisions: 11,
          sliderLabel: tr('라벨 글자 크기'),
          onChanged: s.setLabelFontScale,
        )
      else ...<Widget>[
        SettingsSliderRow(
          icon: Icons.format_size,
          title: tr('라벨 글자 크기(갤러리)'),
          valueText: '${(s.labelFontScaleGallery * 100).round()}%',
          value: s.labelFontScaleGallery,
          min: 0.7,
          max: 1.8,
          divisions: 11,
          sliderLabel: tr('갤러리 라벨 글자 크기'),
          onChanged: s.setLabelFontScaleGallery,
        ),
        SettingsSliderRow(
          icon: Icons.format_size,
          title: tr('라벨 글자 크기(즐겨찾기)'),
          valueText: '${(s.labelFontScaleFavorites * 100).round()}%',
          value: s.labelFontScaleFavorites,
          min: 0.7,
          max: 1.8,
          divisions: 11,
          sliderLabel: tr('즐겨찾기 라벨 글자 크기'),
          onChanged: s.setLabelFontScaleFavorites,
        ),
      ],
      SettingsSliderRow(
        icon: Icons.folder_outlined,
        title: tr('폴더 라벨 숨김 열'),
        valueText: _limitText(s.labelMinColumnsFolder),
        value: s.labelMinColumnsFolder.toDouble(),
        min: 0,
        max: 24,
        divisions: 24,
        sliderLabel: _limitText(s.labelMinColumnsFolder),
        onChanged: (double v) => s.setLabelMinColumnsFolder(v.round()),
      ),
      SettingsSliderRow(
        icon: Icons.menu_book_outlined,
        title: tr('책파일 라벨 숨김 열'),
        valueText: _limitText(s.labelMinColumnsBook),
        value: s.labelMinColumnsBook.toDouble(),
        min: 0,
        max: 24,
        divisions: 24,
        sliderLabel: _limitText(s.labelMinColumnsBook),
        onChanged: (double v) => s.setLabelMinColumnsBook(v.round()),
      ),
      SettingsSliderRow(
        icon: Icons.photo_outlined,
        title: tr('지원되는 파일 라벨 숨김 열'),
        valueText: _limitText(s.labelMinColumnsSupported),
        value: s.labelMinColumnsSupported.toDouble(),
        min: 0,
        max: 24,
        divisions: 24,
        sliderLabel: _limitText(s.labelMinColumnsSupported),
        hint: tr('사진·동영상 등 앱에서 바로 열리는 파일입니다.'),
        onChanged: (double v) => s.setLabelMinColumnsSupported(v.round()),
      ),
      SettingsSliderRow(
        icon: Icons.insert_drive_file_outlined,
        title: tr('지원되지 않는 파일 라벨 숨김 열'),
        valueText: _limitText(s.labelMinColumnsUnsupported),
        value: s.labelMinColumnsUnsupported.toDouble(),
        min: 0,
        max: 24,
        divisions: 24,
        sliderLabel: _limitText(s.labelMinColumnsUnsupported),
        hint: tr('연결프로그램으로 넘기는 파일입니다.'),
        onChanged: (double v) => s.setLabelMinColumnsUnsupported(v.round()),
      ),
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickChoice(
            icon: Icons.label_outline,
            title: tr('사진 라벨'),
            value: _photoLabelLabel(s.photoLabel),
            onTap: () async {
              final PhotoLabel? v = await showSettingsChoiceSheet<PhotoLabel>(
                context,
                title: tr('사진 라벨'),
                selected: s.photoLabel,
                options: <(PhotoLabel, String)>[
                  (PhotoLabel.none, tr('표시 안 함')),
                  (PhotoLabel.time, tr('시간')),
                  (PhotoLabel.name, tr('이름')),
                ],
              );
              if (v != null) s.setPhotoLabel(v);
            },
          ),
          SettingsQuickChoice(
            key: const Key('custom_scrubber_curve'),
            icon: Icons.timeline,
            title: tr('감도 곡선'),
            value: _scrubberCurveLabel(s.scrubberCurveIndex),
            info: tr('가장자리에서 바깥으로 감도가 열리는 방식입니다.'),
            onTap: () async {
              final int? v = await showSettingsChoiceSheet<int>(
                context,
                title: tr('감도 곡선'),
                selected: s.scrubberCurveIndex,
                options: <(int, String)>[
                  (0, tr('지수(권장)')),
                  (1, tr('제곱')),
                  (2, tr('세제곱')),
                ],
              );
              if (v != null) s.setScrubberCurveIndex(v);
            },
          ),
          SettingsQuickToggle(
            icon: Icons.vertical_align_center,
            title: tr('가장자리 구간 무시'),
            value: s.scrubberIgnoreEdgeZone ? tr('켜짐') : tr('꺼짐'),
            on: s.scrubberIgnoreEdgeZone,
            onTap: () => s.setScrubberIgnoreEdgeZone(!s.scrubberIgnoreEdgeZone),
            info: tr('양 끝 고정 구간을 쓰지 않고 화면 전체 폭에 감도 곡선을 폅니다.'),
          ),
        ],
      ),
      SettingsSliderRow(
        icon: Icons.timer_outlined,
        title: tr('라벨 사라짐 시간'),
        valueText: '${s.photoLabelSeconds}${tr('초 (0 = 손 떼면 즉시)')}',
        value: s.photoLabelSeconds.toDouble(),
        min: 0,
        max: 10,
        divisions: 10,
        sliderLabel: '${s.photoLabelSeconds}${tr('초')}',
        onChanged: (double v) => s.setPhotoLabelSeconds(v.round()),
      ),
      SettingsSliderRow(
        icon: Icons.visibility_outlined,
        title: tr('사진 갤러리 라벨 표시 시작 열'),
        valueText: s.photoLabelMinColumns == 0
            ? tr('모든 열')
            : '${s.photoLabelMinColumns}${tr('열')}${tr(' 이상')}',
        value: s.photoLabelMinColumns.toDouble(),
        min: 0,
        max: 24,
        divisions: 24,
        sliderLabel: s.photoLabelMinColumns == 0
            ? tr('모든 열')
            : '${s.photoLabelMinColumns}${tr('열')}${tr(' 이상')}',
        hint: tr('0 = 모든 밀도에서 표시하고, 설정한 열 수 이상부터 표시합니다. 메인갤러리(기기 사진)에만 적용됩니다.'),
        onChanged: (double v) => s.setPhotoLabelMinColumns(v.round()),
      ),
      SettingsSliderRow(
        icon: Icons.drag_indicator,
        title: tr('스크러버 표시 시간'),
        valueText: '${s.scrubberHandleSeconds}${tr('초')}',
        value: s.scrubberHandleSeconds.toDouble(),
        min: 0,
        max: 10,
        divisions: 10,
        sliderLabel: '${s.scrubberHandleSeconds}${tr('초')}',
        hint: tr('0초는 스크롤이 움직이는 동안만 표시하고 멈추면 바로 숨김'),
        onChanged: (double v) => s.setScrubberHandleSeconds(v.round()),
      ),
      SettingsSliderRow(
        icon: Icons.width_normal_outlined,
        title: tr('가장자리 감도 구간'),
        valueText: '${tr('양 끝 각각 ')}${s.scrubberEdgeZonePercent}%',
        value: s.scrubberEdgeZonePercent.toDouble(),
        min: 0,
        max: 45,
        divisions: 45,
        sliderLabel: '${s.scrubberEdgeZonePercent}%',
        hint: tr('세로 스크롤: 왼쪽 최저·오른쪽 최대, 가로 스크롤: 위쪽 최저·아래쪽 최대'),
        onChanged: (double v) => s.setScrubberEdgeZonePercent(v.round()),
      ),
      SettingsSliderRow(
        icon: Icons.tune,
        title: tr('최저 감도'),
        valueText: _sensitivityLabel(s.scrubberMinSensitivityPercent),
        value: _sensitivitySliderValue(s.scrubberMinSensitivityPercent),
        min: 0,
        max: 1,
        divisions: null,
        sliderLabel: _sensitivityLabel(s.scrubberMinSensitivityPercent),
        hint: tr('0.01%~100% 로그 조정, 가운데 구간은 선택한 곡선대로 변화'),
        onChanged: (double v) =>
            s.setScrubberMinSensitivityPercent(_sensitivityFromSlider(v)),
      ),
    ];
  }

  List<Widget> _folderSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsSliderRow(
        icon: Icons.folder_special_outlined,
        title: tr('폴더별 설정 기억 개수'),
        valueText: '${s.folderPrefsLimit}${tr('개')}',
        value: s.folderPrefsLimit.toDouble(),
        min: 50,
        max: 2000,
        divisions: 39,
        sliderLabel: '${s.folderPrefsLimit}${tr('개')}',
        hint: tr('폴더마다 기억하는 정렬·보기 방식 개수입니다. 넘으면 오래된 것부터 지웁니다.'),
        onChanged: (double v) {
          s.setFolderPrefsLimit(v.round());
          FolderPrefsStore.instance.applyLimit();
        },
      ),
      const FolderPrefsRow(),
    ];
  }

  List<Widget> _readerSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickToggle(
            icon: Icons.menu_book_outlined,
            title: tr('기본 2페이지 보기'),
            value: s.readerTwoPage ? tr('켜짐') : tr('꺼짐'),
            on: s.readerTwoPage,
            onTap: () => s.setReaderTwoPage(!s.readerTwoPage),
            info: tr('새로 여는 만화에만 적용하고, 이미 저장된 책 설정은 유지합니다.'),
          ),
          SettingsQuickToggle(
            icon: Icons.crop_din,
            title: tr('여백 자르기 기본 켜기'),
            value: s.readerCrop ? tr('켜짐') : tr('꺼짐'),
            on: s.readerCrop,
            onTap: () => s.setReaderCrop(!s.readerCrop),
            info: tr('새로 여는 만화의 여백을 줄여 화면에 더 크게 표시합니다.'),
          ),
        ],
      ),
    ];
  }

  /// 동영상 플레이어 기본값.
  ///
  /// 여기 값은 플레이어를 새로 열 때만 읽는다. 재생 중 바꾼 배속/음소거 등은
  /// 그 화면 세션에만 남는다(스펙: "현재 세션에서 바꾼 값은 유지").
  List<Widget> _videoSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          tr('동영상 플레이어 기본값입니다. 새로 연 영상부터 적용됩니다.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      SettingsSliderRow(
        key: const Key('custom_video_speed'),
        icon: Icons.speed,
        title: tr('기본 배속'),
        valueText: _speedText(s.videoDefaultSpeed),
        value: s.videoDefaultSpeed,
        min: 0.5,
        max: 2.0,
        divisions: 6,
        sliderLabel: _speedText(s.videoDefaultSpeed),
        onChanged: s.setVideoDefaultSpeed,
      ),
      SettingsSliderRow(
        key: const Key('custom_video_hide'),
        icon: Icons.visibility_off_outlined,
        title: tr('컨트롤 자동 숨김'),
        valueText: s.videoAutoHideSeconds == 0
            ? tr('끔')
            : '${s.videoAutoHideSeconds}${tr('초')}',
        value: s.videoAutoHideSeconds.toDouble(),
        min: 0,
        max: 10,
        divisions: 10,
        sliderLabel: s.videoAutoHideSeconds == 0
            ? tr('끔')
            : '${s.videoAutoHideSeconds}${tr('초')}',
        hint: tr('재생 중 컨트롤이 사라지기까지의 시간입니다. 0이면 숨기지 않습니다.'),
        onChanged: (double v) => s.setVideoAutoHideSeconds(v.round()),
      ),
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickChoice(
            key: const Key('custom_video_seek'),
            icon: Icons.fast_forward_outlined,
            title: tr('더블탭 이동'),
            value: '${s.videoSeekSeconds}${tr('초')}',
            info: tr('두 번 누르면 좌우로 건너뛰는 시간입니다.'),
            onTap: () async {
              final int? v = await showSettingsChoiceSheet<int>(
                context,
                title: tr('더블탭 이동'),
                selected: s.videoSeekSeconds,
                options: <(int, String)>[
                  for (final int v in SettingsStore.videoSeekOptions)
                    (v, '$v${tr('초')}'),
                ],
              );
              if (v != null) s.setVideoSeekSeconds(v);
            },
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_hold'),
            icon: Icons.speed,
            title: tr('길게 눌러 2배속'),
            value: s.videoHold2x ? tr('켜짐') : tr('꺼짐'),
            on: s.videoHold2x,
            onTap: () => s.setVideoHold2x(!s.videoHold2x),
            info: tr('끄면 길게 눌러도 배속이 바뀌지 않습니다.'),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_resume'),
            icon: Icons.history,
            title: tr('이어보기'),
            value: s.videoResume ? tr('켜짐') : tr('꺼짐'),
            on: s.videoResume,
            onTap: () => s.setVideoResume(!s.videoResume),
            info: tr('영상별 마지막 위치에서 계속 재생합니다.'),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_autoplay'),
            icon: Icons.skip_next_outlined,
            title: tr('다음 영상 자동 재생'),
            value: s.videoAutoplayNext ? tr('켜짐') : tr('꺼짐'),
            on: s.videoAutoplayNext,
            onTap: () => s.setVideoAutoplayNext(!s.videoAutoplayNext),
            info: tr('반복이 켜져 있으면 동작하지 않습니다.'),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_loop'),
            icon: Icons.repeat,
            title: tr('기본 반복'),
            value: s.videoLoop ? tr('켜짐') : tr('꺼짐'),
            on: s.videoLoop,
            onTap: () => s.setVideoLoop(!s.videoLoop),
            info: tr('새로 연 영상부터 한 개 반복합니다.'),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_muted'),
            icon: Icons.volume_off_outlined,
            title: tr('기본 음소거'),
            value: s.videoMuted ? tr('켜짐') : tr('꺼짐'),
            on: s.videoMuted,
            onTap: () => s.setVideoMuted(!s.videoMuted),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_fill'),
            icon: Icons.fit_screen_outlined,
            title: tr('화면 채우기'),
            value: s.videoFill ? tr('켜짐') : tr('꺼짐'),
            on: s.videoFill,
            onTap: () => s.setVideoFill(!s.videoFill),
            info: tr('영상을 화면에 꽉 채웁니다.'),
          ),
        ],
      ),
    ];
  }

  /// `1.00` → `1`, `0.75` → `0.75`처럼 뒤쪽 0을 지운 배속 표기.
  static String _speedText(double v) {
    final String fixed = v.toStringAsFixed(2);
    return '${fixed.replaceFirst(RegExp(r'\.?0+$'), '')}x';
  }

  List<Widget> _previewSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsSliderRow(
        icon: Icons.preview_outlined,
        // 책은 '다음 장', 폴더는 '양옆 장수'로 쓰인다.
        title: tr('미리보기 장수'),
        valueText: '${s.bookPreviewCount}${tr('장')}',
        value: s.bookPreviewCount.toDouble(),
        min: 1,
        max: 8,
        divisions: 7,
        sliderLabel: '${s.bookPreviewCount}${tr('장')}',
        hint: tr('책을 누르면 표지 아래에 함께 보여 줄 다음 페이지 수입니다.'),
        onChanged: (double v) => s.setBookPreviewCount(v.round()),
      ),
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickToggle(
            key: const Key('custom_external_book_preview'),
            icon: Icons.open_in_new,
            title: tr('외부에서 열 때 미리보기'),
            value: s.externalBookPreview ? tr('켜짐') : tr('꺼짐'),
            on: s.externalBookPreview,
            onTap: () => s.setExternalBookPreview(!s.externalBookPreview),
            info: tr('끄면 다른 앱에서 연 PDF·만화를 리딩모드로 엽니다.'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _sectionBody(BuildContext context, SettingsStore s, String id) =>
      switch (id) {
        'screen' => _screenSection(context, s),
        'tabs' => _tabConfig(context, s),
        'explorer' => _explorerSection(context, s),
        'folders' => _folderSection(context, s),
        'reader' => _readerSection(context, s),
        'video' => _videoSection(context, s),
        _ => _previewSection(context, s),
      };

  @override
  Widget build(BuildContext context) {
    final SettingsStore s = SettingsStore.instance;
    final bool wide = windowClassOf(MediaQuery.sizeOf(context).width)
        .isExpanded;
    final int selected = _section.clamp(0, _sectionIds.length - 1);
    final bool detail = widget.initialSection != null;
    return ListenableBuilder(
      listenable: s,
      builder: (BuildContext context, _) {
        final double strip = ShellInsets.stripOf(context);
        return Scaffold(
          appBar: PreferredSize(
            preferredSize: Size.fromHeight(kToolbarHeight + strip),
            child: Padding(
              padding: EdgeInsets.only(top: strip),
              child: AppBar(title: Text(tr('표시 설정'))),
            ),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: wide
                    ? kSettingsMaxWidth + 220 + 1
                    : kSettingsMaxWidth,
              ),
              child: wide
                  ? Row(
                      children: <Widget>[
                        SizedBox(
                          width: 220,
                          child: ListView(
                            children: <Widget>[
                              for (int i = 0; i < _sectionIds.length; i++)
                                ListTile(
                                  key: Key('display_section_${_sectionIds[i]}'),
                                  selected: i == selected,
                                  leading: Icon(
                                    _sectionIcon(_sectionIds[i]),
                                    color: i == selected
                                        ? Theme.of(context).colorScheme.primary
                                        : null,
                                  ),
                                  title: Text(_sectionTitle(_sectionIds[i])),
                                  onTap: () => setState(() => _section = i),
                                ),
                            ],
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: ListView(
                            children: <Widget>[
                              SettingsSectionHeader(
                                _sectionTitle(_sectionIds[selected]),
                              ),
                              ..._sectionBody(
                                context,
                                s,
                                _sectionIds[selected],
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      children: <Widget>[
                        if (detail) ...<Widget>[
                          SettingsSectionHeader(
                            _sectionTitle(_sectionIds[selected]),
                          ),
                          ..._sectionBody(context, s, _sectionIds[selected]),
                        ] else
                          for (
                            int i = 0;
                            i < _sectionIds.length;
                            i++
                          ) ...<Widget>[
                            SettingsSectionHeader(
                              _sectionTitle(_sectionIds[i]),
                            ),
                            ..._sectionBody(context, s, _sectionIds[i]),
                          ],
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  static IconData _sectionIcon(String id) => switch (id) {
    'screen' => Icons.palette_outlined,
    'tabs' => Icons.tab,
    'explorer' => Icons.folder_outlined,
    'folders' => Icons.folder_special_outlined,
    'reader' => Icons.menu_book_outlined,
    'video' => Icons.movie_outlined,
    _ => Icons.preview_outlined,
  };
}

/// 테마 선택 시트에서 프리셋의 배경·카드·포인트 색을 작게 그려 보여 주는
/// 미리보기. 실제 프리셋 빌더로 테마를 만들어 색을 얻는다.
class _ThemePresetPreview extends StatelessWidget {
  final AppThemePreset preset;
  final Brightness brightness;
  final Color seed;

  /// 직접 지정한 카드 모서리(없으면 null). 있으면 프리셋 기본 대신 이 값을 축소해 보여 준다.
  final double? customRadius;

  /// 직접 지정한 카드 그림자(없으면 null). 있으면 프리셋 기본 대신 이 값을 축소해 보여 준다.
  final double? customElevation;

  /// 배경 틴트(없으면 null). 있으면 미리보기 배경도 강조 색으로 물들여 보여 준다.
  final double? bgTint;

  const _ThemePresetPreview({
    required this.preset,
    required this.brightness,
    required this.seed,
    this.customRadius,
    this.customElevation,
    this.bgTint,
  });

  @override
  Widget build(BuildContext context) {
    final ThemeData built = brightness == Brightness.light
        ? buildLightTheme(preset, seed)
        : buildDarkTheme(preset, seed);
    // 배경 틴트가 있으면 미리보기 바탕도 그만큼 물들인다.
    final ThemeData theme = withBackgroundTint(built, seed, bgTint ?? 0);
    final ColorScheme scheme = theme.colorScheme;
    // 카드 반경은 프리셋 반경을 미리보기 크기에 맞게 축소해 담는다.
    // 직접 지정한 모서리가 있으면(0~28) 같은 비율로 축소한다.
    final double? custom = customRadius;
    final double cardRadius =
        custom != null && custom >= 0
            ? (custom * 11 / 28).clamp(0.0, 11.0)
            : switch (preset) {
                AppThemePreset.soft => 11,
                AppThemePreset.compact => 5,
                AppThemePreset.vivid => 7,
                AppThemePreset.highContrast => 8,
                AppThemePreset.classic => 8,
              };
    // 그림자도 직접 지정한 값이 있으면 그 값을, 없으면 프리셋 기본값을 쓴다.
    final double? customElev = customElevation;
    final double previewElevation = customElev != null && customElev >= 0
        ? customElev
        : theme.cardTheme.elevation ?? 0;
    return Container(
      key: Key('theme_preset_preview_${preset.name}'),
      width: 48,
      height: 32,
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Center(
        child: Container(
          width: 30,
          height: 16,
          decoration: BoxDecoration(
            color: theme.cardTheme.color,
            borderRadius: BorderRadius.circular(cardRadius),
            border: preset == AppThemePreset.highContrast
                ? Border.all(color: scheme.outline)
                : null,
            // 그림자가 있으면 미리보기 카드에도 미세한 그림자를 그린다.
            boxShadow: previewElevation > 0
                ? <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: previewElevation * 1.5,
                      offset: Offset(0, previewElevation * 0.6),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: Container(
              width: 10,
              height: 6,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
