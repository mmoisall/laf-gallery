import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('감도 구간과 0.01% 최저 감도가 저장되고 복원된다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore store = SettingsStore.instance;

    expect(store.scrubberEdgeZonePercent, 15);
    expect(store.scrubberMinSensitivityPercent, 0.01);

    store.setScrubberEdgeZonePercent(23);
    store.setScrubberMinSensitivityPercent(0.01);
    await pumpEventQueue();
    await SettingsStore.init();

    expect(SettingsStore.instance.scrubberEdgeZonePercent, 23);
    expect(SettingsStore.instance.scrubberMinSensitivityPercent, 0.01);
  });

  test('기존 정수 최소 감도 설정을 읽는다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'scrubberMinSensitivity': 8,
      'scrubberEdgeZonePercent': 20,
    });
    await SettingsStore.init();

    expect(SettingsStore.instance.scrubberMinSensitivityPercent, 8.0);
    expect(SettingsStore.instance.scrubberEdgeZonePercent, 20);
  });

  test('감도와 가장자리 구간 설정은 허용 범위로 제한된다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore store = SettingsStore.instance;

    store.setScrubberEdgeZonePercent(100);
    store.setScrubberMinSensitivityPercent(0.0001);

    expect(store.scrubberEdgeZonePercent, 45);
    expect(store.scrubberMinSensitivityPercent, 0.01);
  });
}
