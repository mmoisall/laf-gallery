import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'mega_crypto.dart';

/// MEGA API 오류(음수 코드)를 담는 예외.
///
/// [message]는 화면에 바로 보여줄 수 있는 한국어 문구다(원인 코드 포함).
class MegaApiException implements Exception {
  final int code;
  final String message;

  const MegaApiException(this.code, this.message);

  @override
  String toString() => message;
}

/// MEGA API 오류 코드를 한국어 안내로 바꾼다.
///
/// 코드 값은 SDK `include/mega/types.h`의 `ErrorCodes`를 따른다.
String megaErrorText(int code) {
  switch (code) {
    case -9:
      return 'MEGA 이메일 또는 비밀번호가 올바르지 않습니다 (MEGA -9)';
    case -26:
      return 'MEGA 2단계 인증 코드가 필요합니다 (MEGA -26)';
    case -4:
      return 'MEGA 요청이 너무 많습니다. 잠시 후 다시 시도하세요 (MEGA -4)';
    case -6:
      return 'MEGA 요청이 너무 많습니다. 잠시 후 다시 시도하세요 (MEGA -6)';
    case -15:
      return 'MEGA 세션이 만료되었습니다. 서버 편집에서 다시 연결하세요 (MEGA -15)';
    case -14:
      return 'MEGA 암호 처리에 실패했습니다(키/세션 불일치) (MEGA -14)';
    case -22:
      return 'MEGA 앱 키가 없거나 올바르지 않습니다 (MEGA -22)';
    case -17:
      return 'MEGA 저장 공간/전송 할당량이 부족합니다 (MEGA -17)';
    case -18:
      return 'MEGA 서버가 일시적으로 응답하지 않습니다. 잠시 후 다시 시도하세요 (MEGA -18)';
    case -3:
      return 'MEGA 서버가 잠시 후 다시 시도하라고 했습니다 (MEGA -3)';
    default:
      return 'MEGA 오류가 발생했습니다 (MEGA $code)';
  }
}

/// 로그인 결과(세션 + 마스터 키).
class MegaLoginResult {
  /// API 요청의 `sid` 쿼리 값(base64url).
  final String sessionId;

  /// 마스터 키(16바이트). 노드 키/속성 복호에 쓴다.
  final Uint8List masterKey;

  /// 내 사용자 핸들(base64url, 없으면 빈 문자열).
  final String userHandle;

  /// 계정 RSA 개인키(있으면). 공유 노드의 RSA 암호화 키 복호에 쓴다.
  /// 새로 로그인했을 때만 얻을 수 있다(세션 캐시에는 저장하지 않는다).
  final MegaRsaPrivateKey? rsaKey;

  /// 로그인한 이메일.
  final String email;

  const MegaLoginResult({
    required this.sessionId,
    required this.masterKey,
    required this.userHandle,
    required this.email,
    this.rsaKey,
  });
}

/// MEGA 공개 API(`https://g.api.mega.co.nz/cs`) 클라이언트.
///
/// - 요청은 JSON 배열을 POST하고, 응답도 배열이다. 첫 원소가 음수면 오류다.
/// - 세션 ID는 쿼리 파라미터 `sid`로 보낸다(SDK `MegaClient::getAuthURI`).
/// - 2단계 인증이 필요하면(-26) [mfaPrompt]로 코드를 물어 다시 시도한다.
/// - EAGAIN(-3)은 [retryDelay] 간격으로 [maxRetries]번까지 재시도한다.
/// - 주입한 [http.Client]는 닫지 않는다(소유권은 호출측).
class MegaApi {
  /// 기본 API 주소.
  static const String defaultBaseUrl = 'https://g.api.mega.co.nz/cs';

  /// 세션 ID 길이(SDK `MegaClient::SIDLEN`).
  static const int sidLength = 43;

  final http.Client _http;
  final bool _ownsHttp;
  final String baseUrl;
  final String appKey;
  final Future<String?> Function()? mfaPrompt;
  final Duration retryDelay;
  final int maxRetries;

  int _seq = 0;

  MegaApi({
    http.Client? client,
    this.baseUrl = defaultBaseUrl,
    this.appKey = '',
    this.mfaPrompt,
    this.retryDelay = const Duration(milliseconds: 700),
    this.maxRetries = 3,
  })  : _http = client ?? http.Client(),
        _ownsHttp = client == null;

  /// 실제 요청에 쓰는 HTTP 클라이언트(본문 다운로드도 여기로 한다).
  http.Client get httpClient => _http;

  /// 앱이 만든 클라이언트만 닫는다(주입 클라이언트는 그대로 둔다).
  void close() {
    if (_ownsHttp) _http.close();
  }

  Uri _uri(int id, {String? sid, String? linkHandle}) {
    final StringBuffer q = StringBuffer('?id=$id');
    if (sid != null && sid.isNotEmpty) {
      q.write('&sid=${Uri.encodeQueryComponent(sid)}');
    }
    // 폴더 링크는 세션 대신 공개 핸들을 `n` 쿼리로 보낸다
    // (SDK `MegaClient::getAuthURI`: loggedIntoFolder()일 때 `&n=<handle>`).
    if (linkHandle != null && linkHandle.isNotEmpty) {
      q.write('&n=${Uri.encodeQueryComponent(linkHandle)}');
    }
    if (appKey.isNotEmpty) {
      q.write('&ak=${Uri.encodeQueryComponent(appKey)}');
    }
    return Uri.parse('$baseUrl$q');
  }

  /// JSON 요청(오류/EAGAIN 재시도 포함). 응답의 첫 객체를 돌려준다.
  Future<Map<String, dynamic>> _request(
    List<Map<String, dynamic>> body, {
    String? sid,
    String? linkHandle,
  }) async {
    MegaApiException? last;
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      final int id = ++_seq;
      final http.Response response;
      try {
        response = await _http.post(
          _uri(id, sid: sid, linkHandle: linkHandle),
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(body),
        );
      } catch (e) {
        throw MegaApiException(0, 'MEGA 서버에 연결하지 못했습니다: $e');
      }
      if (response.statusCode == 509) {
        throw const MegaApiException(0, 'MEGA 전송 할당량이 초과되었습니다(HTTP 509)');
      }
      if (response.statusCode != 200) {
        throw MegaApiException(
          0,
          'MEGA 서버 응답 오류입니다 (HTTP ${response.statusCode})',
        );
      }
      final dynamic decoded;
      try {
        decoded = jsonDecode(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        );
      } catch (e) {
        throw MegaApiException(0, 'MEGA 응답을 해석하지 못했습니다: $e');
      }
      if (decoded is! List || decoded.isEmpty) {
        throw const MegaApiException(0, 'MEGA 응답 형식이 올바르지 않습니다');
      }
      final dynamic first = decoded.first;
      if (first is int) {
        if (first == -3 && attempt < maxRetries) {
          last = MegaApiException(first, megaErrorText(first));
          if (retryDelay > Duration.zero) {
            await Future<void>.delayed(retryDelay * (attempt + 1));
          }
          continue;
        }
        if (first < 0) {
          throw MegaApiException(first, megaErrorText(first));
        }
        throw const MegaApiException(0, 'MEGA 응답에 데이터가 없습니다');
      }
      if (first is Map<String, dynamic>) return first;
      throw const MegaApiException(0, 'MEGA 응답 형식이 올바르지 않습니다');
    }
    throw last ?? const MegaApiException(-3, 'MEGA 서버가 응답하지 않습니다');
  }

  /// prelogin(`us0`). 계정 버전과 salt(바이트)를 돌려준다.
  ///
  /// v1 계정은 MEGA의 옛 비밀번호 해시를 쓰므로 지원하지 않는다.
  Future<Uint8List> prelogin(String email) async {
    final Map<String, dynamic> res = await _request(<Map<String, dynamic>>[
      <String, dynamic>{'a': 'us0', 'user': email},
    ]);
    final Object? version = res['v'];
    final Object? salt = res['s'];
    if (version == 2 && salt is String && salt.isNotEmpty) {
      return megaBase64Decode(salt);
    }
    if (version == 1) {
      throw const MegaApiException(
        0,
        '지원하지 않는 구형 MEGA 계정(v1)입니다. MEGA 고객센터에 계정 갱신을 문의하세요',
      );
    }
    throw const MegaApiException(0, 'MEGA prelogin 응답에 salt가 없습니다');
  }

  /// 로그인(`us`). 세션 ID와 마스터 키(16바이트)를 얻는다.
  ///
  /// 2단계 인증이 필요하면 [mfaPrompt]를 최대 두 번 부른다. 콜백이 없거나
  /// 빈 값을 주면 -26 오류를 그대로 던진다.
  Future<MegaLoginResult> login({
    required String email,
    required String password,
    String? mfaCode,
    Future<String?> Function()? mfaPrompt,
  }) async {
    final Future<String?> Function()? prompt =
        mfaPrompt ?? this.mfaPrompt;
    final Uint8List salt = await prelogin(email);
    final Uint8List pwKey = megaPasswordKey(password, salt);
    final String authKey = megaBase64Encode(pwKey.sublist(16, 32));
    String? mfa = (mfaCode == null || mfaCode.trim().isEmpty)
        ? null
        : mfaCode.trim();

    for (int promptCount = 0;; promptCount++) {
      final Map<String, dynamic> body = <String, dynamic>{
        'a': 'us',
        'user': email,
        'uh': authKey,
        'sek': megaBase64Encode(megaRandomBytes(16)),
      };
      if (mfa != null) body['mfa'] = mfa;
      try {
        final Map<String, dynamic> res =
            await _request(<Map<String, dynamic>>[body]);
        return _finishLogin(email, pwKey, res);
      } on MegaApiException catch (e) {
        if (e.code != -26) rethrow;
        if (prompt == null || promptCount >= 2) rethrow;
        final String? entered = await prompt();
        if (entered == null || entered.trim().isEmpty) rethrow;
        mfa = entered.trim();
      }
    }
  }

  MegaLoginResult _finishLogin(
    String email,
    Uint8List pwKey,
    Map<String, dynamic> res,
  ) {
    final Object? k = res['k'];
    if (k is! String || k.isEmpty) {
      throw const MegaApiException(0, 'MEGA 로그인 응답에 마스터 키가 없습니다');
    }
    final Uint8List masterKey;
    try {
      masterKey = megaAesEcbDecrypt(
        pwKey.sublist(0, 16),
        megaBase64Decode(k),
      );
    } catch (_) {
      throw const MegaApiException(-14, 'MEGA 마스터 키를 복호하지 못했습니다');
    }
    if (masterKey.length != 16) {
      throw const MegaApiException(-14, 'MEGA 마스터 키 길이가 올바르지 않습니다');
    }

    final Object? csid = res['csid'];
    final Object? privk = res['privk'];
    final Object? tsid = res['tsid'];
    String sessionId;
    MegaRsaPrivateKey? rsaKey;
    if (csid is String && privk is String) {
      // 계정 RSA 개인키를 마스터 키로 풀고, 세션 ID(csid)를 복호한다.
      try {
        final Uint8List privkPlain = megaAesEcbDecrypt(
          masterKey,
          megaBase64Decode(privk),
        );
        rsaKey = MegaRsaPrivateKey.fromMegaSerialized(privkPlain);
        sessionId = megaBase64Encode(
          rsaKey.decryptLowBytes(megaBase64Decode(csid), sidLength),
        );
      } on MegaApiException {
        rethrow;
      } catch (_) {
        throw const MegaApiException(-14, 'MEGA 세션 키를 복호하지 못했습니다');
      }
    } else if (tsid is String && tsid.isNotEmpty) {
      // RSA 키가 없는 계정: 대칭 챌린지(tsid)를 검증하고 그대로 세션으로 쓴다.
      final Uint8List raw = megaBase64Decode(tsid);
      if (raw.length != sidLength) {
        throw const MegaApiException(-14, 'MEGA 세션 ID 길이가 올바르지 않습니다');
      }
      final Uint8List check = megaAesEcbEncrypt(
        masterKey,
        Uint8List.fromList(raw.sublist(0, 16)),
      );
      for (int i = 0; i < 16; i++) {
        if (check[i] != raw[sidLength - 16 + i]) {
          throw const MegaApiException(-14, 'MEGA 세션 챌린지 검증에 실패했습니다');
        }
      }
      sessionId = megaBase64Encode(raw);
    } else {
      throw const MegaApiException(0, 'MEGA 로그인 응답에 세션 정보가 없습니다');
    }

    return MegaLoginResult(
      sessionId: sessionId,
      masterKey: masterKey,
      userHandle: (res['u'] as String?) ?? '',
      email: email,
      rsaKey: rsaKey,
    );
  }

  /// 노드 목록(`f`). 첫 원소가 Cloud Drive(또는 폴더 링크) 루트다.
  ///
  /// 계정 모드는 [sessionId]가 필요하고, 폴더 링크는 세션 없이
  /// [linkHandle](링크의 폴더 핸들)만 준다.
  Future<List<Map<String, dynamic>>> fetchNodes(
    String? sessionId, {
    String? linkHandle,
  }) async {
    final Map<String, dynamic> res = await _request(
      <Map<String, dynamic>>[
        <String, dynamic>{'a': 'f', 'c': 1, 'r': 1, 'ca': 1},
      ],
      sid: sessionId,
      linkHandle: linkHandle,
    );
    final Object? files = res['f'];
    if (files is! List) {
      throw const MegaApiException(0, 'MEGA 노드 목록 응답이 올바르지 않습니다');
    }
    return files.whereType<Map<String, dynamic>>().toList();
  }

  /// 파일 다운로드 URL(`g`, `g:1`).
  ///
  /// 계정 모드는 `n`(비공개 노드), 공개 링크는 `p`(공개 노드)로 핸들을 준다
  /// (SDK `CommandGetFile`: `arg(p ? "n" : "p", ...)`).
  /// 폴더 링크는 [linkHandle] 쿼리도 함께 보낸다.
  Future<String> getDownloadUrl({
    String? sessionId,
    required String handle,
    String? linkHandle,
    bool publicHandle = false,
  }) async {
    final Map<String, dynamic> res = await _request(
      <Map<String, dynamic>>[
        <String, dynamic>{
          'a': 'g',
          'g': 1,
          if (publicHandle) 'p': handle else 'n': handle,
          'ssl': 2,
        },
      ],
      sid: sessionId,
      linkHandle: linkHandle,
    );
    final Object? url = res['g'];
    if (url is! String || url.isEmpty) {
      throw const MegaApiException(0, 'MEGA가 다운로드 주소를 주지 않았습니다');
    }
    return url;
  }

  /// 파일 링크(단일 파일) 정보: `g` 응답 그대로(`g` URL, `s` 크기,
  /// `at` 암호화 속성, `fa` 썸네일 속성 문자열).
  ///
  /// 공개 링크는 세션 없이 `p` 핸들로 조회한다(mega.py의
  /// `{'a':'g','p':file_handle,'ssm':1}`와 같은 형태, `ssm`은 생략 가능).
  Future<Map<String, dynamic>> getFileLinkInfo(
    String handle, {
    String? linkHandle,
  }) async {
    return _request(
      <Map<String, dynamic>>[
        <String, dynamic>{'a': 'g', 'g': 1, 'p': handle, 'ssl': 2, 'ssm': 1},
      ],
      linkHandle: linkHandle,
    );
  }

  /// 파일 속성(썸네일) 업로드 서버 URL(`ufa`).
  ///
  /// MEGA의 썸네일은 노드 본문이 아니라 파일 속성(`fa`)이라서 `g`가 아니라
  /// `ufa`로 업로드 URL을 받고, 그 URL에 속성 핸들(8바이트)을 POST해 받는다.
  /// (SDK `CommandGetFA` / `FileAttributeFetchChannel`)
  ///
  /// 링크 모드에서는 폴더 링크 컨텍스트([linkHandle])나 단일 파일의 공개
  /// 핸들([publicFileHandle])을 함께 보낸다. 이 조합은 SDK 소스에서 직접
  /// 확인하지 못해 실패하면 null로 처리한다(썸네일은 선택 기능).
  Future<String> getFileAttributeUrl({
    String? sessionId,
    required String attrHandle,
    String? linkHandle,
    String? publicFileHandle,
  }) async {
    final Map<String, dynamic> res = await _request(
      <Map<String, dynamic>>[
        <String, dynamic>{
          'a': 'ufa',
          'fah': attrHandle,
          'ssl': 2,
          'r': 1,
          'v': 3,
          if (publicFileHandle != null && publicFileHandle.isNotEmpty)
            'p': publicFileHandle,
        },
      ],
      sid: sessionId,
      linkHandle: linkHandle,
    );
    final Object? url = res['p'];
    if (url is! String || url.isEmpty) {
      throw const MegaApiException(0, 'MEGA가 썸네일 주소를 주지 않았습니다');
    }
    return url;
  }

  /// [getFileAttributeUrl]이 준 URL에 속성 핸들을 POST해 원본(암호문)을 받는다.
  Future<Uint8List> fetchFileAttribute(
    String url,
    String attrHandle,
  ) async {
    final Uint8List body = megaBase64Decode(attrHandle);
    final http.Response response;
    try {
      response = await _http.post(
        Uri.parse(url),
        headers: const <String, String>{
          'Content-Type': 'application/octet-stream',
        },
        body: body,
      );
    } catch (e) {
      throw MegaApiException(0, 'MEGA 썸네일 서버에 연결하지 못했습니다: $e');
    }
    if (response.statusCode != 200) {
      throw MegaApiException(
        0,
        'MEGA 썸네일 요청이 실패했습니다 (HTTP ${response.statusCode})',
      );
    }
    return response.bodyBytes;
  }

  /// 본문 GET(전체 또는 Range). 스트림을 그대로 돌려준다.
  Future<http.StreamedResponse> getStream(
    String url, {
    String? range,
  }) async {
    final http.Request request = http.Request('GET', Uri.parse(url));
    if (range != null) request.headers['Range'] = range;
    try {
      return await _http.send(request);
    } catch (e) {
      throw MegaApiException(0, 'MEGA 다운로드 서버에 연결하지 못했습니다: $e');
    }
  }
}
