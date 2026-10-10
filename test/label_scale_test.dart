import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
  });

  test('라벨 크기: 전체로 조절하면 모든 탭에 같은 값이 적용된다', () {
    final SettingsStore s = SettingsStore.instance;
    expect(s.labelFontPerTab, isFalse);
    expect(s.galleryLabelFontScale, 1.0);
    expect(s.favoritesLabelFontScale, 1.0);

    s.setLabelFontScale(1.4);
    expect(s.galleryLabelFontScale, closeTo(1.4, 0.001));
    expect(s.favoritesLabelFontScale, closeTo(1.4, 0.001));
  });

  test('라벨 크기: 탭마다 따로 조절하면 각 탭 값이 따로 적용된다', () {
    final SettingsStore s = SettingsStore.instance;
    s.setLabelFontPerTab(true);
    s.setLabelFontScaleGallery(1.6);
    s.setLabelFontScaleFavorites(0.8);

    expect(s.galleryLabelFontScale, closeTo(1.6, 0.001));
    expect(s.favoritesLabelFontScale, closeTo(0.8, 0.001));

    // 다시 전체 조절로 돌리면 두 탭이 전체 값으로 돌아온다.
    s.setLabelFontPerTab(false);
    s.setLabelFontScale(1.2);
    expect(s.galleryLabelFontScale, closeTo(1.2, 0.001));
    expect(s.favoritesLabelFontScale, closeTo(1.2, 0.001));
  });

  test('라벨 크기는 0.7~1.8 범위로 잘린다', () {
    final SettingsStore s = SettingsStore.instance;
    s.setLabelFontScale(9);
    expect(s.labelFontScale, closeTo(1.8, 0.001));
    s.setLabelFontScale(0.1);
    expect(s.labelFontScale, closeTo(0.7, 0.001));
  });
}
