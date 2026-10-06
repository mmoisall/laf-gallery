import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('gallery album scope survives a restart and can be cleared', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    expect(SettingsStore.instance.galleryAlbumIds, isEmpty);

    SettingsStore.instance.setGalleryAlbumIds(<String>['album-a', 'album-b']);
    await pumpEventQueue();
    expect(
      SettingsStore.instance.galleryAlbumIds,
      <String>{'album-a', 'album-b'},
    );

    // Re-running init() mirrors the next app launch reading from disk.
    await SettingsStore.init();
    expect(
      SettingsStore.instance.galleryAlbumIds,
      <String>{'album-a', 'album-b'},
    );

    SettingsStore.instance.setGalleryAlbumIds(const <String>[]);
    await pumpEventQueue();
    await SettingsStore.init();
    expect(SettingsStore.instance.galleryAlbumIds, isEmpty);
  });
}
