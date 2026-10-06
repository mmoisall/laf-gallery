import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('탐색기 기본 화면 설정이 재시작 후에도 유지된다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore s = SettingsStore.instance;

    expect(s.explorerRootMode, ExplorerRootMode.localRoot);

    s.setExplorerRootMode(ExplorerRootMode.devicePhotos);
    await pumpEventQueue();
    expect(s.explorerRootMode, ExplorerRootMode.devicePhotos);

    // 다음 실행에서 디스크에서 다시 읽는다.
    await SettingsStore.init();
    expect(SettingsStore.instance.explorerRootMode,
        ExplorerRootMode.devicePhotos);

    SettingsStore.instance.setExplorerRootMode(ExplorerRootMode.lastView);
    await pumpEventQueue();
    await SettingsStore.init();
    expect(SettingsStore.instance.explorerRootMode,
        ExplorerRootMode.lastView);
  });

  test('갤러리모드 폴더/파일 구분 토글이 저장된다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    expect(SettingsStore.instance.gallerySplitFolders, isTrue);

    SettingsStore.instance.setGallerySplitFolders(false);
    await pumpEventQueue();
    await SettingsStore.init();
    expect(SettingsStore.instance.gallerySplitFolders, isFalse);
  });

  test('라벨 토글과 종류별 감춤 단계가 저장된다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore s = SettingsStore.instance;

    s.setGalleryContentLabels(false);
    s.setPhotoLabelMinColumns(6);
    s.setPhotoLabelsEnabled(false);
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await SettingsStore.init();
    final SettingsStore r = SettingsStore.instance;
    expect(r.galleryContentLabels, isFalse);
    expect(r.photoLabelMinColumns, 6);
    expect(r.photoLabelsEnabled, isFalse);
    // 다시 켜면 마지막으로 쓰던 종류로 돌아온다.
    r.setPhotoLabelsEnabled(true);
    expect(r.photoLabelsEnabled, isTrue);
    expect(r.photoLabel, PhotoLabel.time);
  });
}
