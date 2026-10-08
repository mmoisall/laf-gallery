import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/gallery_screen.dart';
import 'package:laf_gallery/widgets.dart' show ScrollChromeController;
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
);

void main() {
  late _DelayedPhotoManagerPlugin plugin;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
  });

  tearDown(() {
    if (!plugin.finalPage.isCompleted) plugin.finalPage.complete();
    PhotoManager.withPlugin(PhotoManagerPlugin());
  });

  testWidgets(
    'progress remains visible and the gallery scrolls during background paging',
    (WidgetTester tester) async {
      final List<AssetEntity> assets = List<AssetEntity>.generate(
        600,
        (int i) => AssetEntity(
          id: 'asset-$i',
          typeInt: AssetType.image.index,
          width: 1,
          height: 1,
          title: 'photo-$i.jpg',
          createDateSecond: 1760000000,
        ),
      );
      plugin = _DelayedPhotoManagerPlugin(assets);
      PhotoManager.withPlugin(plugin);

      await tester.pumpWidget(
        MaterialApp(home: GalleryScreen(chrome: ScrollChromeController())),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(find.textContaining('400 / 600'), findsOneWidget);
      expect(find.byType(AssetThumb), findsWidgets);

      final ScrollPosition position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      await tester.drag(find.byType(AssetThumb).first, const Offset(0, -80));
      await tester.pump();
      expect(position.pixels, greaterThan(0));
      expect(find.textContaining('400 / 600'), findsOneWidget);

      plugin.finalPage.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.textContaining('400 / 600'), findsNothing);
    },
  );
}

class _DelayedPhotoManagerPlugin extends PhotoManagerPlugin {
  _DelayedPhotoManagerPlugin(this.assets);

  final List<AssetEntity> assets;
  final Completer<void> finalPage = Completer<void>();
  final AssetPathEntity allPhotos = AssetPathEntity(
    id: 'all',
    name: '전체 사진',
    isAll: true,
  );

  @override
  Future<PermissionState> requestPermissionExtend(
    PermissionRequestOption requestOption,
  ) async => PermissionState.authorized;

  @override
  Future<List<AssetPathEntity>> getAssetPathList({
    bool hasAll = true,
    bool onlyAll = false,
    RequestType type = RequestType.common,
    PMFilter? filterOption,
    required PMPathFilter pathFilterOption,
  }) async => <AssetPathEntity>[allPhotos];

  @override
  Future<int> getAssetCountFromPath(AssetPathEntity path) async =>
      assets.length;

  @override
  Future<List<AssetEntity>> getAssetListPaged(
    String id, {
    required PMFilter? optionGroup,
    int page = 0,
    int size = 15,
    RequestType type = RequestType.common,
  }) async {
    if (page == 2) await finalPage.future;
    return assets.skip(page * size).take(size).toList(growable: false);
  }

  @override
  Future<Uint8List?> getThumbnail({
    required String id,
    required ThumbnailOption option,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
  }) async => _png;
}
