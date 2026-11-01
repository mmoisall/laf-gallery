import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:laf_gallery/data/mega_api.dart';
import 'package:laf_gallery/data/mega_crypto.dart';

// --- 고정 로그인 픽스처(테스트 전용; 실제 계정 아님) -----------------------
// 비밀번호 hunter2, salt 0908070605040302, PBKDF2 결과는 아래 derivedHex.
const String _saltB64 = 'CQgHBgUEAwI';
const String _password = 'hunter2';
const String _derivedHex =
    '3b2b2b3a8e456863a095c81bf98c15520e784c4505775e0b50deaa7329f9e3d4';
const String _masterKeyHex = '00112233445566778899aabbccddeeff';
const String _k = 'd9QTJkcORPoGFo-oLwP5JA';
const String _csid =
    'WlsP5FElBJj6BYPZCtUnemP4KgUXPsL12JXtGLENmouHem1tOgS46WskrT_9W7yvWxsM'
    'CkIE5U_1R9XDURJf_mewZbpykHIienqNjW-voy6d0Nug7M-p0WzaR375yOYFzC2tQEB7'
    'PubRE3lHoGV_8Lp8nsG18uchkVHE1psKW4aimDoBmVoaqRQwmroJfBlfNUIYeGOEV2F2'
    '8SdxqseAYt93OxWpHTgoOLc2MWKR2vZS-HJnbfCun2NFIan945rBi4Dj_r8w5mA7J1I5'
    'FlmF5yjkgjNQ6vfHjkfaZJZrnMrWCjwBvY8H_YlLTp1NoH2Wb1zzDtgW7ryZ8qJBqhzN'
    'NQ';
const String _privk =
    'vXBBG0oBsNkkKe_DcfLgMpEbkJIFG_b9SI2dhkTctEuSkye7UUbJZPUx3XDOln2z8-b'
    'wgT-TlsQfbzjtB68QMX0G-QZiJW59bzFZ4JX2d26nWI4pknDP3TxYUAA2yU0P03qGIS_'
    'DEzICjFSuteEwsxqKJH4Hp7uy9FFbB6XTCgJF8gz_1jFmaADAlhSk3mPLyR1M2JO4Q4-'
    'i9-LjksaPezhcuperxqb3PXBhRnzrFnXh-t-TPdAJlxp2rPf9vM4rO7nPTrJoawXWDl'
    'irqwQKj_hpXruUcG1CBqbx1GcjRkgw0dY3pD4nrd3Wisj69p4nbrYSzog2FcqaY5_hA'
    'RO2jOaP2XGFWmGUYlbZuL-ZrozBCvBAN8sXL983OBqOfnocWKRrPYMLX0MvldkRWsGb'
    'BNx01nfSyy0RuMHhB3s0QcRAFYJzVSZEoryQFDVDOlngy8pR6IfwdylFuTpjCW5zUM7'
    'YFKB8h07lg2OjsiPnELYqwdWgyd2jFGgGQVxcGbcAHGc9cQoTK4JCcB3HhvhFiQClqS'
    'PP9N6dbwem5rgm23cBYXjt1-O1ATWU0597kD1fv1Ak0ED8MijMXbptWqsVEfsrRbHdT'
    'Lc2tfzAwjx41yQQGJlDnZwrfnyBhldHDIxzAv2AOjH35yg5VbeHs5D5q7ZfjJx0s8p1'
    'VdPWgvtpP_8B7F5J7nk3MKqVk8y-AQMbkw__7erf02gOW6o_15B1T6nXVgWdva0rYKxv'
    '2e2qc7rMEqA0bzFyvrZ9qDD2zJemOzNOtzV3_Ca-8BUEmTiSuVnCr47qvsKeg6aIoc5'
    'tg3OfQlN2Xx6rPwmEMjLQtnLLx9ZeVMpLebXmyp9AkrmrXwgOjfIpFIY9bijrV2ilsUM';
const String _expectedSessionId =
    'QEFCQ0RFRkdISUpLTE1OT0FBRUNBd1FGQmdjAAAAAAAAAAAAAAAAAAAAAA';

class _FakeApi {
  final List<Uri> uris = <Uri>[];
  final List<String> bodies = <String>[];
  final List<Uint8List> rawBodies = <Uint8List>[];
  late Future<http.StreamedResponse> Function(Uri uri, String body) handler;

  Future<http.StreamedResponse> handle(
    http.BaseRequest request,
    Uint8List bytes,
  ) {
    uris.add(request.url);
    final String body = utf8.decode(bytes, allowMalformed: true);
    bodies.add(body);
    rawBodies.add(bytes);
    return handler(request.url, body);
  }
}

class _FakeHttp extends http.BaseClient {
  _FakeHttp(this.fake);

  final _FakeApi fake;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final Uint8List body = await request.finalize().toBytes();
    return fake.handle(request, body);
  }
}

http.StreamedResponse _json(String text, {int status = 200}) =>
    http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(text)),
      status,
    );

String _loginJson() => jsonEncode(<Map<String, dynamic>>[
      <String, dynamic>{
        'k': _k,
        'u': 'AAECAwQFBgc',
        'privk': _privk,
        'csid': _csid,
      },
    ]);

Map<String, dynamic> _firstBody(String body) =>
    (jsonDecode(body) as List).first as Map<String, dynamic>;

void main() {
  test('로그인: PBKDF2 → uh, RSA csid 복호, 세션/마스터키', () async {
    final _FakeApi fake = _FakeApi();
    fake.handler = (Uri uri, String body) {
      final Map<String, dynamic> req = _firstBody(body);
      if (req['a'] == 'us0') {
        return Future<http.StreamedResponse>.value(
          _json(jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{'v': 2, 's': _saltB64},
          ])),
        );
      }
      return Future<http.StreamedResponse>.value(_json(_loginJson()));
    };
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);
    final MegaLoginResult result =
        await api.login(email: 'me@example.com', password: _password);

    expect(result.sessionId, _expectedSessionId);
    expect(
      megaBase64Encode(result.masterKey),
      megaBase64Encode(_hexBytes(_masterKeyHex)),
    );
    final Map<String, dynamic> us = _firstBody(fake.bodies.last);
    expect(us['a'], 'us');
    expect(
      us['uh'],
      megaBase64Encode(_hexBytes(_derivedHex).sublist(16)),
    );
    expect(us.containsKey('mfa'), isFalse);
    expect(fake.uris.first.queryParameters.containsKey('sid'), isFalse);
    expect(api.httpClient, isA<_FakeHttp>());
  });

  test('2단계 인증 -26 → 콜백 코드로 재시도', () async {
    final _FakeApi fake = _FakeApi();
    int usCalls = 0;
    fake.handler = (Uri uri, String body) {
      final Map<String, dynamic> req = _firstBody(body);
      if (req['a'] == 'us0') {
        return Future<http.StreamedResponse>.value(
          _json(jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{'v': 2, 's': _saltB64},
          ])),
        );
      }
      usCalls++;
      if (usCalls == 1) {
        return Future<http.StreamedResponse>.value(_json('[-26]'));
      }
      return Future<http.StreamedResponse>.value(_json(_loginJson()));
    };
    int prompts = 0;
    final MegaApi api = MegaApi(
      client: _FakeHttp(fake),
      retryDelay: Duration.zero,
      mfaPrompt: () async {
        prompts++;
        return '123456';
      },
    );
    final MegaLoginResult result =
        await api.login(email: 'me@example.com', password: _password);
    expect(result.sessionId, _expectedSessionId);
    expect(prompts, 1);
    expect(_firstBody(fake.bodies.last)['mfa'], '123456');
  });

  test('EAGAIN(-3)은 재시도한다', () async {
    final _FakeApi fake = _FakeApi();
    int preloginCalls = 0;
    fake.handler = (Uri uri, String body) {
      final Map<String, dynamic> req = _firstBody(body);
      if (req['a'] == 'us0') {
        preloginCalls++;
        if (preloginCalls == 1) {
          return Future<http.StreamedResponse>.value(_json('[-3]'));
        }
        return Future<http.StreamedResponse>.value(
          _json(jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{'v': 2, 's': _saltB64},
          ])),
        );
      }
      return Future<http.StreamedResponse>.value(_json(_loginJson()));
    };
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);
    final MegaLoginResult result =
        await api.login(email: 'me@example.com', password: _password);
    expect(result.sessionId, _expectedSessionId);
    expect(preloginCalls, 2);
  });

  test('비밀번호 오류(-9)는 한국어 메시지', () async {
    final _FakeApi fake = _FakeApi();
    fake.handler = (Uri uri, String body) {
      final Map<String, dynamic> req = _firstBody(body);
      if (req['a'] == 'us0') {
        return Future<http.StreamedResponse>.value(
          _json(jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{'v': 2, 's': _saltB64},
          ])),
        );
      }
      return Future<http.StreamedResponse>.value(_json('[-9]'));
    };
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);
    await expectLater(
      api.login(email: 'me@example.com', password: 'wrong'),
      throwsA(
        isA<MegaApiException>()
            .having((MegaApiException e) => e.code, 'code', -9)
            .having((MegaApiException e) => e.message, 'message',
                contains('비밀번호')),
      ),
    );
  });

  test('fetchNodes/getDownloadUrl/ufa 요청 형식', () async {
    final _FakeApi fake = _FakeApi();
    fake.handler = (Uri uri, String body) {
      final Map<String, dynamic> req = _firstBody(body);
      switch (req['a']) {
        case 'f':
          return Future<http.StreamedResponse>.value(
            _json(jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'f': <Map<String, dynamic>>[
                  <String, dynamic>{'h': 'H1', 't': 2},
                ],
              },
            ])),
          );
        case 'g':
          return Future<http.StreamedResponse>.value(
            _json(jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{'g': 'https://dl/x', 's': 12},
            ])),
          );
        case 'ufa':
          return Future<http.StreamedResponse>.value(
            _json(jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{'p': 'https://attr/x'},
            ])),
          );
      }
      return Future<http.StreamedResponse>.value(_json('[-9]'));
    };
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);

    final List<Map<String, dynamic>> nodes = await api.fetchNodes('SID');
    expect(nodes.single['h'], 'H1');
    expect(fake.uris.last.queryParameters['sid'], 'SID');
    expect(_firstBody(fake.bodies.last)['ca'], 1);

    final String url =
        await api.getDownloadUrl(sessionId: 'SID', handle: 'NODE1');
    expect(url, 'https://dl/x');
    final Map<String, dynamic> g = _firstBody(fake.bodies.last);
    expect(g['n'], 'NODE1');
    expect(g['g'], 1);

    final String attr = await api.getFileAttributeUrl(
      sessionId: 'SID',
      attrHandle: 'ATTR1',
    );
    expect(attr, 'https://attr/x');
    final Map<String, dynamic> ufa = _firstBody(fake.bodies.last);
    expect(ufa['fah'], 'ATTR1');
    expect(ufa['v'], 3);
  });

  test('폴더 링크: 세션 없이 n 쿼리, 공개 핸들(p) 다운로드', () async {
    final _FakeApi fake = _FakeApi();
    fake.handler = (Uri uri, String body) {
      final Map<String, dynamic> req = _firstBody(body);
      if (req['a'] == 'f') {
        return Future<http.StreamedResponse>.value(
          _json(jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'f': <Map<String, dynamic>>[
                <String, dynamic>{'h': 'ROOT'},
              ],
            },
          ])),
        );
      }
      return Future<http.StreamedResponse>.value(
        _json(jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'g': 'https://dl/folder'},
        ])),
      );
    };
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);

    await api.fetchNodes(null, linkHandle: 'FOLDERID');
    expect(fake.uris.last.queryParameters['n'], 'FOLDERID');
    expect(fake.uris.last.queryParameters.containsKey('sid'), isFalse);
    expect(_firstBody(fake.bodies.last)['ca'], 1);

    await api.getDownloadUrl(
      handle: 'NODE1',
      linkHandle: 'FOLDERID',
      publicHandle: true,
    );
    final Map<String, dynamic> g = _firstBody(fake.bodies.last);
    expect(g['p'], 'NODE1');
    expect(g.containsKey('n'), isFalse);
  });

  test('단일 파일 링크 정보(g/p)와 속성 POST', () async {
    final _FakeApi fake = _FakeApi();
    final Uint8List attrHandle =
        Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6, 7, 8]);
    final String attrB64 = megaBase64Encode(attrHandle);
    final Uint8List cipher = Uint8List.fromList(<int>[9, 9, 9, 9]);
    fake.handler = (Uri uri, String body) {
      if (uri.host == 'attr.example') {
        final Uint8List payload = Uint8List(12 + cipher.length);
        payload.setRange(0, 8, attrHandle);
        ByteData.sublistView(payload, 8, 12).setUint32(
          0,
          cipher.length,
          Endian.little,
        );
        payload.setRange(12, payload.length, cipher);
        return Future<http.StreamedResponse>.value(
          http.StreamedResponse(Stream<List<int>>.value(payload), 200),
        );
      }
      return Future<http.StreamedResponse>.value(
        _json(jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'g': 'https://dl/file', 's': 3},
        ])),
      );
    };
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);

    final Map<String, dynamic> info = await api.getFileLinkInfo('FILEID');
    expect(info['g'], 'https://dl/file');
    final Map<String, dynamic> g = _firstBody(fake.bodies.last);
    expect(g['p'], 'FILEID');
    expect(g['ssm'], 1);

    final Uint8List raw =
        await api.fetchFileAttribute('https://attr.example/x', attrB64);
    expect(fake.rawBodies.last, attrHandle);
    expect(raw.sublist(0, 8), attrHandle);
    expect(raw.sublist(12), cipher);
  });

  test('세션 만료(-15)는 코드 그대로 전달', () async {
    final _FakeApi fake = _FakeApi();
    fake.handler = (Uri uri, String body) =>
        Future<http.StreamedResponse>.value(_json('[-15]'));
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);
    await expectLater(
      api.fetchNodes('SID'),
      throwsA(
        isA<MegaApiException>()
            .having((MegaApiException e) => e.code, 'code', -15),
      ),
    );
  });
}

Uint8List _hexBytes(String hex) {
  final Uint8List out = Uint8List(hex.length ~/ 2);
  for (int i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}
