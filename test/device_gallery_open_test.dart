import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/gallery_request.dart';
import 'package:laf_gallery/data/media_store_fs_source.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/device_gallery.dart';
import 'package:laf_gallery/screens/explorer_tab_root.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/widgets.dart' show ScrollChromeController;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
  });

  test('기기 사진/앨범은 항상 로컬 갤모드(미디어만)로 연다', () async {
    SettingsStore.instance.setFsSource('direct');
    await pumpEventQueue();
    final ScrollChromeController chrome = ScrollChromeController();

    final Widget album = deviceGalleryScreen(
      chrome: chrome,
      albumId: 'a1',
      name: 'Camera',
    );
    expect(album, isA<GalleryModeScreen>());
    final GalleryModeScreen gm = album as GalleryModeScreen;
    expect(gm.mediaOnly, isTrue);
    expect(gm.source, isA<MediaStoreFsSource>());
    expect((gm.source! as MediaStoreFsSource).albumId, 'a1');
    expect(gm.chrome, same(chrome));

    final Widget noPath = deviceGalleryScreen(
      chrome: ScrollChromeController(),
      albumId: 'a1',
      name: 'Camera',
    );
    expect(noPath, isA<GalleryModeScreen>());
    expect(noPath, isA<GalleryModeScreen>());
    expect((noPath as GalleryModeScreen).source, isA<MediaStoreFsSource>());
  });

  testWidgets('탐색기의 기기 사진·미디어 범위 모두 같은 갤모드로 뜬다', (WidgetTester tester) async {
    SettingsStore.instance.setFsSource('direct');
    for (final GalleryRequest request in <GalleryRequest>[
      const GalleryRequest.devicePhotos(),
      const GalleryRequest.deviceMedia(),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: ExplorerTabRoot(
            chrome: ScrollChromeController(),
            initial: request,
          ),
        ),
      );
      await tester.pump();
      final GalleryModeScreen gm = tester.widget<GalleryModeScreen>(
        find.byType(GalleryModeScreen),
      );
      expect(gm.mediaOnly, isTrue, reason: request.scope.name);
      expect(gm.source, isA<MediaStoreFsSource>());
    }
  });
}
