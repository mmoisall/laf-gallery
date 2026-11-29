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
        return MaterialApp(
          title: 'LAF Gallery',
          debugShowCheckedModeBanner: false,
          navigatorKey: lafNavigatorKey,
          theme: buildLightTheme(
            SettingsStore.instance.themePreset,
            seedColorAt(SettingsStore.instance.themeSeed),
          ),
          darkTheme: buildDarkTheme(
            SettingsStore.instance.themePreset,
            seedColorAt(SettingsStore.instance.themeSeed),
          ),
          themeMode: SettingsStore.instance.themeMode,
          locale: locale,
          supportedLocales: const <Locale>[Locale('ko'), Locale('en')],
          // 시스템 글자 크기는 1.0~1.15로 제한한다. 1.3배에서 라벨/행이
          // 깨지지 않게 하고, 0.85처럼 너무 작아지는 것도 막는다.
          // 앱 전체 글자 배율(기본 1.0)을 범위에 곱해 함께 적용한다.
          builder: (BuildContext context, Widget? child) {
            final double scale = SettingsStore.instance.uiTextScale;
            return MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.0 * scale,
              maxScaleFactor: 1.15 * scale,
              child: child ?? const SizedBox.shrink(),
            );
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
