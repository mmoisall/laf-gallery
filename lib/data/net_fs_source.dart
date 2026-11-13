import 'dart:async';
import 'dart:typed_data';

import 'local_fs.dart';
import 'network_store.dart';
import 'remote_client.dart';
import 'settings_store.dart';

/// SMB/FTP/WebDAV/Google Drive 서버를 로컬 소스처럼 다루는 어댑터.
///
/// - SMB에서 시작 경로([SavedServer.root])가 비어 있으면 공유 목록을 최상위로
///   보여준다. 공유를 고르면 그 공유를 루트로 클라이언트를 다시 만든다.
/// - 경로 규칙: SMB/WebDAV는 루트 기준 상대경로('' = 루트),
///   FTP는 '/a/b' 절대 posix 경로다. 이 변환은 [list]/[readToCache]가
///   [NetFsSource] 안에서만 다룬다. WebDAV는 [SavedServer.host]에 들어 있는
///   URL의 경로가 루트다(시작 경로 설정은 쓰지 않는다).
///   Google Drive는 경로 대신 **파일 ID**를 쓰고, 루트 ID는
///   [SavedServer.root](비면 'root')다.
/// - 편집(이름변경/삭제/새 폴더/검색)은 지원하지 않는다.
class NetFsSource implements LocalFsSource {
  factory NetFsSource(
    SavedServer server, {
    String? share,
    RemoteClient? client,
  }) => NetFsSource._(server, share, client, server.smbSeal);

  NetFsSource._(this.server, this._share, this._injected, this._seal);

  final SavedServer server;

  /// 테스트 주입용 클라이언트. 주면 만들어 쓰지 않는다.
  final RemoteClient? _injected;

  /// 고른 공유 이름(null/'' 이면 아직 공유를 고르지 않음).
  String? _share;

  /// SMB 재시도를 위해 seal을 낮출 수 있다(서버가 암호화를 요구하지 않을 때).
  bool _seal;

  RemoteClient? _client;
  Future<void>? _connecting;
  bool _disposed = false;

  /// 공유 목록 화면에서 어떤 id가 공유인지 구분하려고 기억해 둔다.
  Set<String> _shareNames = <String>{};

  /// 전체 다운로드 동시 상한.
  ///
  /// FTP는 연결 하나를 공유해 동시 전송을 견디지 못하므로 1로 두고,
  /// SMB는 풀(pool)을, WebDAV와 Google Drive는 HTTP라 병렬 연결을 쓸 수
  /// 있으므로 설정값(네트워크 동시 요청 수)까지 허용한다.
  int get _maxConcurrent {
    final String p = server.protocol;
    if (p != 'smb' && p != 'webdav' && p != 'gdrive' && p != 'mega') {
      return 1;
    }
    final int v = _settingsConcurrency;
    return v < 1 ? 1 : v;
  }

  /// 헤더(앞부분) 읽기 상한.
  ///
  /// 헤더는 전용 짧은 연결을 쓰고 금방 끝나므로 조금 더 허용한다(최대 4).
  int get _maxHeaderConcurrent {
    final int v = _settingsConcurrency;
    if (v < 1) return 1;
    return v > 4 ? 4 : v;
  }

  int get _settingsConcurrency {
    try {
      return SettingsStore.instance.networkConcurrency;
    } catch (_) {
      return 1;
    }
  }

  /// 테스트/진단용: 지금 적용되는 동시 상한.
  int get downloadConcurrency => _maxConcurrent;
  int get headerConcurrency => _maxHeaderConcurrent;

  int _activeReads = 0;
  final List<Completer<void>> _readWaiters = <Completer<void>>[];

  int _activeHeaders = 0;
  final List<Completer<void>> _headerWaiters = <Completer<void>>[];

  @override
  String get kind => 'net';

  @override
  bool get canMutate => false;

  @override
  String get rootLabel {
    final String? s = _share;
    return (s == null || s.isEmpty) ? server.name : '${server.name}/$s';
  }

  bool get _isSmb => server.protocol == 'smb';

  /// SMB인데 시작 경로에 공유가 지정되지 않은 경우.
  bool get _emptyRoot =>
      _isSmb && (server.root.trim().isEmpty || server.root.trim() == '/');

  RemoteClient _build() =>
      _injected ??
      buildRemoteClient(
        protocol: server.protocol,
        host: server.host,
        port: server.port,
        user: server.user,
        pass: server.pass,
        root: _share ?? server.root,
        seal: _seal,
        smbVersion: server.smbVersion,
        link: server.link,
      );

  RemoteClient get _ensureClient => _client ??= _build();

  /// 연결을 한 번만 수행한다. 진행 중이면 같은 Future를 공유한다.
  Future<void> _ensureConnected() {
    final Future<void>? existing = _connecting;
    if (existing != null) return existing;
    final Future<void> f = _connectOnce();
    _connecting = f;
    // 실패하면 다음 호출에서 다시 시도할 수 있게 진행 표시를 비운다.
    unawaited(
      f.then(
        (_) {},
        onError: (Object _) {
          if (identical(_connecting, f)) _connecting = null;
        },
      ),
    );
    return f;
  }

  Future<void> _connectOnce() async {
    final RemoteClient c = _ensureClient;
    try {
      await c.connect();
    } catch (_) {
      // 서버가 SMB3 암호화를 요구하지 않으면 seal 없이 한 번 더 시도한다.
      if (_isSmb && _seal && _injected == null) {
        _seal = false;
        _client = null;
        c.dispose().ignore();
        await _ensureClient.connect();
        return;
      }
      rethrow;
    }
  }

  List<LocalEntry> _map(List<RemoteEntry> entries) {
    final List<LocalEntry> out = <LocalEntry>[
      for (final RemoteEntry e in entries)
        if (!e.name.startsWith('.'))
          LocalEntry(
            name: e.name,
            id: e.path,
            isDir: e.isDir,
            size: e.size,
            // RemoteEntry에는 수정 시각이 없다. 날짜 정렬/상세는 이번 범위 밖.
            mtimeMs: null,
          ),
    ];
    out.sort((LocalEntry a, LocalEntry b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  /// id를 클라이언트가 이해하는 경로로 바꾼다.
  ///
  /// 공유를 고른 뒤에는 그 공유가 루트이므로 공유 이름 id를 ''로 되돌린다.
  String _pathForId(String id) {
    final String? s = _share;
    if (s != null && s.isNotEmpty && id == s) return '';
    return id;
  }

  /// 공유 선택을 해제하고 공유 목록(최상위)으로 되돌린다.
  Future<void> _resetShare() async {
    final RemoteClient? old = _client;
    _client = null;
    _connecting = null;
    _share = null;
    old?.dispose().ignore();
  }

  Future<void> _switchShare(String name) async {
    final RemoteClient? old = _client;
    _client = null;
    _connecting = null;
    _share = name;
    old?.dispose().ignore();
    await _ensureConnected();
  }

  Future<T> _withReadSlot<T>(Future<T> Function() task) async {
    if (_activeReads >= _maxConcurrent) {
      // 슬롯이 날 때까지 기다린다(끝난 작업이 슬롯을 그대로 물려준다).
      final Completer<void> waiter = Completer<void>();
      _readWaiters.add(waiter);
      await waiter.future;
    } else {
      _activeReads++;
    }
    try {
      return await task();
    } finally {
      if (_readWaiters.isNotEmpty) {
        _readWaiters.removeAt(0).complete();
      } else {
        _activeReads--;
      }
    }
  }

  @override
  Future<List<LocalEntry>> list(String id) async {
    if (_emptyRoot) {
      // 최상위(공유 목록)다. 공유를 고른 뒤 다시 올라오면 목록으로 되돌린다.
      if (id.isEmpty) {
        if (_share != null) await _resetShare();
        // 공유 목록은 connect 없이 바로 조회한다(NetworkBrowserScreen과 동일).
        final List<RemoteEntry> shares = await _ensureClient.listShares();
        _shareNames = <String>{for (final RemoteEntry s in shares) s.name};
        return _map(shares);
      }
      // 공유 이름을 고르면 그 공유를 루트로 다시 연결한다.
      if (_share != id && _shareNames.contains(id)) {
        await _switchShare(id);
        return _map(await _ensureClient.list(''));
      }
    }
    await _ensureConnected();
    // 빈 id는 소스 루트다(FTP는 설정한 시작 경로, SMB는 공유/서버 루트).
    final String path = id.isEmpty ? _ensureClient.rootPath : _pathForId(id);
    return _map(await _ensureClient.list(path));
  }

  /// 헤더 전용 슬롯(전체 다운로드와 분리해 서로 막지 않게 한다).
  Future<T> _withHeaderSlot<T>(Future<T> Function() task) async {
    final int max = _maxHeaderConcurrent;
    if (_activeHeaders >= max) {
      final Completer<void> waiter = Completer<void>();
      _headerWaiters.add(waiter);
      await waiter.future;
    } else {
      _activeHeaders++;
    }
    try {
      return await task();
    } finally {
      if (_headerWaiters.isNotEmpty) {
        _headerWaiters.removeAt(0).complete();
      } else {
        _activeHeaders--;
      }
    }
  }

  @override
  Future<Uint8List?> readRange(String id, int offset, int length) {
    if (id.isEmpty) return Future<Uint8List?>.value();
    return _withHeaderSlot(() async {
      try {
        await _ensureConnected();
        return await _ensureClient.readRange(id, offset, length);
      } catch (_) {
        return null;
      }
    });
  }

  /// 서버가 직접 주는 작은 썸네일 바이트(없으면 null).
  ///
  /// 헤더 읽기와 같은 슬롯을 쓴다(짧고 잦은 요청). Google Drive만 값을 주고,
  /// 나머지는 null이라 호출측이 전체 다운로드로 넘어간다.
  @override
  Future<Uint8List?> thumbBytes(String id, {int size = 400}) {
    if (id.isEmpty) return Future<Uint8List?>.value();
    return _withHeaderSlot(() async {
      try {
        await _ensureConnected();
        return await _ensureClient.thumbnail(id, size: size);
      } catch (_) {
        return null;
      }
    });
  }

  @override
  Future<String> readToCache(String id, String name) => _withReadSlot(() async {
    await _ensureConnected();
    // 파일 id는 이미 공유 루트/서버 루트 기준 경로다(공유 루트 nav 항목이 아님).
    return _ensureClient.download(id, name);
  });

  @override
  Future<void> rename(String id, bool isDir, String newName) async {
    throw UnsupportedError('네트워크 저장공간에서는 이름을 바꿀 수 없습니다');
  }

  @override
  Future<void> delete(String id, bool isDir) async {
    throw UnsupportedError('네트워크 저장공간에서는 삭제할 수 없습니다');
  }

  @override
  Future<void> move(String id, bool isDir, String destDirId) async {
    throw UnsupportedError('네트워크 저장공간에서는 이동할 수 없습니다');
  }

  @override
  Future<void> copy(String id, bool isDir, String destDirId) async {
    throw UnsupportedError('네트워크 저장공간에서는 복사할 수 없습니다');
  }

  @override
  Future<void> createDir(String parentId, String name) async {
    throw UnsupportedError('네트워크 저장공간에서는 폴더를 만들 수 없습니다');
  }

  @override
  Future<List<LocalEntry>> search(
    String rootId,
    String query, {
    int limit = 300,
  }) async => <LocalEntry>[];

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final RemoteClient? c = _client;
    _client = null;
    c?.dispose().ignore();
  }
}
