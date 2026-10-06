import 'package:flutter/material.dart';

import 'data/settings_store.dart';
import 'screens/home_shell.dart';
import 'theme.dart';

/// Global navigator key so incoming share/view intents can open files.
final GlobalKey<NavigatorState> lafNavigatorKey = GlobalKey<NavigatorState>();

class LafGalleryApp extends StatelessWidget {
  const LafGalleryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, _) => MaterialApp(
        title: 'LAF Gallery',
        debugShowCheckedModeBanner: false,
        navigatorKey: lafNavigatorKey,
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        themeMode: SettingsStore.instance.themeMode,
        home: const HomeShell(),
      ),
    );
  }
}
