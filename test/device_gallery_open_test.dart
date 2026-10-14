import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/gallery_request.dart';
import 'package:laf_gallery/data/local_fs.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/device_gallery.dart';
import 'package:laf_gallery/screens/explorer_tab_root.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/screens/gallery_screen.dart';
import 'package:laf_gallery/widgets.dart' show ScrollChromeController;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    // 기본은 미연결('') — 기기 사진은 MediaStore 기반 화면을 쓴다.
  });

  test('기기 사진은 로컬 저장소가 직접 경로일 때만 갤모드로 연다', () {
    expect(canUseGalleryModeForDevicePhotos(null), isFalse);
    expect(canUseGalleryModeForDevicePhotos(_FakeSource('saf')), isFalse);
    expect(canUseGalleryModeForDevicePhotos(_FakeSource('direct')), isTrue);
  });

  test('직접 경로면 기기 사진 화면이 탐색기 갤모드(미디어만)가 된다', () async {
    SettingsStore.instance.setFsSource('direct');
    await pumpEventQueue();
    final ScrollChromeController chrome = ScrollChromeController();

    final Widget view = deviceGalleryScreen(
      chrome: chrome,
      albumId: 'a1',
      name: 'Camera',
      folderPath: '/photos/Camera',
    );

    expect(view, isA<GalleryModeScreen>());
    final GalleryModeScreen gm = view as GalleryModeScreen;
    expect(gm.mediaOnly, isTrue);
    expect(gm.startPath, '/photos/Camera');
    expect(gm.chrome, same(chrome));
  });

  test('전체 갤러리도 직접 경로면 저장소 루트를 갤모드로 연다', () async {
    SettingsStore.instance.setFsSource('direct');
    await pumpEventQueue();
    final String? root = localRootIdFromSettings();
    expect(root, isNotNull);

    final Widget view = deviceGalleryScreen(
      chrome: ScrollChromeController(),
      folderPath: root,
    );

    expect(view, isA<GalleryModeScreen>());
    final GalleryModeScreen gm = view as GalleryModeScreen;
    expect(gm.mediaOnly, isTrue);
    expect(gm.startPath, root);
  });

  test('경로를 못 찾았거나 직접 경로가 아니면 기기 사진 화면으로 대체한다', () async {
    final Widget noPath = deviceGalleryScreen(
      chrome: ScrollChromeController(),
      albumId: 'a1',
      name: 'Camera',
    );
    expect(noPath, isA<GalleryScreen>());
    final GalleryScreen fallback = noPath as GalleryScreen;
    expect(fallback.albumIds, <String>['a1']);
    expect(fallback.title, 'Camera');

    // SAF로 연결됐으면 경로를 줘도 파일 경로를 읽지 못하므로 그대로 폴백한다.
    SettingsStore.instance.setFsSource('saf', uri: 'content://tree/x', name: 'x');
    await pumpEventQueue();
    final Widget saf = deviceGalleryScreen(
      chrome: ScrollChromeController(),
      albumId: 'a1',
      name: 'Camera',
      folderPath: '/photos/Camera',
    );
    expect(saf, isA<GalleryScreen>());
  });

  testWidgets('탐색기의 기기 사진 범위는 MediaStore 기기 사진 화면을 연다',
      (WidgetTester tester) async {
    SettingsStore.instance.setFsSource('direct');
    await tester.pumpWidget(
      MaterialApp(
        home: ExplorerTabRoot(
          chrome: ScrollChromeController(),
          initial: const GalleryRequest.devicePhotos(),
        ),
      ),
    );
    await tester.pump();

    // 예전 '전체갤러리' 화면(기기 사진 전체).
    expect(find.byType(GalleryScreen), findsOneWidget);
    expect(find.byType(GalleryModeScreen), findsNothing);
  });

  testWidgets('탐색기의 미디어 탐색 범위는 미디어만 보는 갤모드로 뜬다',
      (WidgetTester tester) async {
    SettingsStore.instance.setFsSource('direct');
    await tester.pumpWidget(
      MaterialApp(
        home: ExplorerTabRoot(
          chrome: ScrollChromeController(),
          initial: const GalleryRequest.deviceMedia(),
        ),
      ),
    );
    await tester.pump();

    final GalleryModeScreen gm = tester.widget<GalleryModeScreen>(
      find.byType(GalleryModeScreen),
    );
    expect(gm.mediaOnly, isTrue);
    expect(find.byType(GalleryScreen), findsNothing);
  });
}

/// [LocalFsSource]를 흉내 내는 최소 구현(종류 판정만 필요하다).
class _FakeSource implements LocalFsSource {
  @override
  final String kind;

  _FakeSource(this.kind);

  @override
  Future<List<LocalEntry>> list(String id) async => <LocalEntry>[];

  @override
  String get rootLabel => '테스트';

  @override
  Future<String> readToCache(String id, String name) =>
      throw UnimplementedError();

  @override
  Future<void> rename(String id, bool isDir, String newName) async {}

  @override
  Future<void> delete(String id, bool isDir) async {}

  @override
  @override
  Future<Uint8List?> readRange(String id, int offset, int length) async =>
      null;
  @override
  Future<Uint8List?> thumbBytes(String id, {int size = 400}) async => null;
  @override
  Future<void> move(String id, bool isDir, String destDirId) async {
    throw UnsupportedError('move');
  }

  @override
  Future<void> copy(String id, bool isDir, String destDirId) async {
    throw UnsupportedError('copy');
  }
  Future<String> createDir(String parentId, String name) async => '';

  @override
  Future<List<LocalEntry>> search(String rootId, String query,
          {int limit = 300}) async =>
      <LocalEntry>[];

  @override
  void dispose() {}
}
