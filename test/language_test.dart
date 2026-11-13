import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/app_text.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    // 기본은 '시스템 따름'이므로 테스트 환경(en_US)에서 영어가 되지 않게 고정한다.
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale(
      'ko',
    );
  });

  tearDown(() => setAppTextEnglish(false));

  test('언어 설정에 따라 영어로 그릴지 정한다', () {
    expect(resolveEnglish(AppLanguage.korean), isFalse);
    expect(resolveEnglish(AppLanguage.english), isTrue);
    // 기기 언어가 한국어(테스트 기본값)일 때 '시스템 따름'은 한국어.
    expect(resolveEnglish(AppLanguage.system), isFalse);
  });

  testWidgets('언어를 English로 바꾸면 설정 화면이 영어로 보인다', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    SettingsStore.instance.setAppLanguage(AppLanguage.english);

    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Custom tab'), findsOneWidget);
    expect(find.text('Display settings'), findsOneWidget);
    expect(find.text('언어'), findsNothing);

    // 다시 한국어로 바꾸면 화면이 새로 그려진다(설정 화면도 초기화되므로 다시 연다).
    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('한국어'));
    await tester.pumpAndSettle();
    if (find.byIcon(Icons.settings_outlined).evaluate().isNotEmpty) {
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
    }
    expect(find.text('언어'), findsOneWidget);
    expect(find.text('Language'), findsNothing);
  });
}
