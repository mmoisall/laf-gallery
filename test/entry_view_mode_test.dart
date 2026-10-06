import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('entry zoom steps walk grid -> detail -> compact and back', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore s = SettingsStore.instance;

    s.setEntryViewMode(EntryViewMode.grid);
    s.setEntryColumns(8);
    expect(s.entryViewMode, EntryViewMode.grid);
    expect(s.entryColumns, 8);

    // 더 좁히면 자세히 → 간결.
    s.zoomOutEntries();
    expect(s.entryViewMode, EntryViewMode.detail);
    s.zoomOutEntries();
    expect(s.entryViewMode, EntryViewMode.compact);
    s.zoomOutEntries();
    expect(s.entryViewMode, EntryViewMode.compact);

    // 다시 넓히면 자세히 → 그리드(8열) → 열 감소.
    s.zoomInEntries();
    expect(s.entryViewMode, EntryViewMode.detail);
    s.zoomInEntries();
    expect(s.entryViewMode, EntryViewMode.grid);
    expect(s.entryColumns, 8);
    s.zoomInEntries();
    expect(s.entryColumns, 7);

    // 최소 열에서는 더 줄지 않는다.
    s.setEntryColumns(2);
    s.zoomInEntries();
    expect(s.entryColumns, 2);
    expect(s.entryViewMode, EntryViewMode.grid);
  });

  test('entry columns are clamped to 2..8', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore s = SettingsStore.instance;
    s.setEntryColumns(1);
    expect(s.entryColumns, 2);
    s.setEntryColumns(99);
    expect(s.entryColumns, 8);
  });

  test('엇갈림에서 줌아웃해 자세히로 갔다 돌아오면 그리드가 아니라 엇갈림이다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore s = SettingsStore.instance;

    s.setTileView(staggered: true, kind: StaggerKind.horizontal);
    expect(s.entryViewMode, EntryViewMode.staggered);
    expect(s.entryStaggerKind, StaggerKind.horizontal);

    // 8열까지 좁힌 뒤 한 번 더 → 자세히 → 간결.
    s.setEntryColumns(8);
    s.zoomOutEntries();
    expect(s.entryViewMode, EntryViewMode.detail);
    s.zoomOutEntries();
    expect(s.entryViewMode, EntryViewMode.compact);

    // 되돌아오면 들어가기 전 방식(엇갈림 가로)이 복원된다.
    s.zoomInEntries();
    expect(s.entryViewMode, EntryViewMode.detail);
    s.zoomInEntries();
    expect(s.entryViewMode, EntryViewMode.staggered);
    expect(s.entryStaggerKind, StaggerKind.horizontal);
    expect(s.entryColumns, 8);
  });

  test('엇갈림 종류를 고르면 보기 방식도 엇갈림으로 바뀐다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore s = SettingsStore.instance;

    s.setTileView(staggered: false);
    expect(s.entryViewMode, EntryViewMode.grid);

    s.setEntryStaggerKind(StaggerKind.both);
    expect(s.entryViewMode, EntryViewMode.staggered);
    expect(s.entryStaggerKind, StaggerKind.both);
    expect(s.lastTileMode, EntryViewMode.staggered);

    // 저장/복원.
    await pumpEventQueue();
    await SettingsStore.init();
    expect(SettingsStore.instance.entryStaggerKind, StaggerKind.both);
    expect(SettingsStore.instance.lastTileMode, EntryViewMode.staggered);
  });
}
