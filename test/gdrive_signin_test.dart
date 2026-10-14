import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:laf_gallery/data/app_text.dart';
import 'package:laf_gallery/data/gdrive_signin.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 테스트 기준 시각(가짜 시계의 시작점, UTC).
final DateTime _base = DateTime.utc(2026, 1, 1, 12);

/// 실제 소켓을 열지 않는 전송 계층(헤더 검증용).
class _FakeTransport extends http.BaseClient {
  /// 어댑터가 실제로 내보낸 요청(순서대로).
  final List<http.BaseRequest> requests = <http.BaseRequest>[];

  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode('{}')),
      200,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }

  @override
  void close() => closed = true;
}

/// 상태 코드를 순서대로 돌려주는 전송 계층(재시도 검증용).
class _ScriptedTransport extends http.BaseClient {
  _ScriptedTransport(this.statuses);

  final List<int> statuses;

  /// 모든 응답에 붙일 헤더(Retry-After 등).
  Map<String, String> headers = <String, String>{};

  final List<http.BaseRequest> requests = <http.BaseRequest>[];
  int _i = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final int status =
        statuses[_i < statuses.length ? _i : statuses.length - 1];
    _i++;
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode('{}')),
      status,
      headers: <String, String>{
        'content-type': 'application/json',
        ...headers,
      },
    );
  }

  @override
  void close() {}
}

/// `google_sign_in` 플러그인을 타지 않는 가짜 토큰 소스.
class _FakeSource implements GDriveTokenSource {
  @override
  String? accountLabel = 'me@example.com';

  /// authorize가 요청한 스코프(권한 검증).
  final List<List<String>> authorizeScopes = <List<String>>[];

  /// refresh가 불린 횟수.
  int refreshCalls = 0;

  /// signOut이 불린 횟수.
  int signOutCalls = 0;

  /// refresh가 토큰을 주는가(끄면 "조용한 갱신 실패" 검증).
  bool refreshWorks = true;

  /// authorize가 주는 토큰.
  String authorizeToken = 'fresh-token';

  DateTime get _expiry =>
      DateTime.now().toUtc().add(GDriveSignIn.tokenLifetime);

  @override
  Future<GDriveToken> authorize(List<String> scopes) async {
    authorizeScopes.add(scopes);
    return GDriveToken(authorizeToken, _expiry);
  }

  @override
  Future<GDriveToken?> refresh(List<String> scopes) async {
    refreshCalls++;
    if (!refreshWorks) return null;
    return GDriveToken('refreshed-$refreshCalls', _expiry);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

final Uri _driveUrl = Uri.parse('https://www.googleapis.com/drive/v3/files');

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
  });

  test('어댑터는 accessToken을 Bearer 헤더로 내보낸다(credentials·send)', () async {
    final _FakeSource source = _FakeSource();
    final _FakeTransport transport = _FakeTransport();
    DateTime now = _base;
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('tok-1', _base.add(const Duration(hours: 1))),
      transport: transport,
      clock: () => now,
    );

    final AccessCredentials creds = client.credentials;
    expect(creds.accessToken.type, 'Bearer');
    expect(creds.accessToken.data, 'tok-1');
    expect(creds.accessToken.expiry, _base.add(const Duration(hours: 1)));
    expect(creds.accessToken.expiry.isUtc, isTrue);
    expect(creds.scopes, GDriveSignIn.scopes);

    final http.Response res = await client.get(_driveUrl);
    expect(res.statusCode, 200);
    expect(transport.requests.single.headers['Authorization'], 'Bearer tok-1');
    expect(source.refreshCalls, 0, reason: '만료 전에는 갱신하지 않는다');

    client.close();
    expect(transport.closed, isTrue);
  });

  test('토큰이 만료되면 조용히 갱신해 그 토큰으로 보낸다', () async {
    final _FakeSource source = _FakeSource();
    final _FakeTransport transport = _FakeTransport();
    DateTime now = _base;
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('old', _base.add(const Duration(minutes: 30))),
      transport: transport,
      clock: () => now,
    );

    await client.get(_driveUrl);
    expect(transport.requests.last.headers['Authorization'], 'Bearer old');
    expect(source.refreshCalls, 0);

    // 만료 시각을 지나면 조용히(사용자 개입 없이) 새 토큰을 받는다.
    now = _base.add(const Duration(hours: 2));
    await client.get(_driveUrl);
    expect(source.refreshCalls, 1);
    expect(transport.requests.last.headers['Authorization'], 'Bearer refreshed-1');
    expect(client.credentials.accessToken.data, 'refreshed-1');

    // 갱신된 토큰이 아직 유효하면 다시 갱신하지 않는다.
    await client.get(_driveUrl);
    expect(source.refreshCalls, 1);
    expect(transport.requests.last.headers['Authorization'], 'Bearer refreshed-1');
  });

  test('갱신에 실패하면 401 성격의 예외를 던지고 요청은 보내지 않는다', () async {
    final _FakeSource source = _FakeSource()..refreshWorks = false;
    final _FakeTransport transport = _FakeTransport();
    DateTime now = _base;
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('old', _base.subtract(const Duration(minutes: 1))),
      transport: transport,
      clock: () => now,
    );

    await expectLater(
      client.get(_driveUrl),
      throwsA(isA<GDriveTokenExpiredException>()),
    );
    expect(GDriveTokenExpiredException.statusCode, 401);
    expect(source.refreshCalls, 1);
    expect(transport.requests, isEmpty, reason: '토큰 없이 요청을 흘리지 않는다');
  });

  test('웹 클라이언트 ID가 없거나 초기화 전이면 명확한 예외로 알린다', () async {
    expect(GDriveSignIn.initialized, isFalse, reason: '테스트는 플러그인을 초기화하지 않는다');

    // ① 설정에도 없고 인자로도 안 줬다.
    await expectLater(
      GDriveSignIn.connect(),
      throwsA(predicate(
        (Object e) => '$e'.contains('웹 애플리케이션 OAuth 클라이언트 ID'),
      )),
    );
    // ② 빈 값을 줬다.
    await expectLater(
      GDriveSignIn.connect(serverClientId: '   '),
      throwsA(predicate(
        (Object e) => '$e'.contains('웹 애플리케이션 OAuth 클라이언트 ID'),
      )),
    );
    await expectLater(
      GDriveSignIn.initialize(serverClientId: ''),
      throwsA(predicate(
        (Object e) => '$e'.contains('웹 애플리케이션 OAuth 클라이언트 ID'),
      )),
    );

    // ③ 설정에 ID는 있지만 initialize를 안 거쳤다(플러그인을 부르지 않고 거절).
    SharedPreferences.setMockInitialValues(<String, Object>{
      'gdriveServerClientId': 'web.apps.googleusercontent.com',
    });
    await SettingsStore.init();
    await expectLater(
      GDriveSignIn.connect(),
      throwsA(predicate((Object e) => '$e'.contains('초기화'))),
    );
    expect(GDriveSignIn.initialized, isFalse);
    expect(GDriveSignIn.initializedClientId, '');
  });

  test('연결하면 웹 클라이언트 ID·계정·네이티브 표시를 저장하고, 해제하면 지운다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'gdriveServerClientId': 'web.apps.googleusercontent.com',
    });
    await SettingsStore.init();

    final _FakeSource source = _FakeSource();
    final _FakeTransport transport = _FakeTransport();
    final AuthClient client =
        await GDriveSignIn.connect(source: source, transport: transport);

    expect(source.authorizeScopes.single, GDriveSignIn.scopes,
        reason: 'Drive 읽기 전용 권한만 요청한다');
    expect(client.credentials.accessToken.data, 'fresh-token');
    client.close();
    expect(transport.closed, isTrue);

    SettingsStore s = SettingsStore.instance;
    expect(s.gdriveServerClientId, 'web.apps.googleusercontent.com');
    expect(s.gdriveAccount, 'me@example.com');
    expect(s.gdriveNative, isTrue);
    expect(s.gdriveConnected, isTrue);

    // 앱을 다시 켠 것처럼 새로 읽어도 남아 있다.
    await SettingsStore.init();
    s = SettingsStore.instance;
    expect(s.gdriveServerClientId, 'web.apps.googleusercontent.com');
    expect(s.gdriveAccount, 'me@example.com');
    expect(s.gdriveNative, isTrue);

    await GDriveSignIn.disconnect(source: source);
    expect(source.signOutCalls, 1);
    expect(s.gdriveNative, isFalse);
    expect(s.gdriveAccount, '');
    expect(s.gdriveConnected, isFalse);
    expect(s.gdriveServerClientId, 'web.apps.googleusercontent.com',
        reason: '웹 클라이언트 ID는 남겨 다시 연결을 쉽게 한다');
  });

  test('restore는 네이티브로 연결한 적이 없으면 null을 준다', () async {
    expect(await GDriveSignIn.restore(), isNull);
  });

  test('restore는 저장된 네이티브 로그인으로 조용히 토큰을 되살린다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'gdriveServerClientId': 'web.apps.googleusercontent.com',
      'gdriveNative': true,
    });
    await SettingsStore.init();

    final _FakeSource source = _FakeSource();
    final _FakeTransport transport = _FakeTransport();
    final AuthClient? client =
        await GDriveSignIn.restore(source: source, transport: transport);

    expect(client, isNotNull);
    expect(source.refreshCalls, 1);
    expect(client!.credentials.accessToken.data, 'refreshed-1');
    expect(transport.requests, isEmpty, reason: '토큰만 되살리고 요청은 아직 없다');

    // 조용히 못 얻으면 null(호출측이 루프백 폴백으로 넘어간다).
    final _FakeSource dead = _FakeSource()..refreshWorks = false;
    expect(
      await GDriveSignIn.restore(source: dead, transport: _FakeTransport()),
      isNull,
    );
  });
  test('401이면 토큰을 강제 갱신해 재전송한다', () async {
    final _FakeSource source = _FakeSource();
    final _ScriptedTransport transport = _ScriptedTransport(<int>[401, 200]);
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('old', _base.add(const Duration(hours: 1))),
      transport: transport,
      clock: () => _base,
      sleep: (Duration _) async {},
    );

    final http.Response res = await client.get(_driveUrl);

    expect(res.statusCode, 200);
    expect(source.refreshCalls, 1, reason: '401에서 한 번 강제 갱신');
    expect(transport.requests.length, 2);
    expect(
      transport.requests.last.headers['Authorization'],
      'Bearer refreshed-1',
    );
  });

  test('갱신 후에도 401이면 GDriveTokenExpiredException', () async {
    final _FakeSource source = _FakeSource();
    final _ScriptedTransport transport = _ScriptedTransport(<int>[401, 401]);
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('old', _base.add(const Duration(hours: 1))),
      transport: transport,
      clock: () => _base,
      sleep: (Duration _) async {},
    );

    await expectLater(
      client.get(_driveUrl),
      throwsA(isA<GDriveTokenExpiredException>()),
    );
    expect(source.refreshCalls, 1);
    expect(transport.requests.length, 2);
  });

  test('401인데 갱신도 실패하면 GDriveTokenExpiredException', () async {
    final _FakeSource source = _FakeSource()..refreshWorks = false;
    final _ScriptedTransport transport = _ScriptedTransport(<int>[401]);
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('old', _base.add(const Duration(hours: 1))),
      transport: transport,
      clock: () => _base,
      sleep: (Duration _) async {},
    );

    await expectLater(
      client.get(_driveUrl),
      throwsA(isA<GDriveTokenExpiredException>()),
    );
    expect(source.refreshCalls, 1);
  });

  test('429 + Retry-After: 0 이면 그만큼만 기다려 재시도한다', () async {
    final _FakeSource source = _FakeSource();
    final List<Duration> waits = <Duration>[];
    final _ScriptedTransport transport = _ScriptedTransport(<int>[429, 200]);
    transport.headers = <String, String>{'retry-after': '0'};
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('tok', _base.add(const Duration(hours: 1))),
      transport: transport,
      clock: () => _base,
      sleep: (Duration d) async => waits.add(d),
    );

    final http.Response res = await client.get(_driveUrl);

    expect(res.statusCode, 200);
    expect(transport.requests.length, 2);
    expect(waits, <Duration>[Duration.zero]);
  });

  test('5xx는 지수 백오프로 재시도한다(주입 sleep으로 대기값 확인)', () async {
    final _FakeSource source = _FakeSource();
    final List<Duration> waits = <Duration>[];
    final _ScriptedTransport transport =
        _ScriptedTransport(<int>[503, 500, 200]);
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('tok', _base.add(const Duration(hours: 1))),
      transport: transport,
      clock: () => _base,
      sleep: (Duration d) async => waits.add(d),
    );

    final http.Response res = await client.get(_driveUrl);

    expect(res.statusCode, 200);
    expect(transport.requests.length, 3);
    expect(waits, <Duration>[
      const Duration(milliseconds: 400),
      const Duration(milliseconds: 1200),
    ]);
  });

  test('스트리밍 요청은 재시도하지 않는다(1회)', () async {
    final _FakeSource source = _FakeSource();
    final _ScriptedTransport transport = _ScriptedTransport(<int>[503]);
    final GDriveSignInClient client = GDriveSignInClient(
      source: source,
      initial: GDriveToken('tok', _base.add(const Duration(hours: 1))),
      transport: transport,
      clock: () => _base,
      sleep: (Duration _) async {},
    );

    final http.StreamedRequest req = http.StreamedRequest('GET', _driveUrl);
    req.sink.close();
    final http.StreamedResponse res = await client.send(req);

    expect(res.statusCode, 503);
    expect(transport.requests.length, 1, reason: '재생 불가 요청은 재시도 없음');
  });

  group('네이티브 로그인 실패 안내', () {
    test('예외 문구로 원인을 고른다', () {
      expect(
        classifyGDriveNativeFailure(Exception('Sign-in canceled')),
        GDriveNativeFailure.canceled,
      );
      expect(
        classifyGDriveNativeFailure(Exception('PlatformException(403: access_denied)')),
        GDriveNativeFailure.accessDenied,
      );
      expect(
        classifyGDriveNativeFailure(
          Exception('com.google.android.gms.common.api.ApiException: 10: '),
        ),
        GDriveNativeFailure.clientMismatch,
      );
      expect(
        classifyGDriveNativeFailure(Exception('signature mismatch')),
        GDriveNativeFailure.clientMismatch,
      );
      expect(
        classifyGDriveNativeFailure(Exception('boom')),
        GDriveNativeFailure.unknown,
      );
    });

    test('모든 안내 문구에 영어 번역이 있다', () {
      setAppTextEnglish(true);
      addTearDown(() => setAppTextEnglish(false));
      bool checked = false;
      for (final GDriveNativeFailure failure in GDriveNativeFailure.values) {
        final String message = gdriveNativeFailureMessage(failure);
        if (message.isEmpty) continue; // 원문을 그대로 쓰는 경우
        expect(tr(message), isNot(message), reason: '$failure 번역 누락');
        checked = true;
      }
      expect(checked, isTrue);
    });
  });
}
