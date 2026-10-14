import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/local_fs.dart';
import 'package:laf_gallery/data/net_fs_source.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/remote_client.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 원격 클라이언트 흉내. 호출 기록을 남긴다.
class _FakeClient implements RemoteClient {
  _FakeClient(this.listing, {this.shares = const <RemoteEntry>[]});

  final Map<String, List<RemoteEntry>> listing;
  final List<RemoteEntry> shares;

  int connects = 0;
  int disposes = 0;
  bool failConnect = false;
  final List<String> listed = <String>[];
  final List<String> downloads = <String>[];

  /// 원격 썸네일 요청 기록(`path|size`)과 돌려줄 바이트.
  final List<String> thumbs = <String>[];
  Uint8List? thumbBytes;

  @override
  String get rootPath => '/';

  @override
  Future<void> connect() async {
    connects++;
    if (failConnect) throw StateError('연결 실패');
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    listed.add(path);
    return listing[path] ?? <RemoteEntry>[];
  }

  @override
  Future<List<RemoteEntry>> listShares() async => shares;

  @override
  Future<Uint8List?> readRange(String path, int offset, int length) async =>
      null;
  @override
  Future<Uint8List?> thumbnail(String path, {int size = 400}) async {
    thumbs.add('$path|$size');
    return thumbBytes;
  }
  @override
  Future<String> download(String path, String name) async {
    downloads.add('$path|$name');
    return '/tmp/$name';
  }

  @override
  Future<void> dispose() async => disposes++;
}

SavedServer _server({
  String protocol = 'ftp',
  String root = '/',
  bool smbSeal = true,
}) =>
    SavedServer(
      id: '1',
      name: 'NAS',
      protocol: protocol,
      host: 'host',
      port: 21,
      user: 'u',
      pass: 'p',
      root: root,
      smbSeal: smbSeal,
      smbVersion: 1,
    );

RemoteEntry _file(String name, {bool isDir = false, int size = 0, String? path}) =>
    RemoteEntry(
      name: name,
      path: path ?? '/dir/$name',
      isDir: isDir,
      size: size,
    );

void main() {
  test('동시성: FTP는 다운로드 1, SMB는 설정값(헤더는 최대 4)', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    SettingsStore.instance.setNetworkConcurrency(6);

    final NetFsSource ftp = NetFsSource(_server(), client: _FakeClient({}));
    expect(ftp.downloadConcurrency, 1, reason: 'FTP는 연결 하나를 공유한다');
    expect(ftp.headerConcurrency, 4, reason: '헤더는 전용 연결이라 최대 4' );

    final NetFsSource smb = NetFsSource(
      _server(protocol: 'smb', root: ''),
      client: _FakeClient({}),
    );
    expect(smb.downloadConcurrency, 6, reason: 'SMB는 풀이라 설정값을 쓴다');
  });


  test('FTP: 목록을 폴더 먼저/이름순으로 매핑하고 숨김 파일은 뺀다', () async {
    final _FakeClient client = _FakeClient(<String, List<RemoteEntry>>{
      '/': <RemoteEntry>[
        _file('b.png', size: 10),
        _file('sub', isDir: true),
        _file('.hidden'),
        _file('a.png', size: 20),
      ],
    });
    final NetFsSource src = NetFsSource(_server(), client: client);

    expect(src.kind, 'net');
    expect(src.rootLabel, 'NAS');

    final List<LocalEntry> entries = await src.list('/');
    expect(entries.map((LocalEntry e) => e.name).toList(),
        <String>['sub', 'a.png', 'b.png']);
    expect(entries.first.isDir, isTrue);
    expect(entries[1].size, 20);
    // 원격 항목에는 수정 시각이 없다.
    expect(entries.last.mtimeMs, isNull);
  });

  test('연결은 한 번만 하고 빈 id는 소스 루트 경로로 조회한다', () async {
    final _FakeClient client = _FakeClient(<String, List<RemoteEntry>>{
      '/': <RemoteEntry>[_file('a.png')],
    });
    final NetFsSource src = NetFsSource(_server(), client: client);

    await src.list('');
    await src.list('/');
    expect(client.connects, 1);
    expect(client.listed, <String>['/', '/']);
  });

  test('readToCache는 원격 경로/이름으로 내려받는다', () async {
    final _FakeClient client = _FakeClient(<String, List<RemoteEntry>>{});
    final NetFsSource src = NetFsSource(_server(), client: client);

    final String local = await src.readToCache('/dir/a.png', 'a.png');
    expect(local, '/tmp/a.png');
    expect(client.downloads, <String>['/dir/a.png|a.png']);
  });

  test('thumbBytes는 원격 썸네일에 위임하고, 없으면 null', () async {
    final _FakeClient client = _FakeClient(<String, List<RemoteEntry>>{});
    client.thumbBytes = Uint8List.fromList(<int>[1, 2, 3]);
    final NetFsSource src = NetFsSource(
      _server(protocol: 'gdrive', root: 'root'),
      client: client,
    );

    expect(await src.thumbBytes('f1', size: 128), <int>[1, 2, 3]);
    expect(client.thumbs, <String>['f1|128']);

    // 썸네일을 못 주면 null(호출측이 전체 다운로드로 넘어간다).
    client.thumbBytes = null;
    expect(await src.thumbBytes('f2'), isNull);

    // 빈 id는 요청조차 보내지 않는다.
    expect(await src.thumbBytes(''), isNull);
    expect(client.thumbs, <String>['f1|128', 'f2|400']);
  });

  test('SMB 공유가 없으면 공유 목록을 보여주고, 고르면 그 공유를 루트로 다시 연결한다',
      () async {
    final _FakeClient client = _FakeClient(
      <String, List<RemoteEntry>>{
        '': <RemoteEntry>[_file('movie.mkv', size: 5)],
      },
      shares: <RemoteEntry>[
        _file('share1', isDir: true, path: 'share1'),
        _file('share2', isDir: true, path: 'share2'),
      ],
    );
    final NetFsSource src = NetFsSource(_server(protocol: 'smb', root: ''), client: client);

    final List<LocalEntry> shares = await src.list('');
    expect(shares.map((LocalEntry e) => e.name).toList(),
        <String>['share1', 'share2']);
    expect(shares.every((LocalEntry e) => e.isDir), isTrue);

    // 공유를 고르면 공유 루트('')부터 목록을 준다.
    final List<LocalEntry> inside = await src.list('share1');
    expect(inside.map((LocalEntry e) => e.name).toList(), <String>['movie.mkv']);
    expect(client.listed, <String>['']);
    expect(src.rootLabel, 'NAS/share1');

    // 다시 최상위로 돌아오면 공유 목록.
    final List<LocalEntry> back = await src.list('');
    expect(back.map((LocalEntry e) => e.name).toList(),
        <String>['share1', 'share2']);
    expect(src.rootLabel, 'NAS');
  });

  test('편집/검색은 지원하지 않는다', () async {
    final _FakeClient client = _FakeClient(<String, List<RemoteEntry>>{});
    final NetFsSource src = NetFsSource(_server(), client: client);

    expect(() => src.rename('a', false, 'b'), throwsUnsupportedError);
    expect(() => src.delete('a', false), throwsUnsupportedError);
    expect(() => src.createDir('', 'new'), throwsUnsupportedError);
    expect(await src.search('', 'a'), isEmpty);
  });

  test('dispose는 멱등이고 클라이언트를 정리한다', () async {
    final _FakeClient client = _FakeClient(<String, List<RemoteEntry>>{});
    final NetFsSource src = NetFsSource(_server(), client: client);
    await src.list('');

    src.dispose();
    src.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(client.disposes, 1);
  });

  test('연결 실패는 그대로 알리고 다음 호출에서 다시 시도한다', () async {
    final _FakeClient client = _FakeClient(<String, List<RemoteEntry>>{})
      ..failConnect = true;
    final NetFsSource src = NetFsSource(_server(), client: client);

    await expectLater(src.list(''), throwsStateError);
    await expectLater(src.list(''), throwsStateError);
    expect(client.connects, 2);
  });
}
