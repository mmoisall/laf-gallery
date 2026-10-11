import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/net_fs_source.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/remote_client.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 전체 파일 내용(내려받기/부분 읽기 검증용).
const List<int> _bytes = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9];

/// `d:` 접두어를 쓰는 루트 목록. 자기 자신(`/dav/`)도 함께 준다.
const String _docRootD = '<?xml version="1.0" encoding="utf-8"?>'
    '<d:multistatus xmlns:d="DAV:">'
    '<d:response><d:href>/dav/</d:href><d:propstat>'
    '<d:prop><d:resourcetype><d:collection/></d:resourcetype>'
    '<d:getcontentlength>0</d:getcontentlength></d:prop>'
    '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '<d:response><d:href>/dav/sub/</d:href><d:propstat>'
    '<d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>'
    '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '<d:response><d:href>/dav/a.txt</d:href><d:propstat>'
    '<d:prop><d:resourcetype/>'
    '<d:getcontentlength>12</d:getcontentlength></d:prop>'
    '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '<d:response><d:href>/dav/b%20c.jpg</d:href><d:propstat>'
    '<d:prop><d:resourcetype/>'
    '<d:getcontentlength>1234</d:getcontentlength></d:prop>'
    '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '</d:multistatus>';

/// 접두어가 다른(`lp1:`) 하위 폴더 목록.
const String _docSubLp1 = '<?xml version="1.0" encoding="utf-8"?>'
    '<lp1:multistatus xmlns:lp1="DAV:">'
    '<lp1:response><lp1:href>/dav/sub/</lp1:href><lp1:propstat>'
    '<lp1:prop><lp1:resourcetype><lp1:collection/></lp1:resourcetype>'
    '</lp1:prop><lp1:status>HTTP/1.1 200 OK</lp1:status></lp1:propstat>'
    '</lp1:response>'
    '<lp1:response><lp1:href>/dav/sub/deep/x.png</lp1:href><lp1:propstat>'
    '<lp1:prop><lp1:resourcetype/>'
    '<lp1:getcontentlength>77</lp1:getcontentlength></lp1:prop>'
    '<lp1:status>HTTP/1.1 200 OK</lp1:status></lp1:propstat></lp1:response>'
    '</lp1:multistatus>';

/// 네임스페이스를 아예 쓰지 않는 서버.
const String _docPlain = '<?xml version="1.0" encoding="utf-8"?>'
    '<multistatus>'
    '<response><href>/dav/plain/</href><propstat>'
    '<prop><resourcetype><collection/></resourcetype></prop>'
    '<status>HTTP/1.1 200 OK</status></propstat></response>'
    '<response><href>/dav/plain/f.txt</href><propstat>'
    '<prop><resourcetype/><getcontentlength>5</getcontentlength></prop>'
    '<status>HTTP/1.1 200 OK</status></propstat></response>'
    '</multistatus>';

/// 가짜 WebDAV 서버. 요청을 기록해 검증에 쓴다.
class _FakeDav {
  _FakeDav._(this.port);

  final int port;
  late final HttpServer _srv;

  /// 401을 주는 모드(인증 실패 검증).
  bool failAuth = false;

  /// `connect()`가 받는 PROPFIND 응답 코드(기본 207).
  int propfindStatus = 207;

  final List<String?> propfindAuth = <String?>[];
  final List<String?> getAuth = <String?>[];
  final List<String?> depths = <String?>[];
  final List<String?> ranges = <String?>[];
  final List<String> targets = <String>[];
  final List<String> bodies = <String>[];

  String baseUrl({String path = '/dav'}) => 'http://127.0.0.1:$port$path';

  static Future<_FakeDav> start() async {
    final HttpServer srv =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final _FakeDav f = _FakeDav._(srv.port);
    f._srv = srv;
    srv.listen(f._handle);
    return f;
  }

  Future<void> stop() => _srv.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    final String path = req.uri.path;
    final String? auth = req.headers.value(HttpHeaders.authorizationHeader);
    try {
      if (req.method == 'PROPFIND') {
        propfindAuth.add(auth);
        depths.add(req.headers.value('Depth'));
        targets.add(path);
        bodies.add(await utf8.decoder.bind(req).join());
        if (failAuth) {
          await _xml(req, 401, '<d:error xmlns:d="DAV:"/>');
        } else if (path == '/dav' || path == '/dav/') {
          await _xml(req, propfindStatus, _docRootD);
        } else if (path == '/dav/sub' || path == '/dav/sub/') {
          await _xml(req, 207, _docSubLp1);
        } else if (path == '/dav/plain' || path == '/dav/plain/') {
          await _xml(req, 207, _docPlain);
        } else {
          await _xml(req, 404, '<d:error xmlns:d="DAV:"/>');
        }
        return;
      }
      if (req.method == 'GET') {
        getAuth.add(auth);
        final String? range = req.headers.value('Range');
        ranges.add(range);
        if (path == '/dav/file.bin') {
          if (range == 'bytes=2-4') {
            req.response.statusCode = 206;
            req.response.add(<int>[2, 3, 4]);
          } else {
            req.response.statusCode = 200;
            req.response.add(_bytes);
          }
        } else if (path == '/dav/norange.bin') {
          // Range를 지원하지 않는 서버: 200 + 전체 본문.
          req.response.statusCode = 200;
          req.response.add(_bytes);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
        return;
      }
      req.response.statusCode = 405;
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _xml(HttpRequest req, int status, String body) async {
    req.response.statusCode = status;
    req.response.headers.contentType =
        ContentType('application', 'xml', charset: 'utf-8');
    req.response.add(utf8.encode(body));
    await req.response.close();
  }
}

void main() {
  late _FakeDav dav;

  setUp(() async {
    dav = await _FakeDav.start();
  });

  tearDown(() async {
    await dav.stop();
  });

  test('주소를 정리하고, PROPFIND 목록을 폴더 우선/이름순으로 파싱한다', () async {
    final WebDavRemoteClient c = WebDavRemoteClient(
      // 스킴 없이 줘도 http://가 붙고, 끝 슬래시가 정리된다.
      baseUrl: '127.0.0.1:${dav.port}/dav',
      user: 'u',
      pass: 'p',
    );
    expect(c.rootPath, '/dav/');

    await c.connect();
    final List<RemoteEntry> list = await c.list(c.rootPath);

    expect(dav.depths, <String?>['0', '1'], reason: 'connect은 Depth 0, list는 1');
    expect(dav.targets, <String>['/dav/', '/dav/']);
    expect(list.map((RemoteEntry e) => e.name).toList(),
        <String>['sub', 'a.txt', 'b c.jpg'], reason: '자기 자신은 빼고 폴더 먼저');
    expect(list[0].isDir, isTrue);
    expect(list[0].path, 'sub');
    expect(list[0].size, 0);
    expect(list[1].isDir, isFalse);
    expect(list[1].size, 12);
    // href의 %20은 디코드해 저장한다.
    expect(list[2].name, 'b c.jpg');
    expect(list[2].path, 'b c.jpg');
    expect(list[2].size, 1234);

    await c.dispose();
  });

  test('접두어가 다른 응답도 로컬 이름으로 파싱하고 상대 경로를 만든다', () async {
    final WebDavRemoteClient c = WebDavRemoteClient(
      baseUrl: dav.baseUrl(),
      user: '',
      pass: '',
    );
    await c.connect();

    final List<RemoteEntry> sub = await c.list('sub');
    expect(dav.targets.last, '/dav/sub');
    expect(sub.length, 1);
    expect(sub.first.name, 'x.png');
    expect(sub.first.path, 'sub/deep/x.png');
    expect(sub.first.isDir, isFalse);
    expect(sub.first.size, 77);

    final List<RemoteEntry> plain = await c.list('plain');
    expect(plain.map((RemoteEntry e) => e.name).toList(), <String>['f.txt']);
    expect(plain.first.path, 'plain/f.txt');
    expect(plain.first.size, 5);

    // URL 경로 그대로(절대형) 줘도 루트 기준으로 해석한다.
    final List<RemoteEntry> abs = await c.list('/dav/sub');
    expect(dav.targets.last, '/dav/sub');
    expect(abs.map((RemoteEntry e) => e.name).toList(), <String>['x.png']);

    await c.dispose();
  });

  test('download는 바이트를 그대로 저장한다(이름은 정리)', () async {
    final WebDavRemoteClient c = WebDavRemoteClient(
      baseUrl: dav.baseUrl(),
      user: 'u',
      pass: 'p',
    );
    final String local = await c.download('file.bin', 'sub/a.bin');

    expect(File(local).readAsBytesSync(), _bytes);
    expect(local.endsWith('sub_a.bin'), isTrue, reason: '경로 문자는 _로 바꾼다');
    expect(File(local).parent.path.contains('laf_remote_'), isTrue);

    // 없는 파일은 예외.
    await expectLater(c.download('missing.bin', 'm.bin'), throwsException);
    await c.dispose();
  });

  test('readRange는 206일 때 요청 구간만 주고, 200(미지원)이면 null', () async {
    final WebDavRemoteClient c = WebDavRemoteClient(
      baseUrl: dav.baseUrl(),
      user: '',
      pass: '',
    );

    final Uint8List? part = await c.readRange('file.bin', 2, 3);
    expect(part, isNotNull);
    expect(part, <int>[2, 3, 4]);
    expect(dav.ranges.last, 'bytes=2-4');

    // 서버가 Range를 무시하면 전체를 주더라도 null로 알린다(폴백).
    expect(await c.readRange('norange.bin', 2, 3), isNull);
    // 없는 파일도 null(예외를 흘리지 않는다).
    expect(await c.readRange('missing.bin', 0, 4), isNull);
    expect(await c.readRange('file.bin', 0, 0), isNull);

    await c.dispose();
  });

  test('Basic 인증 헤더를 보내고, 사용자/비밀번호가 비면 보내지 않는다', () async {
    final WebDavRemoteClient withAuth = WebDavRemoteClient(
      baseUrl: dav.baseUrl(),
      user: 'u',
      pass: 'p',
    );
    await withAuth.connect();
    expect(dav.propfindAuth.first,
        'Basic ${base64Encode(utf8.encode('u:p'))}');
    await withAuth.dispose();

    final WebDavRemoteClient anonymous = WebDavRemoteClient(
      baseUrl: dav.baseUrl(),
      user: '',
      pass: '',
    );
    await anonymous.connect();
    expect(dav.propfindAuth.last, isNull);
    await anonymous.dispose();
  });

  test('401이면 connect/list가 인증 실패로 예외를 낸다', () async {
    dav.failAuth = true;
    final WebDavRemoteClient c = WebDavRemoteClient(
      baseUrl: dav.baseUrl(),
      user: 'u',
      pass: 'wrong',
    );

    await expectLater(
      c.connect(),
      throwsA(predicate((Object e) => '$e'.contains('인증'))),
    );
    await expectLater(c.list(''), throwsA(isA<Exception>()));
    await c.dispose();
  });

  test('PROPFIND가 200을 주는 서버도 연결로 인정한다', () async {
    dav.propfindStatus = 200;
    final WebDavRemoteClient c = WebDavRemoteClient(
      baseUrl: dav.baseUrl(),
      user: 'u',
      pass: 'p',
    );
    await c.connect();
    await c.dispose();
  });

  test('연결이 안 되는 주소는 예외로 알린다', () async {
    // 닫아 둔 포트로 보낸다.
    final int deadPort = dav.port;
    await dav.stop();
    final WebDavRemoteClient c = WebDavRemoteClient(
      baseUrl: 'http://127.0.0.1:$deadPort/dav',
      user: 'u',
      pass: 'p',
    );
    await expectLater(c.connect(), throwsException);
    await c.dispose();
  });

  test('NetFsSource: WebDAV는 설정된 동시성까지 허용한다(HTTP라 병렬 가능)', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    SettingsStore.instance.setNetworkConcurrency(6);

    final NetFsSource webdav = NetFsSource(SavedServer(
      id: '1',
      name: 'DAV',
      protocol: 'webdav',
      host: 'http://127.0.0.1:8080/dav',
      user: 'u',
      pass: 'p',
    ));
    expect(webdav.downloadConcurrency, 6);
    expect(webdav.headerConcurrency, 4);

    final NetFsSource ftp = NetFsSource(SavedServer(
      id: '2',
      name: 'FTP',
      protocol: 'ftp',
      host: 'h',
      port: 21,
      user: 'u',
      pass: 'p',
    ));
    expect(ftp.downloadConcurrency, 1, reason: 'FTP는 연결 하나를 공유한다');
    webdav.dispose();
    ftp.dispose();
  });
}
