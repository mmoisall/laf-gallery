import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'ftp_range_reader.dart';
import 'gdrive_auth.dart';
import 'gdrive_client.dart';
import 'mega_client.dart';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:ftpconnect/ftpconnect.dart';
import 'package:xml/xml.dart';

class RemoteEntry {
  final String name;
  final String path;
  final bool isDir;
  final int size;

  const RemoteEntry({
    required this.name,
    required this.path,
    required this.isDir,
    required this.size,
  });
}

abstract class RemoteClient {
  /// Initial browse path. FTP starts at '/', SMB at the share root ''.
  String get rootPath;

  Future<void> connect();

  Future<List<RemoteEntry>> list(String path);

  /// Lists available shares (SMB only). Returns an empty list for FTP.
  Future<List<RemoteEntry>> listShares();

  Future<String> download(String path, String name);

  /// 파일 일부만 읽는다(헤더 확인용). 지원하지 않으면 null.
  Future<Uint8List?> readRange(String path, int offset, int length) async =>
      null;

  /// 서버가 직접 주는 작은 썸네일 바이트(있으면). 지원하지 않으면 null.
  ///
  /// 원본을 통째로 내려받지 않고 타일 이미지를 얻기 위해 쓴다. SMB/WebDAV/FTP는
  /// 썸네일 API가 없어 null을 준다(호출측은 전체 다운로드로 넘어간다).
  Future<Uint8List?> thumbnail(String path, {int size = 400}) async => null;

  Future<void> dispose();
}

/// SMB dialect choices shown in the server editor.
const List<String> kSmbVersions = <String>[
  'any',
  'any3',
  'v311',
  'v302',
  'v300',
  'any2',
  'v210',
];

Smb2Version smb2VersionFromIndex(int index) => switch (index) {
      2 => Smb2Version.v311,
      3 => Smb2Version.v302,
      4 => Smb2Version.v300,
      5 => Smb2Version.any2,
      6 => Smb2Version.v210,
      1 => Smb2Version.any3,
      _ => Smb2Version.any,
    };

String _joinPath(String base, String name) {
  final String b = base.isEmpty || base == '/' ? '/' : base;
  if (b.endsWith('/')) return '$b$name';
  return '$b/$name';
}

/// 내려받은 파일 이름에서 경로 문자를 지운다(원격 이름을 로컬 파일명으로 쓸 때).
String sanitizeRemoteName(String name) =>
    name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

class FtpRemoteClient implements RemoteClient {
  final String host;
  final int? port;
  final String user;
  final String pass;
  final String root;

  FTPConnect? _ftp;

  /// FTP 제어 연결은 한 번에 한 명령만 처리할 수 있다.
  ///
  /// 여러 항목을 동시에 내려받으면 PASV 응답이 뒤섞여 SIZE/RETR 응답이
  /// 어긋난다(실기에서 `SIZE ... Response: null`로 다운로드 실패).
  /// 모든 제어 명령을 직렬화한다.
  Future<void> _tail = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() task) {
    final Completer<void> done = Completer<void>();
    final Future<void> previous = _tail;
    _tail = done.future;
    return previous.then((_) => task()).whenComplete(done.complete);
  }

  FtpRemoteClient({
    required this.host,
    required this.user,
    required this.pass,
    this.port,
    this.root = '/',
  });

  @override
  String get rootPath => root.isEmpty ? '/' : root;

  @override
  Future<void> connect() => _serialized(() async {
        final FTPConnect ftp = FTPConnect(
          host,
          port: (port == null || port == 0) ? null : port,
          user: user,
          pass: pass,
          timeout: 20,
          listCommand: ListCommand.list,
        );
        final bool ok = await ftp.connect();
        if (!ok) throw Exception('FTP 연결에 실패했습니다');
        _ftp = ftp;
      });

  @override
  Future<List<RemoteEntry>> list(String path) => _serialized(() async {
        final String p = path.isEmpty ? '/' : path;
        final List<FTPEntry> entries = await _ftp!.listDirectoryContent(p);
        return entries
            .where((FTPEntry e) => e.name != '.' && e.name != '..')
            .map((FTPEntry e) => RemoteEntry(
                  name: e.name,
                  path: _joinPath(p, e.name),
                  isDir: e.type == FTPEntryType.dir,
                  size: e.size ?? 0,
                ))
            .toList();
      });

  @override
  Future<List<RemoteEntry>> listShares() async => <RemoteEntry>[];

  @override
  Future<String> download(String path, String name) =>
      _serialized(() async {
        final Directory dir =
            Directory.systemTemp.createTempSync('laf_remote_');
        final String local = '${dir.path}/${sanitizeRemoteName(name)}';
        final bool ok = await _ftp!.downloadFile(path, File(local));
        if (!ok || !File(local).existsSync()) {
          throw Exception('다운로드에 실패했습니다');
        }
        return local;
      });

  /// FTP는 `ftpconnect`가 REST를 노출하지 않아, 헤더용 짧은 연결을 직접 만든다.
  @override
  Future<Uint8List?> readRange(String path, int offset, int length) {
    return FtpRangeReader.read(
      host: host,
      user: user,
      pass: pass,
      port: port,
      path: path,
      offset: offset,
      length: length,
    );
  }

  /// FTP에는 서버 썸네일이 없다.
  @override
  Future<Uint8List?> thumbnail(String path, {int size = 400}) async => null;

  @override
  Future<void> dispose() async {
    try {
      await _ftp?.disconnect();
    } catch (_) {}
  }
}

/// SMB2/3 client backed by libsmb2 (via `dart_smb2`).
///
/// Supports custom ports (`host:port`), SMB3 signing and **SMB3 encryption**
/// (`seal`). Paths are relative to the connected share root.
class Smb2RemoteClient implements RemoteClient {
  final String host;
  final int port;
  final String user;
  final String pass;
  final String share;
  final bool seal;
  final int versionIndex;

  Smb2Pool? _pool;

  Smb2RemoteClient({
    required this.host,
    required this.user,
    required this.pass,
    required this.share,
    this.port = 0,
    this.seal = true,
    this.versionIndex = 1,
  });

  @override
  String get rootPath => '';

  @override
  Future<void> connect() async {
    final String server = share.trim();
    if (server.isEmpty || server == '/') {
      throw Exception('SMB는 시작 경로에 공유이름을 입력해야 합니다');
    }
    final String endpoint = (port == 0) ? host : '$host:$port';
    _pool = await Smb2Pool.connect(
      host: endpoint,
      share: server,
      user: user.isEmpty ? null : user,
      password: pass.isEmpty ? null : pass,
      workers: 1,
      seal: seal,
      signing: true,
      version: smb2VersionFromIndex(versionIndex),
    );
  }

  static String _norm(String path) {
    String s = path.replaceAll('\\', '/');
    while (s.startsWith('/')) {
      s = s.substring(1);
    }
    return s;
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final String rel = _norm(path);
    final List<Smb2DirEntry> entries = await _pool!.listDirectory(rel);
    final List<RemoteEntry> out = entries.map((Smb2DirEntry e) {
      final String name = e.name;
      return RemoteEntry(
        name: name,
        path: rel.isEmpty ? name : '$rel/$name',
        isDir: e.isDirectory,
        size: e.size,
      );
    }).toList();
    out.sort((RemoteEntry a, RemoteEntry b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  @override
  Future<List<RemoteEntry>> listShares() async {
    final String endpoint = (port == 0) ? host : '$host:$port';
    final List<Smb2ShareInfo> shares = await Smb2Pool.listSharesOn(
      host: endpoint,
      user: user.isEmpty ? null : user,
      password: pass.isEmpty ? null : pass,
    );
    final List<RemoteEntry> list = shares
        .where((Smb2ShareInfo s) => s.isDisk && !s.isHidden)
        .map((Smb2ShareInfo s) => RemoteEntry(
              name: s.name,
              path: s.name,
              isDir: true,
              size: 0,
            ))
        .toList();
    list.sort((RemoteEntry a, RemoteEntry b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  Future<String> download(String path, String name) async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_remote_');
    final File local = File('${dir.path}/${sanitizeRemoteName(name)}');
    await _pool!.downloadToFile(_norm(path), local);
    if (!local.existsSync()) {
      throw Exception('다운로드에 실패했습니다');
    }
    return local.path;
  }
  @override
  Future<Uint8List?> readRange(String path, int offset, int length) async {
    final Smb2Pool? pool = _pool;
    if (pool == null) return null;
    try {
      return await pool.readFileRange(
        _norm(path),
        offset: offset,
        length: length,
      );
    } catch (_) {
      return null;
    }
  }

  /// SMB에는 서버 썸네일이 없다.
  @override
  Future<Uint8List?> thumbnail(String path, {int size = 400}) async => null;


  @override
  Future<void> dispose() async {
    try {
      await _pool?.disconnect();
    } catch (_) {}
  }
}

/// WebDAV(RFC 4918) 클라이언트. `dart:io`의 [HttpClient]만 쓴다.
///
/// - [baseUrl]은 `http(s)://host[:port]/path` 꼴이고, 그 **경로가 루트**다.
///   즉 [rootPath]는 URL의 경로 부분이고, 목록 id는 루트 기준 상대경로
///   (`''` = 루트)라 SMB와 같은 규칙이다.
/// - 인증은 **Basic만** 지원한다(Digest/NTLM 미지원).
/// - 목록/메타데이터는 `PROPFIND`(Depth 0/1), 본문은 `GET`,
///   헤더용 부분 읽기는 `GET` + `Range`(206 응답일 때만)로 얻는다.
class WebDavRemoteClient implements RemoteClient {
  final Uri base;
  final String user;
  final String pass;

  HttpClient? _http;

  WebDavRemoteClient({
    required String baseUrl,
    required this.user,
    required this.pass,
  }) : base = _normalizeBase(baseUrl);

  static const String _propfindBody = '<?xml version="1.0" encoding="utf-8"?>'
      '<d:propfind xmlns:d="DAV:"><d:prop>'
      '<d:resourcetype/><d:getcontentlength/><d:displayname/>'
      '</d:prop></d:propfind>';

  static Uri _normalizeBase(String raw) {
    String s = raw.trim();
    if (s.isEmpty) {
      throw Exception('WebDAV 주소가 비어 있습니다');
    }
    if (!s.contains('://')) s = 'http://$s';
    final Uri u = Uri.parse(s);
    final String path = u.path.endsWith('/') ? u.path : '${u.path}/';
    return u.replace(path: path, query: null, fragment: null);
  }

  HttpClient get _client {
    HttpClient? c = _http;
    if (c == null) {
      c = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20)
        ..idleTimeout = const Duration(seconds: 15);
      _http = c;
    }
    return c;
  }

  /// `user:pass`를 Basic으로. 둘 다 비면 헤더를 보내지 않는다.
  String? get _authHeader {
    if (user.isEmpty && pass.isEmpty) return null;
    return 'Basic ${base64Encode(utf8.encode('$user:$pass'))}';
  }

  @override
  String get rootPath => base.path;

  @override
  Future<void> connect() async {
    final HttpClientResponse r;
    try {
      r = await _send('PROPFIND', base, depth: 0, body: _propfindBody);
    } catch (e) {
      throw Exception('WebDAV 연결에 실패했습니다: $e');
    }
    await _drain(r);
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw Exception('WebDAV 인증 실패 (사용자/비밀번호를 확인하세요)');
    }
    if (r.statusCode != 207 && r.statusCode != 200) {
      throw Exception('WebDAV 연결에 실패했습니다: HTTP ${r.statusCode}');
    }
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final Uri target = _uriFor(path);
    final HttpClientResponse r =
        await _send('PROPFIND', target, depth: 1, body: _propfindBody);
    if (r.statusCode == 401 || r.statusCode == 403) {
      await _drain(r);
      throw Exception('WebDAV 인증 실패 (사용자/비밀번호를 확인하세요)');
    }
    if (r.statusCode != 207 && r.statusCode != 200) {
      await _drain(r);
      throw Exception('WebDAV 목록 조회 실패: HTTP ${r.statusCode}');
    }
    final String body = await _readBody(r);
    return _parseList(body, target);
  }

  List<RemoteEntry> _parseList(String body, Uri target) {
    if (body.trim().isEmpty) return <RemoteEntry>[];
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(body);
    } catch (e) {
      throw Exception('WebDAV 응답을 해석하지 못했습니다: $e');
    }
    final List<String> targetSegs = _decodeSegments(target.path);
    final List<String> baseSegs = _decodeSegments(base.path);

    final List<RemoteEntry> out = <RemoteEntry>[];
    for (final XmlElement r in doc.descendants.whereType<XmlElement>()) {
      // 접두어(d:/D:/lp1:)에 상관없이 로컬 이름으로 찾는다.
      if (r.name.local != 'response') continue;
      final XmlElement? hrefEl = _firstDesc(r, 'href');
      final String href = hrefEl == null ? '' : hrefEl.innerText.trim();
      if (href.isEmpty) continue;

      final List<String> segs = _decodeSegments(Uri.parse(href).path);
      // 요청한 폴더 자신은 목록에서 뺀다.
      if (_sameSegs(segs, targetSegs)) continue;
      List<String> rel = segs;
      if (segs.length > baseSegs.length &&
          _sameSegs(segs.sublist(0, baseSegs.length), baseSegs)) {
        rel = segs.sublist(baseSegs.length);
      }
      if (rel.isEmpty) continue;

      final _DavProps props = _readProps(r);
      out.add(RemoteEntry(
        name: rel.last,
        path: rel.join('/'),
        isDir: props.isDir,
        size: props.isDir ? 0 : props.size,
      ));
    }
    out.sort((RemoteEntry a, RemoteEntry b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  /// `propstat[status=200]`의 resourcetype/getcontentlength를 읽는다.
  _DavProps _readProps(XmlElement response) {
    final List<XmlElement> propstats = response.childElements
        .where((XmlElement e) => e.name.local == 'propstat')
        .toList();
    final List<XmlElement> ok = propstats
        .where((XmlElement ps) =>
            (_firstChild(ps, 'status')?.innerText ?? '').contains('200'))
        .toList();
    final Iterable<XmlElement> use = ok.isNotEmpty ? ok : propstats;

    bool isDir = false;
    int size = 0;
    for (final XmlElement ps in use) {
      for (final XmlElement p in ps.childElements
          .where((XmlElement e) => e.name.local == 'prop')) {
        final XmlElement? rt = _firstChild(p, 'resourcetype');
        if (rt != null && _firstDesc(rt, 'collection') != null) isDir = true;
        final String len =
            _firstChild(p, 'getcontentlength')?.innerText.trim() ?? '';
        if (len.isNotEmpty) size = int.tryParse(len) ?? size;
      }
    }
    return _DavProps(isDir: isDir, size: size);
  }

  @override
  Future<List<RemoteEntry>> listShares() async => <RemoteEntry>[];

  @override
  Future<String> download(String path, String name) async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_remote_');
    final File local = File('${dir.path}/${sanitizeRemoteName(name)}');
    final HttpClientResponse r;
    try {
      r = await _send('GET', _uriFor(path));
    } catch (e) {
      throw Exception('WebDAV 다운로드에 실패했습니다: $e');
    }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      final int code = r.statusCode;
      await _drain(r);
      throw Exception('WebDAV 다운로드 실패: HTTP $code');
    }
    final IOSink sink = local.openWrite();
    try {
      await sink.addStream(r);
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        local.deleteSync();
      } catch (_) {}
      throw Exception('WebDAV 다운로드에 실패했습니다: $e');
    }
    if (!local.existsSync()) {
      throw Exception('다운로드에 실패했습니다');
    }
    return local.path;
  }

  /// `GET` + `Range`. 206(부분 응답)일 때만 바이트를 주고, 아니면 null이다
  /// (서버가 Range를 지원하지 않으면 앱이 전체 읽기로 넘어간다).
  @override
  Future<Uint8List?> readRange(String path, int offset, int length) async {
    if (offset < 0 || length <= 0) return null;
    try {
      final HttpClientResponse r = await _send(
        'GET',
        _uriFor(path),
        headers: <String, String>{
          'Range': 'bytes=$offset-${offset + length - 1}',
        },
      );
      if (r.statusCode != 206) {
        await _drain(r);
        return null;
      }
      final BytesBuilder b = BytesBuilder(copy: false);
      await for (final List<int> chunk in r) {
        b.add(chunk);
      }
      final Uint8List bytes = b.takeBytes();
      if (bytes.isEmpty) return null;
      return bytes.length > length
          ? Uint8List.sublistView(bytes, 0, length)
          : bytes;
    } catch (_) {
      return null;
    }
  }

  /// WebDAV에는 표준 썸네일 API가 없다.
  @override
  Future<Uint8List?> thumbnail(String path, {int size = 400}) async => null;

  @override
  Future<void> dispose() async {
    try {
      _http?.close(force: true);
    } catch (_) {}
    _http = null;
  }

  /// id/경로를 루트 기준 상대 구간으로 바꾼다(URL에 붙일 조각들).
  List<String> _relSegments(String path) {
    final List<String> all = path
        .replaceAll('\\', '/')
        .split('/')
        .where((String s) => s.isNotEmpty)
        .toList();
    final List<String> b = base.path
        .split('/')
        .where((String s) => s.isNotEmpty)
        .toList();
    // id가 URL 경로 그대로(=`/dav/`)거나 그 하위면 접두어를 떼어 낸다.
    if (all.length >= b.length && _sameSegs(all.sublist(0, b.length), b)) {
      return all.sublist(b.length);
    }
    return all;
  }

  Uri _uriFor(String path) {
    final List<String> segs = _relSegments(path);
    if (segs.isEmpty) return base;
    final String encoded = segs.map(Uri.encodeComponent).join('/');
    return base.replace(path: '${base.path}$encoded');
  }

  Future<HttpClientResponse> _send(
    String method,
    Uri uri, {
    int? depth,
    String? body,
    Map<String, String>? headers,
  }) async {
    final HttpClientRequest req = await _client.openUrl(method, uri);
    final String? auth = _authHeader;
    if (auth != null) req.headers.set(HttpHeaders.authorizationHeader, auth);
    req.headers.set(HttpHeaders.userAgentHeader, 'laf_gallery');
    req.headers.set(HttpHeaders.acceptHeader, '*/*');
    if (depth != null) req.headers.set('Depth', '$depth');
    if (headers != null) {
      for (final MapEntry<String, String> e in headers.entries) {
        req.headers.set(e.key, e.value);
      }
    }
    if (body != null) {
      req.headers.contentType =
          ContentType('application', 'xml', charset: 'utf-8');
      req.write(body);
    }
    return req.close();
  }

  Future<String> _readBody(HttpClientResponse r) async {
    final BytesBuilder b = BytesBuilder(copy: false);
    await for (final List<int> chunk in r) {
      b.add(chunk);
    }
    return utf8.decode(b.takeBytes(), allowMalformed: true);
  }

  Future<void> _drain(HttpClientResponse r) async {
    try {
      await r.drain<void>();
    } catch (_) {}
  }
}

class _DavProps {
  final bool isDir;
  final int size;

  const _DavProps({required this.isDir, required this.size});
}

List<String> _decodeSegments(String path) => path
    .split('/')
    .where((String s) => s.isNotEmpty)
    .map((String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (_) {
    return s;
  }
}).toList();

bool _sameSegs(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].toLowerCase() != b[i].toLowerCase()) return false;
  }
  return true;
}

XmlElement? _firstChild(XmlElement parent, String local) {
  for (final XmlElement c in parent.childElements) {
    if (c.name.local == local) return c;
  }
  return null;
}

XmlElement? _firstDesc(XmlElement parent, String local) {
  for (final XmlElement d in parent.descendants.whereType<XmlElement>()) {
    if (d.name.local == local) return d;
  }
  return null;
}

RemoteClient buildRemoteClient({
  required String protocol,
  required String host,
  required int port,
  required String user,
  required String pass,
  required String root,
  bool seal = true,
  int smbVersion = 1,
  String link = '',
}) {
  if (protocol == 'mega') {
    // host는 'mega' 표식(주소가 아니다). link가 있으면 세션 없이 공개 링크를
    // 열고, 없으면 user(이메일)/pass(비밀번호)로 로그인한다. root는 시작
    // 폴더 핸들(선택)이다.
    return MegaRemoteClient(
      email: user,
      password: pass,
      root: root,
      link: link,
    );
  }
  if (protocol == 'webdav') {
    // host에 `https://server/dav` 꼴 주소가 그대로 들어 있다.
    return WebDavRemoteClient(baseUrl: host, user: user, pass: pass);
  }
  if (protocol == 'gdrive') {
    // host는 'gdrive' 고정 표식(주소가 아니다), root는 루트 폴더 ID다
    // (비면 'root' = 내 드라이브 최상위). 인증 정보는 SettingsStore에서 온다.
    //
    // GDriveAuth.restore()가 네이티브(계정 선택창) 로그인을 먼저 복원하고
    // 실패하면 루프백 OAuth 리프레시 토큰으로 넘어간다 — 둘 다 `AuthClient?`라
    // 여기서는 한 갈래로 부른다.
    return GoogleDriveRemoteClient(
      auth: () => GDriveAuth.restore(),
      rootId: root,
    );
  }
  if (protocol == 'smb') {
    return Smb2RemoteClient(
      host: host,
      port: port,
      user: user,
      pass: pass,
      share: root,
      seal: seal,
      versionIndex: smbVersion,
    );
  }
  return FtpRemoteClient(
    host: host,
    port: port,
    user: user,
    pass: pass,
    root: root,
  );
}
