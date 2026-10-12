import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:laf_gallery/data/gdrive_auth.dart';
import 'package:laf_gallery/data/gdrive_client.dart';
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
      if (url.queryParameters['alt'] != 'media') {
        return _json(<String, dynamic>{});
      }
      final String id = url.pathSegments.last;
      if (id == 'gone') {
        return _error(404, 'File not found: gone.');
      }
      if (id == 'doc1') {
        return _error(403, 'This file cannot be downloaded (fileNotDownloadable).');
      }
      final List<int> body = id == 'f2' ? _bytes : <int>[];
      return http.StreamedResponse(
        Stream<List<int>>.value(body),
        200,
        contentLength: body.length,
        headers: <String, String>{'content-type': 'image/png'},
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

  test('readRange는 항상 null(Drive는 Range를 받지 않는다)', () async {
    final GoogleDriveRemoteClient c = _client(drive);
    expect(await c.readRange('f2', 0, 4), isNull);
    expect(await c.readRange('f2', 10, 20), isNull);
    expect(drive.requests, isEmpty, reason: '부분 읽기는 요청조차 보내지 않는다');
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
