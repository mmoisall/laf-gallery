import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/app_text.dart';
import 'data/settings_store.dart';
import 'screens/home_shell.dart';
import 'theme.dart';

/// Global navigator key so incoming share/view intents can open files.
final GlobalKey<NavigatorState> lafNavigatorKey = GlobalKey<NavigatorState>();

/// 설정값과 기기 언어로 지금 쓸 언어를 정한다(영어인가).
bool resolveEnglish(AppLanguage setting) => switch (setting) {
  AppLanguage.english => true,
  AppLanguage.korean => false,
  AppLanguage.system =>
    WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'en',
};

class LafGalleryApp extends StatelessWidget {
  const LafGalleryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, _) {
        final bool english = resolveEnglish(SettingsStore.instance.appLanguage);
        // 글자를 그리는 함수가 전역 값을 읽으므로, 언어가 바뀌면 트리를 새로 만든다.
        setAppTextEnglish(english);
        final Locale locale = Locale(english ? 'en' : 'ko');
        // 카드 모서리 -1(프리셋 기본값)은 null로 넘겨 프리셋 값을 쓰게 한다.
        final double? cardRadius = SettingsStore.instance.cardRadius >= 0
            ? SettingsStore.instance.cardRadius
            : null;
        // 카드 그림자 -1(프리셋 기본값)도 null로 넘겨 프리셋 값을 쓰게 한다.
        final double? cardElevation = SettingsStore.instance.cardElevation >= 0
            ? SettingsStore.instance.cardElevation
            : null;
        // 강조 색에 채도·명도 배율을 곱한다(1.0이면 원래 색 그대로).
        final Color seed = scaleSeedLightness(
          scaleSeedSaturation(
            seedColorAt(SettingsStore.instance.themeSeed),
            SettingsStore.instance.seedSaturation,
          ),
          SettingsStore.instance.seedLightness,
        );
        ThemeData lightTheme = buildLightTheme(
          SettingsStore.instance.themePreset,
          seed,
          cardRadius,
          cardElevation,
        );
        ThemeData darkTheme = buildDarkTheme(
          SettingsStore.instance.themePreset,
          seed,
          cardRadius,
          cardElevation,
        );
        // 배경 틴트를 적용한다(AMOLED보다 먼저 해서 완전한 검정은 검정 그대로 유지).
        final double bgTint = SettingsStore.instance.bgTint;
        lightTheme = withBackgroundTint(lightTheme, seed, bgTint);
        darkTheme = withBackgroundTint(darkTheme, seed, bgTint);
        // 완전한 검정(AMOLED) 설정이 켜져 있으면 다크 테마 배경만 검정으로 바꾼다.
        if (SettingsStore.instance.darkAmoled) {
          darkTheme = amoledDarkTheme(darkTheme);
        }
        // 내비게이션 바·레일 인디케이터 모양을 적용한다(알약이 기본 = 현재 모습).
        final NavIndicatorShape navShape = SettingsStore.instance.navIndicatorShape;
        lightTheme = withNavIndicatorShape(lightTheme, navShape);
        darkTheme = withNavIndicatorShape(darkTheme, navShape);
        // 내비게이션 라벨 표시 방식을 적용한다(항상이 기본 = 현재 모습).
        final NavLabelBehavior navLabel = SettingsStore.instance.navLabelBehavior;
        lightTheme = withNavLabelBehavior(lightTheme, navLabel);
        darkTheme = withNavLabelBehavior(darkTheme, navLabel);
        // 터치 스플래시(리플) 효과를 끈다(기본 켜짐 = 현재 모습).
        final bool ripple = SettingsStore.instance.ripple;
        lightTheme = withRipple(lightTheme, ripple);
        darkTheme = withRipple(darkTheme, ripple);
        // 아이콘 크기를 배율로 키운다(1.0이 기본 = 현재 모습).
        final double iconScale = SettingsStore.instance.iconScale;
        lightTheme = withIconScale(lightTheme, iconScale);
        darkTheme = withIconScale(darkTheme, iconScale);
        // UI 밀도를 맞춘다(0이 기본 = 현재 모습).
        final double density = SettingsStore.instance.density;
        lightTheme = withDensity(lightTheme, density);
        darkTheme = withDensity(darkTheme, density);
        // 내비게이션 바 높이를 맞춘다(-1이면 프리셋 기본 = 현재 모습).
        final double navBarHeight = SettingsStore.instance.navBarHeight;
        lightTheme = withNavBarHeight(lightTheme, navBarHeight);
        darkTheme = withNavBarHeight(darkTheme, navBarHeight);
        // 버튼 모서리를 맞춘다(-1이면 기본 = 현재 모습).
        final double buttonRadius = SettingsStore.instance.buttonRadius;
        lightTheme = withButtonRadius(lightTheme, buttonRadius);
        darkTheme = withButtonRadius(darkTheme, buttonRadius);
        // 구분선 표시를 끈다(기본 켜짐 = 현재 모습).
        final bool showDividers = SettingsStore.instance.showDividers;
        lightTheme = withDividers(lightTheme, showDividers);
        darkTheme = withDividers(darkTheme, showDividers);

        // 앱 바 높이를 맞춘다(-1이면 프리셋 기본 = 현재 모습).
        final double appBarHeight = SettingsStore.instance.appBarHeight;
        lightTheme = withAppBarHeight(lightTheme, appBarHeight);
        darkTheme = withAppBarHeight(darkTheme, appBarHeight);

        // 앱 바 제목 글자 크기를 맞춘다(-1이면 프리셋 기본 = 현재 모습).
        final double appBarTitleSize = SettingsStore.instance.appBarTitleSize;
        lightTheme = withAppBarTitleSize(lightTheme, appBarTitleSize);
        darkTheme = withAppBarTitleSize(darkTheme, appBarTitleSize);

        // 카드 테두리 표시를 켠다(기본 꺼짐 = 현재 모습).
        final bool cardBorder = SettingsStore.instance.cardBorder;
        lightTheme = withCardBorder(lightTheme, cardBorder);
        darkTheme = withCardBorder(darkTheme, cardBorder);

        // 내비게이션 라벨 글자 크기를 배율로 키운다(1.0이 기본 = 현재 모습).
        final double navLabelScale = SettingsStore.instance.navLabelScale;
        lightTheme = withNavLabelScale(lightTheme, navLabelScale);
        darkTheme = withNavLabelScale(darkTheme, navLabelScale);

        // 탭 바 라벨 글자 크기를 배율로 키운다(1.0이 기본 = 현재 모습).
        final double tabLabelScale = SettingsStore.instance.tabLabelScale;
        lightTheme = withTabLabelScale(lightTheme, tabLabelScale);
        darkTheme = withTabLabelScale(darkTheme, tabLabelScale);

        // 슬라이더 트랙 높이를 맞춘다(4가 기본 = 현재 모습).
        final double sliderTrackHeight = SettingsStore.instance.sliderTrackHeight;
        lightTheme = withSliderTrackHeight(lightTheme, sliderTrackHeight);
        darkTheme = withSliderTrackHeight(darkTheme, sliderTrackHeight);

        // 카드 바깥 여백을 배율로 키운다(1.0이 기본 = 현재 모습).
        final double cardMarginScale = SettingsStore.instance.cardMarginScale;
        lightTheme = withCardMarginScale(lightTheme, cardMarginScale);
        darkTheme = withCardMarginScale(darkTheme, cardMarginScale);

        // 스낵바·FAB 모서리 둥글기와 앱바 스크롤 그림자를 맞춘다(-1이면 프리셋 기본값 = 현재 모습).
        final double snackBarRadius = SettingsStore.instance.snackBarRadius;
        lightTheme = withSnackBarRadius(lightTheme, snackBarRadius);
        darkTheme = withSnackBarRadius(darkTheme, snackBarRadius);

        final double fabRadius = SettingsStore.instance.fabRadius;
        lightTheme = withFabRadius(lightTheme, fabRadius);
        darkTheme = withFabRadius(darkTheme, fabRadius);

        final double appBarScrolledElevation =
            SettingsStore.instance.appBarScrolledElevation;
        lightTheme = withAppBarScrolledElevation(
          lightTheme,
          appBarScrolledElevation,
        );
        darkTheme = withAppBarScrolledElevation(
          darkTheme,
          appBarScrolledElevation,
        );

        // 칩·바텀시트 모서리 둥글기와 내비게이션 바 그림자를 맞춘다(-1이면 프리셋 기본값 = 현재 모습).
        final double chipRadius = SettingsStore.instance.chipRadius;
        lightTheme = withChipRadius(lightTheme, chipRadius);
        darkTheme = withChipRadius(darkTheme, chipRadius);

        final double bottomSheetRadius = SettingsStore.instance.bottomSheetRadius;
        lightTheme = withBottomSheetRadius(lightTheme, bottomSheetRadius);
        darkTheme = withBottomSheetRadius(darkTheme, bottomSheetRadius);

        final double navBarElevation = SettingsStore.instance.navBarElevation;
        lightTheme = withNavBarElevation(lightTheme, navBarElevation);
        darkTheme = withNavBarElevation(darkTheme, navBarElevation);

        // 다이얼로그 모서리 둥글기와 스낵바 그림자를 맞춘다(-1이면 프리셋 기본값 = 현재 모습).
        final double dialogRadius = SettingsStore.instance.dialogRadius;
        lightTheme = withDialogRadius(lightTheme, dialogRadius);
        darkTheme = withDialogRadius(darkTheme, dialogRadius);

        final double snackBarElevation = SettingsStore.instance.snackBarElevation;
        lightTheme = withSnackBarElevation(lightTheme, snackBarElevation);
        darkTheme = withSnackBarElevation(darkTheme, snackBarElevation);

        final ThemeMode themeMode = SettingsStore.instance.themeMode;
        final bool themeAnimation = SettingsStore.instance.themeAnimation;
        return MaterialApp(
          title: 'LAF Gallery',
          debugShowCheckedModeBanner: false,
          navigatorKey: lafNavigatorKey,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: themeMode,
          // 테마 전환은 builder 안의 AnimatedTheme가 처리하므로 MaterialApp
          // 자체 애니메이션은 끈다(꺼짐=즉시 적용, 켜짐=250ms 보간).
          themeAnimationDuration: Duration.zero,
          locale: locale,
          supportedLocales: const <Locale>[Locale('ko'), Locale('en')],
          // 시스템 글자 크기는 1.0~1.15로 제한한다. 1.3배에서 라벨/행이
          // 깨지지 않게 하고, 0.85처럼 너무 작아지는 것도 막는다.
          // 앱 전체 글자 배율(기본 1.0)을 범위에 곱해 함께 적용한다.
          builder: (BuildContext context, Widget? child) {
            final double scale = SettingsStore.instance.uiTextScale;
            Widget result = MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.0 * scale,
              maxScaleFactor: 1.15 * scale,
              child: child ?? const SizedBox.shrink(),
            );
            // 켜져 있으면 목표 테마를 250ms로 부드럽게 보간한다(꺼짐은 즉시 적용).
            if (themeAnimation) {
              final Brightness brightness = themeMode == ThemeMode.dark
                  ? Brightness.dark
                  : themeMode == ThemeMode.light
                      ? Brightness.light
                      : MediaQuery.platformBrightnessOf(context);
              result = AnimatedTheme(
                data: brightness == Brightness.dark ? darkTheme : lightTheme,
                duration: const Duration(milliseconds: 250),
                child: result,
              );
            }
            return result;
          },
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: HomeShell(key: ValueKey<String>(locale.languageCode)),
        );
      },
    );
  }
}
