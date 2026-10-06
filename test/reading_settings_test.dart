import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ReadingSettingsStore.tabletProbeOverride = () => false;
  });

  tearDown(() {
    ReadingSettingsStore.tabletProbeOverride = null;
  });

  test('기본값과 내장 프리셋 3종', () async {
    await ReadingSettingsStore.init();
    final ReadingSettingsStore store = ReadingSettingsStore.instance;

    expect(store.global, const ReadingSettings());
    expect(store.global.flow, ReadingFlow.paged);
    expect(store.global.axis, ReadingAxis.horizontal);
    expect(store.global.pages, ReadingPages.one);
    expect(store.global.gap, 0);
    expect(store.global.fit, ReadingFit.contain);
    expect(store.global.textScale, 1.0);

    final List<ReadingPreset> presets = store.presets;
    expect(presets.length, 3);
    expect(
      presets.map((ReadingPreset p) => p.name),
      <String>['만화', '웹툰', '스캔본'],
    );
    expect(presets.every((ReadingPreset p) => p.builtIn), isTrue);

    final ReadingSettings comic =
        presets.firstWhere((ReadingPreset p) => p.name == '만화').settings;
    expect(comic.flow, ReadingFlow.paged);
    expect(comic.axis, ReadingAxis.horizontal);
    expect(comic.pages, ReadingPages.one);

    final ReadingSettings webtoon =
        presets.firstWhere((ReadingPreset p) => p.name == '웹툰').settings;
    expect(webtoon.flow, ReadingFlow.scroll);
    expect(webtoon.axis, ReadingAxis.vertical);
    expect(webtoon.pages, ReadingPages.off);
    expect(webtoon.gap, 0);

    final ReadingSettings scan =
        presets.firstWhere((ReadingPreset p) => p.name == '스캔본').settings;
    expect(scan.flow, ReadingFlow.paged);
    expect(scan.pages, ReadingPages.two);
    expect(scan.fit, ReadingFit.fitWidth);
  });

  test('JSON 왕복과 값 보정', () {
    const ReadingSettings s = ReadingSettings(
      flow: ReadingFlow.scroll,
      axis: ReadingAxis.vertical,
      pages: ReadingPages.auto,
      gap: 33,
      fit: ReadingFit.custom,
      customScale: 0.5,
      textScale: 1.7,
    );
    expect(ReadingSettings.fromJson(s.toJson()), s);

    final ReadingSettings clamped = ReadingSettings.fromJson(<String, Object?>{
      'gap': 999,
      'textScale': 99,
      'flow': 'nope',
      'pages': 2,
    });
    expect(clamped.gap, ReadingSettings.maxGap);
    expect(clamped.textScale, ReadingSettings.maxTextScale);
    expect(clamped.flow, ReadingFlow.paged); // 알 수 없는 값 -> 기본
    expect(clamped.pages, ReadingPages.two); // 정수 인덱스 허용

    expect(s.copyWith(gap: -5).gap, 0);
    expect(s.copyWith(textScale: 0.1).textScale, ReadingSettings.minTextScale);
  });

  test('전역 저장/복원 + reading. 접두어', () async {
    await ReadingSettingsStore.init();
    const ReadingSettings s = ReadingSettings(
      flow: ReadingFlow.scroll,
      axis: ReadingAxis.vertical,
      pages: ReadingPages.off,
      gap: 12,
      fit: ReadingFit.fitHeight,
      textScale: 1.4,
    );
    await ReadingSettingsStore.instance.saveGlobal(s);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ReadingSettingsStore.kGlobalKey), isNotNull);
    expect(prefs.getKeys().every((String k) => k.startsWith('reading.')), isTrue);

    await ReadingSettingsStore.init();
    expect(ReadingSettingsStore.instance.global, s);
  });

  test('콘텐츠별 값이 전역보다 우선', () async {
    await ReadingSettingsStore.init();
    const ReadingSettings global = ReadingSettings(gap: 4);
    const ReadingSettings content =
        ReadingSettings(gap: 20, fit: ReadingFit.fitWidth, pages: ReadingPages.two);
    await ReadingSettingsStore.instance.saveGlobal(global);
    await ReadingSettingsStore.instance.saveForContent('/a/b.cbz', content);

    await ReadingSettingsStore.init();
    final ReadingSettingsStore store = ReadingSettingsStore.instance;
    expect(store.forContent('/a/b.cbz'), content);
    expect(store.forContent('/a/other.txt'), global);
    // 저장하지 않은 콘텐츠 키는 전역을 그대로 돌려준다.
    expect(store.forContent('새키'), store.global);
  });

  test('프리셋 추가/삭제/저장', () async {
    await ReadingSettingsStore.init();
    const ReadingSettings s =
        ReadingSettings(flow: ReadingFlow.paged, pages: ReadingPages.auto);
    await ReadingSettingsStore.instance.savePreset('야간', s);

    expect(ReadingSettingsStore.instance.presets.length, 4);
    expect(
      ReadingSettingsStore.instance.presets.any(
        (ReadingPreset p) => p.name == '야간' && p.settings == s,
      ),
      isTrue,
    );

    await ReadingSettingsStore.init();
    expect(
      ReadingSettingsStore.instance.presets.any(
        (ReadingPreset p) => !p.builtIn && p.name == '야간' && p.settings == s,
      ),
      isTrue,
    );

    await ReadingSettingsStore.instance.deletePreset('야간');
    expect(
      ReadingSettingsStore.instance.presets.any(
        (ReadingPreset p) => p.name == '야간',
      ),
      isFalse,
    );

    // 내장 프리셋은 삭제되지 않는다.
    await ReadingSettingsStore.instance.deletePreset('만화');
    expect(ReadingSettingsStore.instance.presets.length, 3);
    expect(ReadingSettingsStore.instance.presets.first.builtIn, isTrue);
  });

  test('패드 감지 시 만화 프리셋 pages==two, 사용자 저장값은 보존', () async {
    ReadingSettingsStore.tabletProbeOverride = () => false;
    await ReadingSettingsStore.init();
    expect(
      ReadingSettingsStore.instance.presets
          .firstWhere((ReadingPreset p) => p.name == '만화')
          .settings
          .pages,
      ReadingPages.one,
    );

    ReadingSettingsStore.tabletProbeOverride = () => true;
    final ReadingPreset comic = ReadingSettingsStore.instance.presets
        .firstWhere((ReadingPreset p) => p.name == '만화');
    expect(comic.settings.pages, ReadingPages.two);
    // 패드에서도 다른 값은 그대로.
    expect(comic.settings.flow, ReadingFlow.paged);
    expect(comic.settings.axis, ReadingAxis.horizontal);
    expect(ReadingSettingsStore.isTabletDevice(), isTrue);

    // 사용자가 같은 이름으로 저장해도 내장 만화 프리셋(패드 보정)은 유지된다.
    const ReadingSettings mine = ReadingSettings(pages: ReadingPages.auto);
    await ReadingSettingsStore.instance.savePreset('만화', mine);
    final ReadingPreset stillComic = ReadingSettingsStore.instance.presets
        .firstWhere((ReadingPreset p) => p.name == '만화');
    expect(stillComic.builtIn, isTrue);
    expect(stillComic.settings.pages, ReadingPages.two);
  });
}
