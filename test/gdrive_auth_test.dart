import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:laf_gallery/data/gdrive_auth.dart';
import 'package:laf_gallery/data/gdrive_signin.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// `google_sign_in`을 타지 않는 토큰 소스.
class _StubSource implements GDriveTokenSource {
  int refreshCalls = 0;
  bool works = true;

  @override
  String? get accountLabel => 'me@example.com';

  @override
  Future<GDriveToken> authorize(List<String> scopes) async =>
      GDriveToken('auth', DateTime.now().toUtc().add(const Duration(hours: 1)));

  @override
  Future<GDriveToken?> refresh(List<String> scopes) async {
    refreshCalls++;
    if (!works) return null;
    return GDriveToken(
      'refreshed-$refreshCalls',
      DateTime.now().toUtc().add(const Duration(hours: 1)),
    );
  }

  @override
  Future<void> signOut() async {}
}

/// 아무 요청이나 200 JSON으로 답하는 전송(복원은 요청을 보내지 않는다).
class _DummyTransport extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode('{}')),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );

  @override
  void close() => closed = true;
}

/// 모든 요청에 401을 돌려주는 전송(토큰 만료 재현).
class _Always401Transport extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode('{"error":{"code":401}}')),
        401,
        headers: <String, String>{'content-type': 'application/json'},
      );

  @override
  void close() => closed = true;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'gdriveServerClientId': 'web.apps.googleusercontent.com',
      'gdriveNative': true,
      'gdriveAccount': 'me@example.com',
    });
    await SettingsStore.init();
    GDriveAuth.dispose();
  });

  test('restore는 캐시된 클라이언트를 재사용한다(토큰 소스 1회)', () async {
    final _StubSource source = _StubSource();
    final _DummyTransport transport = _DummyTransport();

    final AuthClient? first =
        await GDriveAuth.restore(source: source, transport: transport);
    final AuthClient? second =
        await GDriveAuth.restore(source: source, transport: transport);

    expect(first, isNotNull);
    expect(identical(first, second), isTrue, reason: '같은 클라이언트를 재사용');
    expect(source.refreshCalls, 1);
    expect(transport.closed, isFalse);
  });

  test('disconnectPreferred는 캐시 클라이언트를 닫는다', () async {
    final _StubSource source = _StubSource();
    final _DummyTransport transport = _DummyTransport();

    expect(
      await GDriveAuth.restore(source: source, transport: transport),
      isNotNull,
    );
    await GDriveAuth.disconnectPreferred();

    expect(transport.closed, isTrue);
  });

  test('dispose는 캐시 클라이언트를 닫는다', () async {
    final _StubSource source = _StubSource();
    final _DummyTransport transport = _DummyTransport();

    expect(
      await GDriveAuth.restore(source: source, transport: transport),
      isNotNull,
    );
    GDriveAuth.dispose();

    expect(transport.closed, isTrue);
  });

  test('401로 만료되면 캐시를 비워 다음 restore가 새로 만든다', () async {
    final _StubSource source = _StubSource();
    final _Always401Transport transport = _Always401Transport();

    final AuthClient? first =
        await GDriveAuth.restore(source: source, transport: transport);
    expect(first, isNotNull);

    // 이 시점부터 조용한 갱신도 실패한다고 가정한다.
    source.works = false;

    // 캐시된 클라이언트로 요청 → 401 → 강제 갱신 실패 → 만료 예외.
    await expectLater(
      first!.get(Uri.parse('https://www.googleapis.com/drive/v3/files')),
      throwsA(isA<GDriveTokenExpiredException>()),
    );
    // 만료를 알렸으니 캐시가 비워지고 클라이언트가 닫힌다.
    expect(transport.closed, isTrue, reason: '만료 시 캐시 무효화');

    // 이제 갱신이 되면 다음 restore는 **다른** 클라이언트를 만든다.
    source.works = true;
    final AuthClient? second =
        await GDriveAuth.restore(source: source, transport: transport);
    expect(second, isNotNull);
    expect(identical(first, second), isFalse, reason: '캐시가 비워졌으므로 새로 생성');
    // ① 첫 restore ② 401 후 강제 갱신 시도 ③ 새 restore
    expect(source.refreshCalls, 3);
  });
}
