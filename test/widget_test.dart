import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/data/gallery_request.dart';
import 'package:laf_gallery/screens/explorer_tab_root.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/screens/gallery_screen.dart';
import 'package:laf_gallery/screens/home_screen.dart';
import 'package:laf_gallery/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // 기본 언어가 '시스템 따름'이므로, 테스트 환경(en_US)에서 영어로 그려지지 않게 한국어로 고정한다.
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('ko');
  });

  testWidgets('홈이 아닌 탭에서 더 갈 곳이 없으면 뒤로가기로 홈 탭으로 온다',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'startTabId': 'favorites',
    });
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    expect(SettingsStore.instance.backToHome, isTrue, reason: '기본 켜짐');

    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    double page() =>
        tester.widget<PageView>(find.byType(PageView)).controller!.page!;
    expect(page(), isNot(0), reason: '시작 탭은 즐겨찾기(홈이 아님)');

    // 더 뒤로 갈 곳이 없는 상태에서 뒤로가기.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(page(), 0, reason: '홈 탭으로 돌아온다');
  });

  testWidgets('설정을 끄면 뒤로가기로 홈 탭으로 돌아가지 않는다', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'startTabId': 'favorites',
      'backToHome': false,
    });
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    expect(SettingsStore.instance.backToHome, isFalse);

    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    double page() =>
        tester.widget<PageView>(find.byType(PageView)).controller!.page!;
    final double before = page();
    expect(before, isNot(0));

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(page(), before, reason: '탭이 그대로 유지된다');
  });
  testWidgets('LAF Gallery shell renders the bottom tabs', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();

    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    // 홈 대시보드의 좌/우 그룹 카드가 보인다.
    expect(find.text('홈'), findsWidgets);
    expect(find.text('메인갤러리'), findsOneWidget);
    expect(find.text('라이브러리'), findsOneWidget);
    expect(find.text('로컬'), findsOneWidget);
    expect(find.text('네트워크'), findsOneWidget);
    expect(find.text('USB'), findsOneWidget);
    expect(find.text('클라우드'), findsOneWidget);
  });

  testWidgets('홈 카드는 해당 갤러리모드 범위를 요청한다', (WidgetTester tester) async {
    final List<GalleryRequest> sent = <GalleryRequest>[];
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(onOpenInExplorer: sent.add),
      ),
    );

    Future<void> tapAndExpect(String label, GalleryScope scope) async {
      await tester.tap(find.text(label));
      await tester.pump();
      expect(sent.last.scope, scope, reason: label);
    }

    await tapAndExpect('메인갤러리', GalleryScope.devicePhotos);
    await tapAndExpect('미디어 탐색기', GalleryScope.deviceMedia);
    await tapAndExpect('로컬', GalleryScope.folder);
  });

  testWidgets('탐색기 루트는 폴더 범위를 갤러리모드로 연다', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{'fsMode': 'direct'});
    await SettingsStore.init();
    final ScrollChromeController chrome = ScrollChromeController();

    await tester.pumpWidget(
      MaterialApp(
        home: ExplorerTabRoot(
          chrome: chrome,
          initial: const GalleryRequest.folder('/storage/emulated/0/DCIM'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 탐색기 탭 루트가 갤러리모드를 띄운다(경로가 없어도 화면은 뜬다).
    expect(find.byType(GalleryModeScreen), findsOneWidget);
  });

  testWidgets('탭 루트에서 뒤로가기는 탭 이동이 아니라 종료 안내다',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    double page() =>
        tester.widget<PageView>(find.byType(PageView)).controller!.page!;

    // 하단 네비게이션바는 없고, 상단에 탭이 있다.
    expect(find.byType(NavigationBar), findsNothing);
    expect(page(), 0);

    // 탐색기 탭으로 이동.
    await tester.tap(find.text('탐색기'));
    await tester.pumpAndSettle();
    expect(page(), 1);

    // 홈이 아닌 탭 루트에서 뒤로가기 → 홈 탭으로 돌아온다(설정 기본 켜짐).
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(page(), 0, reason: '홈 탭으로 돌아온다');
    expect(find.text('한 번 더 누르면 종료합니다'), findsNothing);

    // 홈 탭 루트에서 한 번 더 뒤로가기 → 이제 종료 안내(탭은 홈 그대로).
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('한 번 더 누르면 종료합니다'), findsOneWidget);
    expect(page(), 0);
  });

  testWidgets('홈의 메인갤러리는 기기 사진 갤러리를 연다',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    await tester.tap(find.text('메인갤러리'));
    await tester.pump();
    // 탭 전환 애니메이션이 끝날 때까지 시간을 보낸다.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    // 탐색기 탭으로 이동해 기기 사진 갤러리 화면이 떠야 한다.
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      1,
    );
    expect(find.byType(GalleryScreen), findsOneWidget);
  });
}
