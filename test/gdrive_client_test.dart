import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:laf_gallery/data/gdrive_auth.dart';
import 'package:laf_gallery/data/gdrive_client.dart';
import 'package:laf_gallery/data/gdrive_signin.dart';
import 'package:laf_gallery/data/local_fs.dart';
import 'package:laf_gallery/data/net_fs_source.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/remote_client.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 전체 파일 내용(내려받기 검증용).
const List<int> _bytes = <int>[10, 11, 12, 13, 14];

/// Drive v3 응답을 흉내 내는 가짜 API.
///
/// 소켓을 열지 않고 [http.Client]만 흉내 낸다 — 요청 URL을 그대로 기록해
/// `q`/`fields`/`pageToken` 같은 실제 요청을 검증한다.
class _FakeDrive {
  /// 들어온 요청 URL(순서대로).
  final List<Uri> requests = <Uri>[];

  /// 들어온 요청 원본(헤더 확인용).
  final List<http.BaseRequest> sent = <http.BaseRequest>[];

  /// `about.get` 응답 코드(403이면 "Drive API 꺼짐" 검증).
  int aboutStatus = 200;

  /// `list`가 페이지를 나눠 주는가.
  bool paginate = false;

  /// `list`가 돌려주는 총 요청 수(페이지 토큰 루프 검증용).
  int get listCalls =>
      requests.where((Uri u) => u.path == '/drive/v3/files').length;

  Future<http.StreamedResponse> handle(http.BaseRequest request) async {
    requests.add(request.url);
    sent.add(request);
    final Uri url = request.url;
    if (url.path == '/drive/v3/about') {
      if (aboutStatus != 200) {
        return _error(aboutStatus, 'The request is missing a valid API key.');
      }
      return _json(<String, dynamic>{
        'user': <String, dynamic>{
          'emailAddress': 'me@example.com',
          'displayName': 'Me',
        },
      });
    }
    if (url.path == '/drive/v3/files') {
      if (!paginate) {
        return _json(<String, dynamic>{
          'files': <Map<String, dynamic>>[
            _folder('fold1', 'Photos'),
            _file('f2', 'b.png', size: '12'),
            // 구글 문서는 원본이 없어 목록에서 빠져야 한다.
            <String, dynamic>{
              'id': 'doc1',
              'name': 'Notes',
              'mimeType': 'application/vnd.google-apps.document',
            },
          ],
        });
      }
      if (url.queryParameters['pageToken'] == null) {
        return _json(<String, dynamic>{
          'files': <Map<String, dynamic>>[
            _folder('fold1', 'Photos'),
            _file('f2', 'b.png', size: '12'),
          ],
          'nextPageToken': 'tok2',
        });
      }
      return _json(<String, dynamic>{
        'files': <Map<String, dynamic>>[
          _file('f3', 'a.PNG', size: '34'),
          // size가 없으면 0으로 본다.
          _file('f4', 'c.bin'),
        ],
      });
    }
    if (url.path.startsWith('/drive/v3/files/')) {
      final String id = url.pathSegments.last;
      if (url.queryParameters['alt'] != 'media') {
        // 썸네일 링크 조회(fields=thumbnailLink).
        if ((url.queryParameters['fields'] ?? '').contains('thumbnailLink')) {
          if (id == 'f2') {
            return _json(<String, dynamic>{
              'thumbnailLink':
                  'https://lh3.googleusercontent.com/thumb-f2=s220',
            });
          }
          if (id == 'failthumb') {
            return _json(<String, dynamic>{
              'thumbnailLink':
                  'https://lh3.googleusercontent.com/thumb-bad=s220',
            });
          }
        }
        return _json(<String, dynamic>{});
      }
      if (id == 'gone') {
        return _error(404, 'File not found: gone.');
      }
      if (id == 'doc1') {
        return _error(403, 'This file cannot be downloaded (fileNotDownloadable).');
      }
      // 미디어 부분 읽기(Range).
      final String? range = request.headers['range'];
      if (range != null) {
        if (id == 'boom') {
          throw http.ClientException('socket down');
        }
        if (id == 'norange') {
          // 서버가 Range를 무시하고 200으로 전체를 준다.
          return http.StreamedResponse(
            Stream<List<int>>.value(_bytes),
            200,
            contentLength: _bytes.length,
          );
        }
        final RegExpMatch? m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
        if (m == null) return _error(416, 'Bad range');
        final int start = int.parse(m.group(1)!);
        final int end = int.parse(m.group(2)!);
        final List<int> slice = _bytes.sublist(
          start.clamp(0, _bytes.length),
          (end + 1).clamp(0, _bytes.length),
        );
        return http.StreamedResponse(
          Stream<List<int>>.value(slice),
          206,
          contentLength: slice.length,
          headers: <String, String>{
            'content-range':
                'bytes $start-${start + slice.length - 1}/${_bytes.length}',
          },
        );
      }
      final List<int> body = id == 'f2' ? _bytes : <int>[];
      return http.StreamedResponse(
        Stream<List<int>>.value(body),
        200,
        contentLength: body.length,
        headers: <String, String>{'content-type': 'image/png'},
      );
    }
    if (url.host == 'lh3.googleusercontent.com') {
      if (url.path.contains('thumb-bad')) {
        return _error(500, 'thumbnail failed');
      }
      return http.StreamedResponse(
        Stream<List<int>>.value(<int>[7, 8, 9]),
        200,
        contentLength: 3,
        headers: <String, String>{'content-type': 'image/jpeg'},
      );
    }
    return _error(404, 'Not found: ${url.path}');
  }

  Map<String, dynamic> _folder(String id, String name) => <String, dynamic>{
        'id': id,
        'name': name,
        'mimeType': GoogleDriveRemoteClient.folderMime,
      };

  Map<String, dynamic> _file(String id, String name, {String? size}) =>
      <String, dynamic>{
        'id': id,
        'name': name,
        'mimeType': 'image/png',
        'size': ?size,
      };

  http.StreamedResponse _json(Map<String, dynamic> body) {
    final List<int> bytes = utf8.encode(jsonEncode(body));
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      200,
      contentLength: bytes.length,
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );
  }

  http.StreamedResponse _error(int status, String message) {
    final List<int> bytes = utf8.encode(jsonEncode(<String, dynamic>{
      'error': <String, dynamic>{'code': status, 'message': message},
    }));
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      status,
      contentLength: bytes.length,
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );
  }
}

/// 가짜 Drive로 보내는 인증 클라이언트(DriveApi가 쓰는 `http.Client`).
class _FakeAuthClient extends http.BaseClient implements AuthClient {
  _FakeAuthClient(this.drive);

  final _FakeDrive drive;

  /// close()가 불렸는가(dispose가 인증 클라이언트를 닫지 않는지 확인용).
  bool closed = false;

  @override
  AccessCredentials get credentials => AccessCredentials(
        AccessToken(
          'Bearer',
          'fake-access-token',
          DateTime.now().toUtc().add(const Duration(hours: 1)),
        ),
        'fake-refresh-token',
        GDriveAuth.scopes,
      );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      drive.handle(request);

  @override
  void close() => closed = true;
}

/// `google_sign_in`을 타지 않는 토큰 소스(복원 캐시 검증용).
class _StubTokenSource implements GDriveTokenSource {
  int refreshCalls = 0;

  @override
  String? get accountLabel => 'me@example.com';

  @override
  Future<GDriveToken> authorize(List<String> scopes) async =>
      GDriveToken('auth', DateTime.now().toUtc().add(const Duration(hours: 1)));

  @override
  Future<GDriveToken?> refresh(List<String> scopes) async {
    refreshCalls++;
    return GDriveToken(
      'refreshed-$refreshCalls',
      DateTime.now().toUtc().add(const Duration(hours: 1)),
    );
  }

  @override
  Future<void> signOut() async {}
}

GoogleDriveRemoteClient _client(_FakeDrive drive, {String? rootId}) =>
    GoogleDriveRemoteClient(
      auth: () async => null, // 주입 클라이언트를 쓰므로 불리지 않는다.
      rootId: rootId,
      client: _FakeAuthClient(drive),
    );

void main() {
  late _FakeDrive drive;

  setUp(() {
    drive = _FakeDrive();
    GDriveAuth.dispose();
  });

  test('루트는 "root", 설정한 폴더 ID를 주면 그 ID를 쓴다', () {
    expect(_client(drive).rootPath, 'root');
    expect(_client(drive, rootId: '  ').rootPath, 'root');
    expect(_client(drive, rootId: 'fold9').rootPath, 'fold9');
  });

  test('list: 폴더 먼저/이름순 정렬, isDir·크기, 구글 문서 제외, 페이지 루프', () async {
    drive.paginate = true;
    final GoogleDriveRemoteClient c = _client(drive);

    final List<RemoteEntry> list = await c.list('');

    expect(drive.listCalls, 2, reason: 'nextPageToken이 있으면 계속 받는다');
    final Uri first = drive.requests[0];
    expect(first.path, '/drive/v3/files');
    expect(first.queryParameters['q'], "'root' in parents and trashed = false");
    expect(first.queryParameters['fields'],
        'files(id,name,mimeType,size),nextPageToken');
    expect(first.queryParameters['pageSize'], '1000');
    expect(first.queryParameters['pageToken'], isNull);
    expect(drive.requests[1].queryParameters['pageToken'], 'tok2',
        reason: '두 번째 요청은 페이지 토큰을 달고 간다');

    expect(list.map((RemoteEntry e) => e.name).toList(),
        <String>['Photos', 'a.PNG', 'b.png', 'c.bin'],
        reason: '폴더 먼저, 그 다음 대소문자 무시 이름순');
    expect(list[0].isDir, isTrue);
    expect(list[0].path, 'fold1');
    expect(list[0].size, 0);
    expect(list[1].isDir, isFalse);
    expect(list[1].path, 'f3');
    expect(list[1].size, 34);
    expect(list[2].size, 12);
    expect(list[3].size, 0, reason: 'size가 없으면 0');
  });

  test('list: 구글 문서는 빼고, 하위 폴더 ID로 물어본다', () async {
    final GoogleDriveRemoteClient c = _client(drive);

    final List<RemoteEntry> root = await c.list('');
    expect(root.map((RemoteEntry e) => e.name).toList(),
        <String>['Photos', 'b.png'], reason: '"Notes"(구글 문서)는 뺀다');

    final List<RemoteEntry> sub = await c.list('fold1');
    expect(drive.requests.last.queryParameters['q'],
        "'fold1' in parents and trashed = false");
    expect(sub, isNotEmpty);
  });

  test('listShares는 빈 목록(Drive에는 공유 목록이 없다)', () async {
    expect(await _client(drive).listShares(), isEmpty);
  });

  test('connect는 about.get으로 검증한다', () async {
    final GoogleDriveRemoteClient c = _client(drive);
    await c.connect();
    expect(drive.requests.single.path, '/drive/v3/about');
    expect(drive.requests.single.queryParameters['fields'], 'user');
  });

  test('connect: Drive API가 꺼져 있으면(403) 안내 문장으로 알린다', () async {
    drive.aboutStatus = 403;
    final GoogleDriveRemoteClient c = _client(drive);
    await expectLater(
      c.connect(),
      throwsA(predicate((Object e) => '$e'.contains('Google Drive API'))),
    );
  });

  test('download는 파일 본문을 임시 폴더에 저장한다(이름은 정리)', () async {
    final GoogleDriveRemoteClient c = _client(drive);

    final String local = await c.download('f2', 'sub/a.png');

    expect(File(local).readAsBytesSync(), _bytes);
    expect(local.endsWith('sub_a.png'), isTrue, reason: '경로 문자는 _로 바꾼다');
    expect(File(local).parent.path.contains('laf_remote_'), isTrue);

    final Uri url = drive.requests.last;
    expect(url.path, '/drive/v3/files/f2');
    expect(url.queryParameters['alt'], 'media');
    expect(drive.sent.last.headers['range'], isNull,
        reason: 'Drive는 전체 다운로드로 받는다');
  });

  test('download: 못 받는 파일/없는 파일은 원인을 알려 준다', () async {
    final GoogleDriveRemoteClient c = _client(drive);

    await expectLater(
      c.download('doc1', 'Notes'),
      throwsA(
        predicate((Object e) => '$e'.contains('원본을 내려받을 수 없습니다')),
      ),
    );
    await expectLater(
      c.download('gone', 'x.png'),
      throwsA(predicate((Object e) => '$e'.contains('찾지 못했습니다'))),
    );
  });

  test('readRange: 206이면 조각을, 200(서버가 무시)이면 null', () async {
    final GoogleDriveRemoteClient c = _client(drive);

    final Uint8List? part = await c.readRange('f2', 1, 3);
    expect(part, <int>[11, 12, 13]);
    final Uri url = drive.requests.last;
    expect(url.path, '/drive/v3/files/f2');
    expect(url.queryParameters['alt'], 'media');
    expect(drive.sent.last.headers['range'], 'bytes=1-3');

    // 서버가 Range를 무시하고 200으로 전체를 주면 null(호출측이 전체 다운로드).
    expect(await c.readRange('norange', 0, 2), isNull);
  });

  test('readRange: 없음/권한없음/전송 예외는 null', () async {
    final GoogleDriveRemoteClient c = _client(drive);
    expect(await c.readRange('gone', 0, 2), isNull);
    expect(await c.readRange('doc1', 0, 2), isNull);
    expect(await c.readRange('boom', 0, 2), isNull, reason: '전송 예외를 삼킨다');
  });

  test('thumbnail: thumbnailLink를 목표 크기로 받아 온다', () async {
    final GoogleDriveRemoteClient c = _client(drive);

    final Uint8List? bytes = await c.thumbnail('f2', size: 256);

    expect(bytes, <int>[7, 8, 9]);
    final Uri meta = drive.requests.firstWhere(
      (Uri u) =>
          u.path == '/drive/v3/files/f2' && u.queryParameters['alt'] != 'media',
    );
    expect(meta.queryParameters['fields'], 'thumbnailLink');
    final Uri img = drive.requests.last;
    expect(img.host, 'lh3.googleusercontent.com');
    expect(img.path, contains('=s256'));
  });

  test('thumbnail: 링크가 없거나 실패하면 null', () async {
    final GoogleDriveRemoteClient c = _client(drive);
    expect(await c.thumbnail('nolink'), isNull, reason: '링크 없음');
    expect(await c.thumbnail('failthumb'), isNull, reason: '이미지 요청 실패');
    expect(await c.thumbnail('boom'), isNull, reason: '메타데이터 요청 실패');
  });

  test('_ensureApi: 동시 호출이 restore를 한 번만 부른다', () async {
    int authCalls = 0;
    final GoogleDriveRemoteClient c = GoogleDriveRemoteClient(
      auth: () async {
        authCalls++;
        return _FakeAuthClient(drive);
      },
    );

    final List<List<RemoteEntry>> results =
        await Future.wait(<Future<List<RemoteEntry>>>[
      c.list(''),
      c.list(''),
    ]);

    expect(authCalls, 1, reason: '최초 생성 Future를 공유한다');
    expect(results[0], isNotEmpty);
    expect(results[1], isNotEmpty);
  });

  test('원격 dispose는 GDriveAuth 공유 캐시 클라이언트를 닫지 않는다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'gdriveServerClientId': 'web.apps.googleusercontent.com',
      'gdriveNative': true,
      'gdriveAccount': 'me@example.com',
    });
    await SettingsStore.init();
    GDriveAuth.dispose();

    final _StubTokenSource source = _StubTokenSource();
    final _FakeAuthClient transport = _FakeAuthClient(drive);
    final GoogleDriveRemoteClient remote = GoogleDriveRemoteClient(
      auth: () => GDriveAuth.restore(source: source, transport: transport),
    );
    final NetFsSource fs = NetFsSource(
      SavedServer(
        id: '1',
        name: 'Drive',
        protocol: 'gdrive',
        host: 'gdrive',
        root: 'root',
      ),
      client: remote,
    );

    final List<LocalEntry> listed = await fs.list('');
    expect(listed, isNotEmpty);
    expect(source.refreshCalls, 1);

    // NetFsSource가 원격을 dispose해도 공유 캐시 클라이언트는 살아 있어야 한다.
    fs.dispose();
    expect(transport.closed, isFalse);

    final AuthClient? again =
        await GDriveAuth.restore(source: source, transport: transport);
    expect(again, isNotNull);
    expect(source.refreshCalls, 1, reason: '캐시를 재사용한다');
  });

  test('dispose는 아무것도 하지 않는다(인증 클라이언트는 GDriveAuth 소유)', () async {
    final _FakeAuthClient auth = _FakeAuthClient(drive);
    final GoogleDriveRemoteClient c = GoogleDriveRemoteClient(
      auth: () async => null,
      client: auth,
    );
    await c.dispose();
    await c.dispose();
    expect(auth.closed, isFalse);
  });

  test('토큰이 없으면 명확한 예외로 알린다(목록/연결 모두)', () async {
    final GoogleDriveRemoteClient c =
        GoogleDriveRemoteClient(auth: () async => null);

    await expectLater(
      c.list('root'),
      throwsA(predicate((Object e) => '$e'.contains('연결되어 있지 않습니다'))),
    );
    await expectLater(
      c.connect(),
      throwsA(predicate((Object e) => '$e'.contains('연결되어 있지 않습니다'))),
    );
  });

  test('저장된 토큰이 없으면 GDriveAuth.restore는 null을 준다(네트워크 없이)', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    expect(SettingsStore.instance.gdriveConnected, isFalse);
    expect(await GDriveAuth.restore(), isNull);
  });

  test('SettingsStore는 클라이언트 ID/시크릿/토큰/계정을 보존한다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    final SettingsStore s = SettingsStore.instance;
    s.setGdriveClientId('id.apps.googleusercontent.com');
    s.setGdriveClientSecret('secret');
    s.setGdriveRefreshToken('refresh');
    s.setGdriveAccount('me@example.com');
    expect(s.gdriveConnected, isTrue);

    await SettingsStore.init();
    final SettingsStore re = SettingsStore.instance;
    expect(re.gdriveClientId, 'id.apps.googleusercontent.com');
    expect(re.gdriveClientSecret, 'secret');
    expect(re.gdriveRefreshToken, 'refresh');
    expect(re.gdriveAccount, 'me@example.com');

    await GDriveAuth.disconnect();
    expect(re.gdriveConnected, isFalse, reason: '연결 해제는 로컬 토큰만 지운다');
    expect(re.gdriveAccount, '');
    expect(re.gdriveClientId, 'id.apps.googleusercontent.com',
        reason: '클라이언트 ID/시크릿은 남긴다');
  });
}
