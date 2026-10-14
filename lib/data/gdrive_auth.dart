import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'gdrive_signin.dart';
import 'settings_store.dart';

/// Google Drive 연결의 **진입점**(네이티브 우선 + 루프백 폴백).
///
/// - 기본 경로는 [gdrive_signin]의 네이티브 로그인(`google_sign_in`)이다 —
///   설정에 웹 애플리케이션 OAuth 클라이언트 ID(`gdriveServerClientId`)가
///   있으면 [connectPreferred]/[restore]가 그쪽을 먼저 쓴다.
/// - 이 파일의 루프백 OAuth는 **폴백**으로 남는다. 사용자가 클라우드 콘솔에서
///   만든 **데스크톱 앱** 클라이언트 ID/시크릿을 [SettingsStore]에 넣으면,
///   `http://127.0.0.1:<임의 포트>`로 리디렉션을 받는 루프백 방식으로
///   동작한다(SHA-1 지문 등록이 필요 없다).
/// - 인증 URL은 기본 브라우저로 연다([launchUrl] + `externalApplication`).
/// - 받은 리프레시 토큰·클라이언트 시크릿은 [SettingsStore](=
///   `SharedPreferences`)에 **평문**으로 저장한다. 별도 파일을 만들지 않는다.
///
/// `oauth2` 패키지 대신 `googleapis_auth`의 코드 교환
/// ([obtainAccessCredentialsViaCodeExchange])을 쓰고, 리디렉션을 받는
/// 루프백 HTTP 서버는 이 파일에서 직접 띄운다.
class GDriveAuth {
  GDriveAuth._();

  /// 앱은 내려받기/읽기만 하므로 읽기 전용 권한만 요청한다.
  static const List<String> scopes = GDriveSignIn.scopes;

  /// Google OAuth 2.0 인증 엔드포인트(설치형 앱).
  static const String authorizationEndpoint =
      'https://accounts.google.com/o/oauth2/v2/auth';

  /// 사용자가 브라우저에서 인증을 마칠 때까지 기다리는 상한.
  static const Duration consentTimeout = Duration(minutes: 10);

  /// [restore]가 되살린 인증 클라이언트 캐시(키 = 네이티브 여부 + 계정 표시).
  ///
  /// 화면마다 [restore]를 불러도 같은 클라이언트를 재사용해 소켓/토큰 갱신을
  /// 낭비하지 않는다. 만료가 임박하면(5분 이내) 버리고 새로 만든다.
  static AuthClient? _cached;
  static String _cachedKey = '';

  /// 캐시 키(네이티브 여부 + 계정 표시).
  static String _cacheKeyOf(SettingsStore s) =>
      '${s.gdriveNative}|${s.gdriveAccount}';

  /// 캐시된 클라이언트가 아직 쓸 만한가(만료 5분 이전이 아님).
  static bool _cachedUsable(AuthClient client) {
    try {
      final DateTime expiry = client.credentials.accessToken.expiry;
      return DateTime.now()
          .toUtc()
          .isBefore(expiry.subtract(const Duration(minutes: 5)));
    } catch (_) {
      return false;
    }
  }

  /// 캐시를 비우고 쥐고 있던 클라이언트를 닫는다.
  static void _invalidateCache() {
    final AuthClient? old = _cached;
    _cached = null;
    _cachedKey = '';
    if (old != null) {
      try {
        old.close();
      } catch (_) {
        // 이미 닫힌 클라이언트를 닫아도 조용히 넘어간다.
      }
    }
  }

  /// 캐시된 인증 클라이언트를 닫는다(앱 종료/테스트 정리용).
  static void dispose() => _invalidateCache();

  /// 브라우저로 인증 URL을 연다(기본 동작).
  static Future<bool> _openInBrowser(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  /// 네이티브(계정 선택창) 우선, 아니면 루프백 OAuth로 연결한다.
  ///
  /// 설정에 웹 애플리케이션 클라이언트 ID(`gdriveServerClientId`)가 있으면
  /// [GDriveSignIn.connect]로 계정 선택창을 띄우고, 없으면 이 파일의
  /// 루프백 OAuth(브라우저)로 넘어간다.
  static Future<AuthClient> connectPreferred({
    String? clientId,
    String? clientSecret,
    Future<bool> Function(Uri uri)? openBrowser,
  }) async {
    final SettingsStore settings = SettingsStore.instance;
    final String webId = settings.gdriveServerClientId.trim();
    final AuthClient client = webId.isNotEmpty
        ? await GDriveSignIn.connect(serverClientId: webId)
        : await connect(
            clientId: clientId ?? settings.gdriveClientId,
            clientSecret: clientSecret ?? settings.gdriveClientSecret,
            openBrowser: openBrowser,
          );
    // 새 연결이 활성 경로다 — 낡은 캐시는 버린다(연결 버튼은 드물게 눌린다).
    _invalidateCache();
    return client;
  }

  /// 루프백 인증으로 연결한다.
  ///
  /// 성공하면 토큰/시크릿/계정 표시를 [SettingsStore]에 저장하고, 이후
  /// 요청마다 액세스 토큰을 자동 갱신하는 [AuthClient]를 준다(이 클라이언트를
  /// 닫으면 내부 HTTP 클라이언트도 함께 닫힌다).
  ///
  /// 사용자가 브라우저에서 거부하면 예외를 던진다. [openBrowser]는 테스트
  /// 주입용이며 기본값은 기본 브라우저로 여는 것이다. [clientId]/
  /// [clientSecret]을 생략하면 설정에 저장된 값을 쓴다.
  static Future<AuthClient> connect({
    String? clientId,
    String? clientSecret,
    Future<bool> Function(Uri uri)? openBrowser,
  }) async {
    final SettingsStore settings = SettingsStore.instance;
    final String id = (clientId ?? settings.gdriveClientId).trim();
    final String secret = (clientSecret ?? settings.gdriveClientSecret).trim();
    if (id.isEmpty) {
      throw Exception('Google Drive 클라이언트 ID를 입력하세요');
    }
    final ClientId oauthClientId = ClientId(id, secret.isEmpty ? null : secret);

    final HttpServer server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    // 설치형 앱은 루프백 주소를 그대로 리디렉션 URI로 쓸 수 있다(포트 고정 불필요).
    final String redirectUri = 'http://127.0.0.1:${server.port}';
    final http.Client httpClient = http.Client();
    // 만든 인증 클라이언트. 성공하면 호출측에 넘기고(handedOff), 실패하면
    // 여기서 닫아 소켓을 새지 않게 한다.
    AuthClient? created;
    bool handedOff = false;
    try {
      final String state = _randomState();
      final Uri authUri = Uri.parse(authorizationEndpoint).replace(
        queryParameters: <String, String>{
          'client_id': id,
          'response_type': 'code',
          'redirect_uri': redirectUri,
          'scope': scopes.join(' '),
          // 리프레시 토큰을 반드시 받는다(앱을 다시 켜도 재연결 없이 쓴다).
          'access_type': 'offline',
          'prompt': 'consent',
          'state': state,
        },
      );

      bool ok;
      try {
        ok = await (openBrowser ?? _openInBrowser)(authUri);
      } catch (e) {
        throw Exception(
          '브라우저를 열지 못했습니다($e).\n다음 주소를 직접 여세요:\n$authUri',
        );
      }
      if (!ok) {
        throw Exception('브라우저를 열지 못했습니다.\n다음 주소를 직접 여세요:\n$authUri');
      }

      final (String code, HttpRequest callback) =
          await _waitForCode(server, state);
      final AccessCredentials credentials;
      try {
        credentials = await obtainAccessCredentialsViaCodeExchange(
          httpClient,
          oauthClientId,
          code,
          redirectUrl: redirectUri,
        );
      } catch (e) {
        // 브라우저에도 실패를 알려 준다(성공 페이지를 먼저 보여주지 않는다).
        await _replyPage(callback, '연결에 실패했습니다', '$e');
        rethrow;
      }
      final String? refreshToken = credentials.refreshToken;
      if (refreshToken == null || refreshToken.isEmpty) {
        await _replyPage(
          callback,
          '연결에 실패했습니다',
          '리프레시 토큰을 받지 못했습니다',
        );
        throw Exception(
          'Google이 리프레시 토큰을 주지 않았습니다.\n'
          'myaccount.google.com/permissions 에서 이 앱의 액세스를 삭제한 뒤 다시 연결하세요.',
        );
      }

      created = autoRefreshingClient(oauthClientId, credentials, httpClient);
      final AuthClient client = created;

      // 계정 표시(이메일)를 읽는다. Drive API가 꺼져 있으면 여기서 걸린다.
      final String account = await accountLabel(client);
      final SettingsStore s = SettingsStore.instance;
      s.setGdriveClientId(id);
      s.setGdriveClientSecret(secret);
      s.setGdriveRefreshToken(refreshToken);
      s.setGdriveAccount(account);
      // 이제 활성 경로는 루프백이다(네이티브 표시를 끈다).
      s.setGdriveNative(false);
      await _replyPage(callback, '연결되었습니다', '이 창을 닫고 앱으로 돌아가세요.');
      handedOff = true;
      // 새 연결이 활성 경로다 — 낡은 캐시는 버린다.
      _invalidateCache();
      return client;
    } finally {
      await server.close(force: true);
      if (!handedOff) {
        // 실패 경로: 만든 인증 클라이언트가 있으면 그것이 httpClient까지 닫는다.
        final AuthClient? c = created;
        if (c == null) {
          httpClient.close();
        } else {
          c.close();
        }
      }
    }
  }

  /// 저장된 로그인으로 다시 연결한다(네이티브 우선 → 루프백 폴백).
  ///
  /// ① 네이티브(계정 선택창)로 연결한 적이 있으면 [GDriveSignIn.restore]로
  /// 조용히 되살린다. ② 아니면(또는 네이티브 복원이 실패하면) 저장된
  /// 리프레시 토큰(루프백)으로 되살린다.
  ///
  /// 성공한 클라이언트는 **정적 캐시**에 두고 재사용한다(키 = 네이티브 여부 +
  /// 계정 표시). 그래서 화면마다 [restore]를 불러도 플러그인/토큰 갱신이 다시
  /// 일어나지 않는다. 만료가 임박(5분 이내)하거나 설정이 바뀌면 새로 만든다.
  ///
  /// 둘 다 안 되면 null을 준다(예외를 흘리지 않는다 — 호출측은 "연결 안 됨"으로
  /// 다룬다).
  static Future<AuthClient?> restore({
    String? clientId,
    String? clientSecret,
    String? refreshToken,
    GDriveTokenSource? source,
    http.Client? transport,
    DateTime Function()? clock,
  }) async {
    final SettingsStore s = SettingsStore.instance;
    final String key = _cacheKeyOf(s);
    final AuthClient? cached = _cached;
    if (cached != null && key == _cachedKey && _cachedUsable(cached)) {
      return cached;
    }
    // 낡은 캐시(만료 임박/설정 변경)는 닫고 새로 만든다.
    _invalidateCache();
    final AuthClient? client = await _restoreUncached(
      clientId: clientId,
      clientSecret: clientSecret,
      refreshToken: refreshToken,
      source: source,
      transport: transport,
      clock: clock,
    );
    if (client != null) {
      _cached = client;
      _cachedKey = key;
    }
    return client;
  }

  /// 캐시를 거치지 않는 실제 복원(네이티브 → 루프백).
  static Future<AuthClient?> _restoreUncached({
    String? clientId,
    String? clientSecret,
    String? refreshToken,
    GDriveTokenSource? source,
    http.Client? transport,
    DateTime Function()? clock,
  }) async {
    final AuthClient? native = await GDriveSignIn.restore(
      source: source,
      transport: transport,
      clock: clock,
      // 조용한 갱신까지 실패하면 캐시를 비운다 → 다음 시도가 다시 로그인한다.
      onAuthExpired: _invalidateCache,
    );
    if (native != null) return native;
    final SettingsStore s = SettingsStore.instance;
    final String id = (clientId ?? s.gdriveClientId).trim();
    final String secret = (clientSecret ?? s.gdriveClientSecret).trim();
    final String token = (refreshToken ?? s.gdriveRefreshToken).trim();
    if (id.isEmpty || token.isEmpty) return null;
    try {
      return await clientViaRefreshToken(
        ClientId(id, secret.isEmpty ? null : secret),
        token,
        scopes,
      );
    } catch (_) {
      return null;
    }
  }

  /// 저장된 토큰/계정 표시를 지운다.
  ///
  /// Google 쪽 토큰 **취소(revoke)는 하지 않는다** — 로컬 삭제만 한다
  /// (불필요한 네트워크 호출 방지. 완전 취소는 myaccount.google.com/permissions).
  /// 클라이언트 ID/시크릿은 남겨 다시 연결을 쉽게 한다.
  static Future<void> disconnect() async {
    final SettingsStore s = SettingsStore.instance;
    s.setGdriveRefreshToken('');
    s.setGdriveAccount('');
  }

  /// 연결 해제: 활성 경로(네이티브 또는 루프백)를 정리한다.
  ///
  /// 네이티브로 연결돼 있었으면 [GDriveSignIn.disconnect](로그아웃 + 표시 정리)를
  /// 먼저 부르고, 이어서 루프백 리프레시 토큰도 지운다.
  static Future<void> disconnectPreferred() async {
    // 활성 클라이언트부터 닫는다(캐시가 죽은 클라이언트를 들고 있지 않게).
    _invalidateCache();
    if (SettingsStore.instance.gdriveNative) {
      await GDriveSignIn.disconnect();
    }
    await disconnect();
  }

  /// 인증된 클라이언트로 계정 표시(이메일 → 이름 순)를 읽는다.
  ///
  /// 설정 단계에서 흔히 틀리는 부분(Drive API 미사용 설정)을 알기 쉬운
  /// 메시지로 바꿔 던진다.
  static Future<String> accountLabel(http.Client client) async {
    try {
      final drive.About about =
          await drive.DriveApi(client).about.get($fields: 'user');
      final drive.User? user = about.user;
      final String email = user?.emailAddress ?? '';
      if (email.isNotEmpty) return email;
      return user?.displayName ?? '';
    } on drive.ApiRequestError catch (e) {
      throw Exception(describeApiError(e));
    }
  }

  /// Drive API 오류를 사용자가 바로 조치할 수 있는 문장으로 바꾼다.
  static String describeApiError(drive.ApiRequestError e) {
    final String message = e.message ?? '$e';
    if (e is drive.DetailedApiRequestError && e.status == 403) {
      return 'Google Drive 접근이 거부되었습니다(403).\n'
          '① 클라우드 콘솔 > API 및 서비스 > 라이브러리에서 "Google Drive API"를 '
          '사용 설정했는지, ② 연결한 계정에 권한이 있는지 확인하세요.\n($message)';
    }
    return 'Google Drive 요청이 실패했습니다: $message';
  }

  /// 루프백 서버로 들어온 리디렉션에서 인증 코드를 꺼낸다.
  ///
  /// 브라우저가 앞서 보내는 곁다리 요청(favicon 등)은 404로 흘려보낸다.
  /// 결과 페이지는 토큰 교환이 끝난 뒤 [connect]가 쓴다(브라우저 응답을
  /// 붙잡아 두는 이유).
  /// [consentTimeout] 안에 인증이 끝나지 않으면 예외를 던진다.
  static Future<(String, HttpRequest)> _waitForCode(
    HttpServer server,
    String state,
  ) async {
    try {
      await for (final HttpRequest request in server.timeout(consentTimeout)) {
        final Uri uri = request.uri;
        final String? error = uri.queryParameters['error'];
        final String? code = uri.queryParameters['code'];
        if (error == null && (code == null || code.isEmpty)) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          continue;
        }
        if (error != null) {
          await _replyPage(request, '연결이 취소되었습니다', error);
          throw Exception('Google 인증이 취소되었습니다($error)');
        }
        if (uri.queryParameters['state'] != state) {
          await _replyPage(request, '연결에 실패했습니다', 'state 값이 맞지 않습니다');
          throw Exception('Google 인증 응답이 올바르지 않습니다(state 불일치)');
        }
        return (code!, request);
      }
    } on TimeoutException {
      throw Exception('Google 인증 시간이 초과되었습니다(10분). 다시 시도하세요.');
    }
    throw Exception('Google 인증이 중단되었습니다');
  }

  /// 브라우저에 보여줄 짧은 결과 페이지.
  static Future<void> _replyPage(
    HttpRequest request,
    String title,
    String body,
  ) async {
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType('text', 'html', charset: 'utf-8')
      ..write(
        '<!DOCTYPE html><html><head><meta charset="utf-8">'
        '<title>$title</title></head>'
        '<body style="font-family:sans-serif;text-align:center;padding:2rem">'
        '<h2>$title</h2><p>$body</p></body></html>',
      );
    try {
      await request.response.close();
    } catch (_) {}
  }

  /// CSRF 방지용 state(예측 불가능한 난수 문자열).
  static String _randomState() {
    final Random rnd = Random.secure();
    final List<int> bytes = List<int>.generate(32, (_) => rnd.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
