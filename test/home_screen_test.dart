import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/gallery_request.dart';
import 'package:laf_gallery/data/home_cards.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/gallery_screen.dart';
import 'package:laf_gallery/screens/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
  });

  Future<List<GalleryRequest>> pumpHome(WidgetTester tester) async {
    final List<GalleryRequest> asked = <GalleryRequest>[];
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(onOpenInExplorer: asked.add)),
    );
    return asked;
  }

  testWidgets('메인갤러리는 예전처럼 기기 사진(전체) 범위를 요청한다', (WidgetTester tester) async {
    final List<GalleryRequest> asked = await pumpHome(tester);

    await tester.tap(find.text('메인갤러리'));
    await tester.pump();

    expect(asked, hasLength(1));
    expect(asked.single.scope, GalleryScope.devicePhotos);
    // 화면은 탐색기 탭이 맡는다(여기서 직접 띄우지 않는다).
    expect(find.byType(GalleryScreen), findsNothing);
  });

  testWidgets('미디어 탐색기는 탐색기의 미디어 전용 범위를 요청한다', (WidgetTester tester) async {
    final List<GalleryRequest> asked = await pumpHome(tester);

    await tester.tap(find.text('미디어 탐색기'));
    await tester.pump();

    expect(asked, hasLength(1));
    expect(asked.single.scope, GalleryScope.deviceMedia);
  });

  testWidgets('홈 카드 숨김 구성이 실제 홈에 적용된다', (WidgetTester tester) async {
    final SettingsStore s = SettingsStore.instance;
    s.setHomeCardHidden(HomeCardId.albums, true);
    s.setHomeCardHidden(HomeCardId.cache, true);
    await pumpHome(tester);
    await tester.pump();

    expect(find.text('앨범'), findsNothing);
    expect(find.text('캐시'), findsNothing);
    expect(find.text('메인갤러리'), findsOneWidget);
  });

  testWidgets('360dp에서도 2열 타일과 캐시 카드가 넘치지 않는다', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpHome(tester);
    await tester.pump();

    expect(find.text('메인갤러리'), findsOneWidget);
    expect(find.text('캐시'), findsOneWidget);
    expect(find.byKey(const Key('home_cache_usage')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
