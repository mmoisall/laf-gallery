import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/folder_prefs_store.dart';
import 'package:laf_gallery/data/local_fs.dart';
import 'package:laf_gallery/data/local_sort.dart';
import 'package:laf_gallery/data/net_fs_source.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    await FolderPrefsStore.init();
  });

  test('폴더 기록이 전역 기본값보다 우선한다', () async {
    SettingsStore.instance.setGallerySort(LocalSortBy.size, false);

    FolderPrefsStore.instance.put(
      'direct:/DCIM/Trip',
      const FolderPrefs(
        by: LocalSortBy.date,
        asc: true,
        mode: EntryViewMode.staggered,
        kind: StaggerKind.both,
        cols: 6,
      ),
    );

    final FolderPrefs? p = FolderPrefsStore.instance.get('direct:/DCIM/Trip');
    expect(p, isNotNull);
    expect(p!.by, LocalSortBy.date);
    expect(p.asc, isTrue);
    expect(p.mode, EntryViewMode.staggered);
    expect(p.kind, StaggerKind.both);
    expect(p.cols, 6);
  });

  test('기록이 없으면 전역 기본 정렬을 쓴다', () async {
    SettingsStore.instance.setGallerySort(LocalSortBy.created, false);

    expect(FolderPrefsStore.instance.get('direct:/none'), isNull);
    expect(FolderPrefsStore.instance.globalSortBy, LocalSortBy.created);
    expect(FolderPrefsStore.instance.globalSortAsc, isFalse);
  });

  test('전역 기본값과 같아지면 폴더 기록을 지운다', () async {
    SettingsStore.instance.setGallerySort(LocalSortBy.name, true);
    FolderPrefsStore.instance.put(
      'direct:/a',
      const FolderPrefs(by: LocalSortBy.size, asc: false),
    );
    expect(FolderPrefsStore.instance.count, 1);
    FolderPrefsStore.instance.remove('direct:/a');
    expect(FolderPrefsStore.instance.count, 0);
    expect(FolderPrefsStore.instance.get('direct:/a'), isNull);
  });

  test('LRU 상한을 넘으면 오래된 기록부터 지운다', () async {
    SettingsStore.instance.setFolderPrefsLimit(50);

    for (int i = 0; i < 60; i++) {
      FolderPrefsStore.instance.put(
        'direct:/f$i',
        FolderPrefs(by: LocalSortBy.name, asc: true, used: i),
      );
    }

    expect(FolderPrefsStore.instance.count, 50);
    // 가장 먼저 넣은 것들은 밀려나고 마지막 것들은 남는다.
    expect(FolderPrefsStore.instance.get('direct:/f0'), isNull);
    expect(FolderPrefsStore.instance.get('direct:/f59'), isNotNull);
  });

  test('folderPrefsLimit는 50~2000으로 클램프한다', () {
    SettingsStore.instance.setFolderPrefsLimit(10);
    expect(SettingsStore.instance.folderPrefsLimit, 50);
    SettingsStore.instance.setFolderPrefsLimit(5000);
    expect(SettingsStore.instance.folderPrefsLimit, 2000);
    SettingsStore.instance.setFolderPrefsLimit(300);
    expect(SettingsStore.instance.folderPrefsLimit, 300);
  });

  test('clearAll은 기록을 모두 지운다', () async {
    FolderPrefsStore.instance.put(
      'direct:/a',
      const FolderPrefs(by: LocalSortBy.size),
    );
    FolderPrefsStore.instance.put(
      'direct:/b',
      const FolderPrefs(by: LocalSortBy.type),
    );
    expect(FolderPrefsStore.instance.count, 2);

    await FolderPrefsStore.instance.clearAll();
    expect(FolderPrefsStore.instance.count, 0);
    expect(FolderPrefsStore.instance.get('direct:/a'), isNull);
    expect(FolderPrefsStore.instance.get('direct:/b'), isNull);
  });

  test('저장하고 다시 읽으면 기록이 남는다', () async {
    FolderPrefsStore.instance.put(
      'direct:/keep',
      const FolderPrefs(
        by: LocalSortBy.type,
        asc: false,
        mode: EntryViewMode.staggered,
        kind: StaggerKind.horizontal,
        cols: 2,
      ),
    );
    await FolderPrefsStore.instance.flush();

    await FolderPrefsStore.init();
    final FolderPrefs? p = FolderPrefsStore.instance.get('direct:/keep');
    expect(p, isNotNull);
    expect(p!.by, LocalSortBy.type);
    expect(p.asc, isFalse);
    expect(p.mode, EntryViewMode.staggered);
    expect(p.kind, StaggerKind.horizontal);
    expect(p.cols, 2);
  });

  group('scopeKey 정규화', () {
    final DirectFsSource direct = DirectFsSource();

    test('중복 슬래시와 후행 슬래시를 정리한다', () {
      expect(folderScopeKey(direct, '/a//b/'), 'direct:/a/b');
      expect(
        folderScopeKey(direct, r'/a\b'),
        folderScopeKey(direct, '/a//b//'),
      );
    });

    test('SAF는 content:// 스킴을 보존한다', () {
      final SafFsSource saf = SafFsSource('content://com.x/tree/a/', 'A');
      expect(
        folderScopeKey(saf, 'content://com.x/tree/a//'),
        'saf:content://com.x/tree/a',
      );
    });

    test('네트워크는 서버 id를 앞에 붙인다', () {
      final NetFsSource net = NetFsSource(
        SavedServer(
          id: 's1',
          name: 'server',
          protocol: 'ftp',
          host: 'example.com',
        ),
      );
      expect(
        folderScopeKey(net, '/share/dir/', serverId: 's1'),
        'net:s1:/share/dir',
      );
    });

    test('소스가 없으면 direct로 본다', () {
      expect(folderScopeKey(null, 'x/y/'), 'direct:x/y');
    });
  });
}
