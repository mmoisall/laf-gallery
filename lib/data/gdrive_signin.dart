import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'settings_store.dart';

/// 네이티브 로그인이 돌려주는 액세스 토큰 하나.
class GDriveToken {
  const GDriveToken(this.accessToken, this.expiry);

  /// `Authorization: Bearer <이 값>`에 들어가는 문자열.
  final String accessToken;

  /// 만료 시각(**UTC**). 구글 액세스 토큰은 약 1시간짜리다.
  final DateTime expiry;
}

/// [GDriveSignInClient]가 토큰을 얻어 오는 곳.
///
/// `google_sign_in` 플러그인 호출을 이 인터페이스 **뒤로만** 두면, 단위
/// 테스트는 가짜 소스를 넣어 플랫폼 채널을 타지 않는다.
abstract class GDriveTokenSource {
  /// 계정 선택창(사용자 상호작용)을 띄우고 토큰을 받는다.
  Future<GDriveToken> authorize(List<String> scopes);

  /// 마지막 계정으로 **UI 없이** 토큰을 다시 받는다.
  ///
  /// 조용히 못 받으면 null(호출측은 "만료됨"으로 다룬다).
  Future<GDriveToken?> refresh(List<String> scopes);

  /// 로그아웃(다음 요청부터 계정 선택창이 다시 뜬다).
  Future<void> signOut();

  /// 계정 표시(이메일 → 이름 → id). 모르면 null.
  String? get accountLabel;
}

/// 네이티브 토큰이 만료됐는데 조용히 갱신하지 못했을 때.
///
/// 뜻으로는 HTTP 401(다시 로그인 필요)과 같다 — 호출측은 "연결 안 됨"으로
/// 다루거나 화면에서 다시 연결을 안내하면 된다.
class GDriveTokenExpiredException implements Exception {
  const GDriveTokenExpiredException();

  /// 다시 로그인이 필요하다는 뜻의 상태 코드.
  static const int statusCode = 401;

  @override
  String toString() =>
      'Google 로그인이 만료되었습니다. [Google 계정으로 연결]을 다시 눌러 주세요.';
}

/// 네이티브 로그인 토큰을 `Authorization` 헤더로 붙여 주는 [AuthClient].
///
/// - 이미 받아 둔 토큰([initial])으로 만들고, 요청을 보낼 때 토큰이
///   만료됐으면 [GDriveTokenSource.refresh]로 **조용히** 갱신한다.
/// - 갱신까지 실패하면 [GDriveTokenExpiredException]을 던진다.
/// - 실제 응답이 `401`이면 토큰을 한 번 **강제로** 갱신해 원 요청을 다시
///   보낸다(추정 만료가 빗나가도 스스로 복구한다). 그래도 401이면
///   [GDriveTokenExpiredException]을 던진다.
/// - `429`/`500`/`502`/`503`/`504`와 소켓/전송 오류는 지수 백오프로 재시도한다
///   (`Retry-After`가 있으면 그 값을 우선). 최대 3회 시도.
/// - 재시도는 **재생 가능한** [http.Request]만 대상으로 한다(본문을 다시 흘릴 수
///   있는 요청). `MultipartRequest`/`StreamedRequest` 같은 스트리밍 요청은
///   한 번만 보낸다.
/// - [transport]를 주면 실제 소켓 대신 그것으로 보낸다(테스트 주입용).
///   주지 않으면 연결/유휴 타임아웃을 둔 [IOClient]를 만든다.
/// - [sleep]으로 백오프 대기를 주입한다(테스트에서 실제로 기다리지 않게).
class GDriveSignInClient extends http.BaseClient implements AuthClient {
  GDriveSignInClient({
    required GDriveTokenSource source,
    required GDriveToken initial,
    List<String> scopes = GDriveSignIn.scopes,
    http.Client? transport,
    DateTime Function()? clock,
    Future<void> Function(Duration duration)? sleep,
    this.onAuthExpired,
  })  : _tokenSource = source,
        _scopes = scopes,
        _transport = transport ?? _defaultTransport(),
        _now = clock ?? _utcNow,
        _sleep = sleep ?? _defaultSleep,
        _credentials = _credentialsFor(initial, scopes);

  /// 재시도해도 되는(일시적) 상태 코드.
  static const Set<int> _retryableStatus = <int>{429, 500, 502, 503, 504};

  /// 첫 시도 + 재시도 2회 = 최대 3회.
  static const int _maxAttempts = 3;

  /// 백오프 상한(`Retry-After`가 더 커도 이만큼만 기다린다).
  static const Duration _maxBackoff = Duration(seconds: 5);

  /// 지수 백오프(첫 재시도 0.4초, 다음 1.2초 …).
  static const List<int> _backoffMs = <int>[400, 1200, 3600];

  /// 토큰 갱신까지 실패했을 때 한 번 불린다(예: 캐시 무효화로 다음 시도에 재로그인).
  final void Function()? onAuthExpired;

  final GDriveTokenSource _tokenSource;
  final List<String> _scopes;
  final http.Client _transport;
  final DateTime Function() _now;
  final Future<void> Function(Duration duration) _sleep;
  AccessCredentials _credentials;

  /// 지금 쓰는 자격 증명(마지막으로 받은 토큰).
  @override
  AccessCredentials get credentials => _credentials;

  @override
  /// 토큰이 완전히 만료됐다 — 캐시 같은 호출측에 알리고 예외를 던진다.
  ///
  /// 알림은 "다음 시도에서 새로 로그인해 보라"는 신호다(캐시를 비우면
  /// 다음 restore가 조용한 재로그인을 시도한다).
  Never _failExpired() {
    final void Function()? notify = onAuthExpired;
    if (notify != null) {
      try {
        notify();
      } catch (_) {
        // 알림 실패가 원래 오류를 가리면 안 된다.
      }
    }
    throw const GDriveTokenExpiredException();
  }

  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // 본문을 다시 흘릴 수 있는 요청만 재생할 수 있다.
    final bool replayable = request is http.Request;
    http.BaseRequest current = request;
    int attempts = 0;
    bool refreshedAfter401 = false;

    while (true) {
      current.headers['Authorization'] = 'Bearer ${await _validToken()}';
      final http.StreamedResponse response;
      try {
        response = await _transport.send(current);
      } on SocketException {
        if (!replayable || !_canRetry(attempts)) rethrow;
        await _sleep(_backoffFor(attempts));
        attempts++;
        current = _clone(request);
        continue;
      } on http.ClientException {
        if (!replayable || !_canRetry(attempts)) rethrow;
        await _sleep(_backoffFor(attempts));
        attempts++;
        current = _clone(request);
        continue;
      }

      final int status = response.statusCode;
      // 401: 토큰이 실제로 거부됐다 — 한 번 강제 갱신해 다시 보낸다.
      if (status == 401 && replayable) {
        await _drain(response);
        // 갱신 후에도 401이면 더는 방법이 없다(다시 로그인 필요).
        if (refreshedAfter401) _failExpired();
        final GDriveToken? next = await _forceRefresh();
        if (next == null || next.accessToken.isEmpty) {
          _failExpired();
        }
        _credentials = _credentialsFor(next, _scopes);
        refreshedAfter401 = true;
        current = _clone(request);
        continue;
      }
      // 429/5xx: Retry-After 우선, 없으면 지수 백오프로 다시 보낸다.
      if (_retryableStatus.contains(status) &&
          replayable &&
          _canRetry(attempts)) {
        final Duration wait =
            _retryAfterOf(response.headers['retry-after']) ??
                _backoffFor(attempts);
        await _drain(response);
        await _sleep(wait);
        attempts++;
        current = _clone(request);
        continue;
      }
      return response;
    }
  }

  @override
  void close() => _transport.close();

  /// 지금 쓸 수 있는 토큰. 만료됐으면 조용히 갱신하고, 그것도 안 되면 던진다.
  Future<String> _validToken() async {
    final AccessToken current = _credentials.accessToken;
    if (!_now().isAfter(current.expiry)) return current.data;
    final GDriveToken? next = await _forceRefresh();
    if (next == null || next.accessToken.isEmpty) {
      _failExpired();
    }
    _credentials = _credentialsFor(next, _scopes);
    return next.accessToken;
  }

  /// 실패를 흘리지 않고 토큰을 강제로 다시 받는다(못 받으면 null).
  Future<GDriveToken?> _forceRefresh() async {
    try {
      return await _tokenSource.refresh(_scopes);
    } catch (_) {
      return null;
    }
  }

  /// 아직 재시도할 여지가 있는가.
  static bool _canRetry(int attempts) => attempts < _maxAttempts - 1;

  /// 다음 재시도까지 기다릴 시간(지수 백오프, 상한 [_maxBackoff]).
  Duration _backoffFor(int attempt) {
    final int index = attempt < 0
        ? 0
        : (attempt >= _backoffMs.length ? _backoffMs.length - 1 : attempt);
    return Duration(milliseconds: _backoffMs[index]);
  }

  /// `Retry-After`(초 단위)를 읽는다. 없거나 형식이 다르면 null.
  Duration? _retryAfterOf(String? value) {
    if (value == null) return null;
    final int? seconds = int.tryParse(value.trim());
    if (seconds == null || seconds < 0) return null;
    final Duration d = Duration(seconds: seconds);
    return d > _maxBackoff ? _maxBackoff : d;
  }

  /// 재시도 전에 이전 응답을 정리한다(연결을 붙잡지 않게).
  Future<void> _drain(http.StreamedResponse response) async {
    try {
      await response.stream.drain<void>();
    } catch (_) {
      // 이미 끊긴 응답이어도 재시도는 계속한다.
    }
  }

  /// 재생 가능한 요청을 다시 보내기 위해 복제한다(원본은 한 번만 쓸 수 있다).
  static http.Request _clone(http.Request request) => http.Request(
        request.method,
        request.url,
      )
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection
        ..bodyBytes = request.bodyBytes;

  /// 실제 소켓용 클라이언트(연결/유휴 타임아웃을 둔다).
  static http.Client _defaultTransport() {
    final HttpClient http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 20);
    return IOClient(http);
  }

  static Future<void> _defaultSleep(Duration duration) =>
      Future<void>.delayed(duration);

  static AccessCredentials _credentialsFor(
    GDriveToken token,
    List<String> scopes,
  ) =>
      AccessCredentials(
        AccessToken('Bearer', token.accessToken, token.expiry),
        null,
        scopes,
      );

  static DateTime _utcNow() => DateTime.now().toUtc();
}

/// `google_sign_in`(v7) 플러그인을 직접 부르는 소스.
///
/// 플러그인을 만지는 코드는 **이 클래스 안에만** 있다.
class GoogleSignInTokenSource implements GDriveTokenSource {
  GoogleSignInTokenSource({DateTime Function()? clock, Duration? tokenLifetime})
      : _now = clock ?? (() => DateTime.now().toUtc()),
        _lifetime = tokenLifetime ?? GDriveSignIn.tokenLifetime;

  final DateTime Function() _now;
  final Duration _lifetime;

  /// 마지막으로 로그인/복원한 계정(계정 표시와 갱신에 쓴다).
  GoogleSignInAccount? _account;

  @override
  String? get accountLabel {
    final GoogleSignInAccount? a = _account;
    if (a == null) return null;
    if (a.email.isNotEmpty) return a.email;
    final String? name = a.displayName;
    if (name != null && name.isNotEmpty) return name;
    return a.id.isEmpty ? null : a.id;
  }

  @override
  Future<GDriveToken> authorize(List<String> scopes) async {
    final GoogleSignInAccount account =
        await GoogleSignIn.instance.authenticate(scopeHint: scopes);
    _account = account;
    final GoogleSignInClientAuthorization authz =
        await account.authorizationClient.authorizeScopes(scopes);
    return GDriveToken(authz.accessToken, _now().add(_lifetime));
  }

  @override
  Future<GDriveToken?> refresh(List<String> scopes) async {
    try {
      GoogleSignInAccount? account = _account;
      if (account == null) {
        final Future<GoogleSignInAccount?>? pending =
            GoogleSignIn.instance.attemptLightweightAuthentication();
        account = pending == null ? null : await pending;
        if (account != null) _account = account;
      }
      final GoogleSignInAuthorizationClient client =
          account?.authorizationClient ??
              GoogleSignIn.instance.authorizationClient;
      final GoogleSignInClientAuthorization? authz =
          await client.authorizationForScopes(scopes);
      if (authz == null || authz.accessToken.isEmpty) return null;
      return GDriveToken(authz.accessToken, _now().add(_lifetime));
    } catch (_) {
      // 조용한 시도라 실패를 흘리지 않는다(호출측이 폴백/재로그인을 고른다).
      return null;
    }
  }

  @override
  Future<void> signOut() async {
    _account = null;
    await GoogleSignIn.instance.signOut();
  }
}

/// 네이티브 구글 계정 선택창으로 로그인해 Google Drive 토큰을 얻는다.
///
/// - [initialize]로 **웹 애플리케이션** OAuth 클라이언트 ID(`serverClientId`)를
///   넘긴 뒤 [connect]로 계정 선택창을 띄운다(안드로이드에서 이 값이 없으면
///   SDK가 `serverClientId must be provided on Android`로 실패한다).
/// - [connect]가 준 [AuthClient]는 요청마다 `Bearer` 토큰을 붙이고, 만료되면
///   조용히 다시 받는다.
/// - 연결 상태(계정 표시)와 웹 클라이언트 ID는 [SettingsStore]에 남긴다.
///   앱을 다시 켜면 [restore]가 조용히 되살린다.
/// - 브라우저를 여는 기존 루프백 방식은 [GDriveAuth]에 폴백으로 남아 있다.
class GDriveSignIn {
  GDriveSignIn._();

  /// 앱은 내려받기/읽기만 하므로 읽기 전용 권한만 요청한다.
  static const List<String> scopes = <String>[
    'https://www.googleapis.com/auth/drive.readonly',
  ];

  /// 네이티브 액세스 토큰의 수명(구글은 약 1시간). 만료 시 조용히 갱신한다.
  static const Duration tokenLifetime = Duration(hours: 1);

  /// 성공한 초기화(재호출 시 재사용). 실패하면 다시 null이 된다.
  static Future<void>? _init;

  /// 초기화에 쓴 웹 클라이언트 ID.
  static String _initClientId = '';

  /// [initialize]가 성공했는가(플러그인이 계정 선택창을 띄울 준비가 됐는가).
  static bool get initialized => _init != null;

  /// 초기화에 쓴 웹 클라이언트 ID(초기화 전이면 '').
  static String get initializedClientId => _initClientId;

  /// 넘긴 ID로 초기화한다. 같은 ID로 다시 부르면 앞선 초기화를 재사용한다.
  ///
  /// (플러그인은 프로세스당 한 번만 초기화하는 것을 전제하지만, 설정에서
  /// 웹 클라이언트 ID를 바꾼 경우를 위해 다른 ID면 다시 초기화한다.)
  static Future<void> initialize({required String serverClientId}) async {
    final String id = serverClientId.trim();
    if (id.isEmpty) throw Exception(webClientIdMessage);
    final Future<void>? done = _init;
    if (done != null && _initClientId == id) return done;
    _initClientId = id;
    try {
      await GoogleSignIn.instance.initialize(serverClientId: id);
      _init = Future<void>.value();
    } catch (_) {
      _init = null;
      _initClientId = '';
      rethrow;
    }
  }

  /// 계정 선택창을 띄워 연결한다(사용자 상호작용이 필요하므로 버튼에서 부른다).
  ///
  /// - [serverClientId]를 주면 그 값으로 (다르면 다시) 초기화한다. 안 주면
  ///   설정의 `gdriveServerClientId`를 쓰고, **이미 초기화돼 있어야** 한다.
  /// - 성공하면 웹 클라이언트 ID·계정 표시·네이티브 연결 표시를 저장하고
  ///   자동 갱신되는 [AuthClient]를 준다(다 쓰면 `close()`).
  static Future<AuthClient> connect({
    String? serverClientId,
    GDriveTokenSource? source,
    http.Client? transport,
    DateTime Function()? clock,
    void Function()? onAuthExpired,
  }) async {
    final SettingsStore settings = SettingsStore.instance;
    final String id = (serverClientId ?? settings.gdriveServerClientId).trim();
    if (id.isEmpty) throw Exception(webClientIdMessage);
    final GDriveTokenSource src;
    if (source != null) {
      src = source;
    } else {
      if (serverClientId != null) {
        await initialize(serverClientId: id);
      } else if (!(_init != null && _initClientId == id)) {
        throw Exception(
          '네이티브 Google 로그인을 쓰려면 웹 클라이언트 ID로 먼저 초기화해야 합니다'
          '(GDriveSignIn.initialize).',
        );
      }
      src = GoogleSignInTokenSource(clock: clock);
    }
    final GDriveToken token = await src.authorize(scopes);
    if (token.accessToken.isEmpty) {
      throw Exception('Google이 액세스 토큰을 주지 않았습니다. 다시 로그인하세요.');
    }
    settings.setGdriveServerClientId(id);
    settings.setGdriveAccount(src.accountLabel ?? '');
    settings.setGdriveNative(true);
    return GDriveSignInClient(
      source: src,
      initial: token,
      transport: transport,
      clock: clock,
      onAuthExpired: onAuthExpired,
    );
  }

  /// 저장된 계정으로 조용히(UI 없이) 연결을 되살린다. 못 하면 null.
  ///
  /// 네이티브로 연결한 적이 없으면 **아무것도 하지 않고** null을 준다
  /// (호출측이 루프백 폴백으로 넘어간다).
  static Future<AuthClient?> restore({
    GDriveTokenSource? source,
    http.Client? transport,
    DateTime Function()? clock,
    void Function()? onAuthExpired,
  }) async {
    final SettingsStore settings = SettingsStore.instance;
    if (!settings.gdriveNative) return null;
    final String id = settings.gdriveServerClientId.trim();
    if (id.isEmpty) return null;
    if (source == null) {
      try {
        if (!(_init != null && _initClientId == id)) {
          await initialize(serverClientId: id);
        }
      } catch (_) {
        return null;
      }
    }
    final GDriveTokenSource src =
        source ?? GoogleSignInTokenSource(clock: clock);
    GDriveToken? token;
    try {
      token = await src.refresh(scopes);
    } catch (_) {
      return null;
    }
    if (token == null || token.accessToken.isEmpty) return null;
    return GDriveSignInClient(
      source: src,
      initial: token,
      transport: transport,
      clock: clock,
      onAuthExpired: onAuthExpired,
    );
  }

  /// 로그아웃하고 네이티브 연결 표시/계정 표시를 지운다.
  ///
  /// Google 쪽 권한 취소(revoke)는 하지 않는다 — 완전 취소는
  /// myaccount.google.com/permissions. **웹 클라이언트 ID는 남겨** 다시
  /// 연결을 쉽게 한다.
  static Future<void> disconnect({GDriveTokenSource? source}) async {
    try {
      await (source ?? GoogleSignInTokenSource()).signOut();
    } catch (_) {
      // 플러그인이 없는 환경/이미 로그아웃된 상태 — 설정 정리는 계속한다.
    }
    final SettingsStore settings = SettingsStore.instance;
    settings.setGdriveNative(false);
    settings.setGdriveAccount('');
  }

  /// 웹 클라이언트 ID가 없을 때의 안내(설정 화면과 같은 문구).
  static const String webClientIdMessage =
      '웹 애플리케이션 OAuth 클라이언트 ID(serverClientId)를 입력하세요';
}

/// 네이티브 로그인(계정 선택창)이 실패한 흔한 원인.
enum GDriveNativeFailure {
  /// 사용자가 계정 선택창/동의 화면을 닫았다.
  canceled,

  /// 구글이 앱 접근을 막았다 — 대개 콘솔의 "테스트 사용자"에 계정이 없어서다
  /// (동의 화면이 "테스트" 상태면 승인된 테스터만 로그인할 수 있다).
  accessDenied,

  /// 앱 서명/패키지가 콘솔의 Android OAuth 클라이언트와 다르다.
  clientMismatch,

  /// 그 밖의 오류 — 원문을 그대로 보여 준다.
  unknown,
}

/// 실패 예외의 문구로 원인을 고른다(순수 함수라 테스트로 고정한다).
GDriveNativeFailure classifyGDriveNativeFailure(Object error) {
  final String text = error.toString().toLowerCase();
  bool has(List<String> keys) => keys.any(text.contains);

  if (has(<String>['access_denied', 'accessdenied', '403'])) {
    return GDriveNativeFailure.accessDenied;
  }
  if (has(<String>[
    'developer_error',
    'apiexception: 10',
    'api: 10',
    'signature',
    'sha-1',
    'sha1',
  ])) {
    return GDriveNativeFailure.clientMismatch;
  }
  if (has(<String>['cancel', '취소'])) return GDriveNativeFailure.canceled;
  return GDriveNativeFailure.unknown;
}

/// 원인별 안내 문구(한국어 원문 — 화면에서 `tr()`로 번역해 쓴다).
///
/// [GDriveNativeFailure.unknown]은 빈 문자열이라 호출측이 원문을 보여 준다.
String gdriveNativeFailureMessage(GDriveNativeFailure failure) {
  switch (failure) {
    case GDriveNativeFailure.canceled:
      return '로그인이 취소되었습니다';
    case GDriveNativeFailure.accessDenied:
      return 'Google이 로그인을 차단했습니다 — 클라우드 콘솔 > OAuth 동의 화면 > "테스트 사용자"에 '
          '이 계정을 추가했는지 확인하세요(앱 심사 전 상태).';
    case GDriveNativeFailure.clientMismatch:
      return '앱 서명이 콘솔의 Android OAuth 클라이언트와 다릅니다 — 패키지 이름과 SHA-1을 '
          '확인하세요(위 "콘솔에 넣을 값" 참고).';
    case GDriveNativeFailure.unknown:
      return '';
  }
}
