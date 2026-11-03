import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:laf_gallery/data/mega_api.dart';
import 'package:laf_gallery/data/mega_client.dart';
import 'package:laf_gallery/data/mega_crypto.dart';
import 'package:laf_gallery/data/remote_client.dart';

class _MemoryStore implements MegaSessionStore {
  MegaSession? session;
  int clears = 0;

  @override
  Future<MegaSession?> load(String email) async {
    final MegaSession? s = session;
    if (s == null) return null;
    return s.email.toLowerCase() == email.trim().toLowerCase() ? s : null;
  }

  @override
  Future<void> save(MegaSession value) async => session = value;

  @override
  Future<void> clear() async {
    session = null;
    clears++;
  }
}

class _FakeMega {
  final List<Uri> uris = <Uri>[];
  final List<String> bodies = <String>[];
  Uint8List downloadData = Uint8List(0);
  Uint8List? attrPayload;
  bool attrFails = false;
  late String Function() apiJson;

  Future<http.StreamedResponse> handle(
    http.BaseRequest request,
    Uint8List bodyBytes,
  ) async {
    final Uri uri = request.url;
    uris.add(uri);
    bodies.add(utf8.decode(bodyBytes, allowMalformed: true));
    if (uri.host == 'dl.test') {
      final String? range = request.headers['range'];
      if (range != null) {
        final RegExpMatch? m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
        if (m == null) {
          return http.StreamedResponse(const Stream<List<int>>.empty(), 416);
        }
        final int start = int.parse(m.group(1)!);
        final int end = int.parse(m.group(2)!);
        return http.StreamedResponse(
          Stream<List<int>>.value(
            downloadData.sublist(
              start.clamp(0, downloadData.length),
              (end + 1).clamp(0, downloadData.length),
            ),
          ),
          206,
        );
      }
      return http.StreamedResponse(
        Stream<List<int>>.value(downloadData),
        200,
      );
    }
    if (uri.host == 'attr.test') {
      if (attrFails || attrPayload == null) {
        return http.StreamedResponse(const Stream<List<int>>.empty(), 500);
      }
      return http.StreamedResponse(
        Stream<List<int>>.value(attrPayload!),
        200,
      );
    }
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(apiJson())),
      200,
    );
  }

  Map<String, dynamic> lastRequest() =>
      (jsonDecode(bodies.last) as List).first as Map<String, dynamic>;
}

class _FakeHttp extends http.BaseClient {
  _FakeHttp(this.fake);
  final _FakeMega fake;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final Uint8List body = await request.finalize().toBytes();
    return fake.handle(request, body);
  }
}

Uint8List _hex(String s) {
  final Uint8List out = Uint8List(s.length ~/ 2);
  for (int i = 0; i < out.length; i++) {
    out[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

Uint8List _attrPlain(String name) {
  final List<int> text = utf8.encode('MEGA{"n":"$name"}');
  final int pad = (16 - text.length % 16) % 16;
  return Uint8List.fromList(<int>[...text, ...List<int>.filled(pad, 0)]);
}

String _attr(Uint8List key, String name) =>
    megaBase64Encode(megaAesCbcEncrypt(key, _attrPlain(name)));

String _ecbKey(Uint8List master, Uint8List key) =>
    megaBase64Encode(megaAesEcbEncrypt(master, key));

Uint8List _packed(Uint8List aes, Uint8List nonce, Uint8List mac) {
  final Uint8List tail = Uint8List.fromList(<int>[...nonce, ...mac]);
  final Uint8List out = Uint8List(32);
  for (int i = 0; i < 16; i++) {
    out[i] = aes[i] ^ tail[i];
  }
  out.setRange(16, 32, tail);
  return out;
}

Map<String, dynamic> _node({
  required String h,
  required String a,
  required int t,
  String? p,
  int s = 0,
  String? k,
  String? fa,
}) {
  final Map<String, dynamic> out = <String, dynamic>{
    'h': h,
    'p': p ?? h,
    't': t,
    's': s,
    'k': k,
    'a': a,
  };
  if (fa != null) out['fa'] = fa;
  return out;
}

Uint8List _attrResponse(String handle, Uint8List thumb, Uint8List key) {
  final Uint8List cipherThumb = megaAesCbcEncrypt(
    key,
    Uint8List.fromList(<int>[...thumb, ...List<int>.filled(8, 0)]),
  );
  final Uint8List handleBytes = megaBase64Decode(handle);
  final Uint8List out = Uint8List(12 + cipherThumb.length);
  out.setRange(0, 8, handleBytes);
  ByteData.sublistView(out, 8, 12)
      .setUint32(0, cipherThumb.length, Endian.little);
  out.setRange(12, out.length, cipherThumb);
  return out;
}

void main() {
  final Uint8List masterKey = _hex('00112233445566778899aabbccddeeff');
  final Uint8List plain = Uint8List.fromList(
    List<int>.generate(100, (int i) => (i * 3 + 1) & 0xff),
  );
  final String thumbHandle = megaBase64Encode(List<int>.generate(8, (i) => i));

  test('계정 모드: 목록 정렬/다운로드/부분읽기/썸네일', () async {
    final Uint8List rootKey = _hex('11111111111111111111111111111111');
    final Uint8List subKey = _hex('22222222222222222222222222222222');
    final Uint8List fileAes = _hex('33333333333333333333333333333333');
    final Uint8List fileNonce = _hex('4444444444444444');
    final MegaFileMac mac = MegaFileMac(fileAes, fileNonce)..add(plain);
    final Uint8List fileMac = mac.finish();
    final Uint8List cipher = megaAesCtr(fileAes, fileNonce, plain, offset: 0);

    final List<Map<String, dynamic>> nodes = <Map<String, dynamic>>[
      <String, dynamic>{
        'h': 'ROOTAAAA',
        'p': 'ROOTAAAA',
        't': 2,
        'k': _ecbKey(masterKey, rootKey),
        'a': _attr(rootKey, 'Root'),
        's': 0,
      },
      _node(
        h: 'SUBFAAAA',
        a: _attr(subKey, 'Kids'),
        t: 1,
        p: 'ROOTAAAA',
        k: _ecbKey(masterKey, subKey),
      ),
      _node(
        h: 'FILEAAAA',
        a: _attr(fileAes, 'zeta.txt'),
        t: 0,
        p: 'ROOTAAAA',
        s: plain.length,
        k: _ecbKey(masterKey, _packed(fileAes, fileNonce, fileMac)),
        fa: '0*$thumbHandle',
      ),
      _node(
        h: 'FILECCCC',
        a: _attr(_hex('55555555555555555555555555555555'), 'beta.txt'),
        t: 0,
        p: 'ROOTAAAA',
        s: 1,
        k: _ecbKey(
          masterKey,
          _packed(
            _hex('55555555555555555555555555555555'),
            _hex('6666666666666666'),
            Uint8List(8),
          ),
        ),
      ),
      _node(
        h: 'FILEBBBB',
        a: _attr(_hex('77777777777777777777777777777777'), 'Alpha.bin'),
        t: 0,
        p: 'SUBFAAAA',
        s: 1,
        k: _ecbKey(
          masterKey,
          _packed(
            _hex('77777777777777777777777777777777'),
            _hex('8888888888888888'),
            Uint8List(8),
          ),
        ),
      ),
    ];

    final Uint8List thumbPlain = Uint8List.fromList(utf8.encode('JPEGDATA'));
    final _FakeMega fake = _FakeMega();
    fake.downloadData = cipher;
    fake.attrPayload =
        _attrResponse(thumbHandle, thumbPlain, fileAes);
    fake.apiJson = () {
      final Map<String, dynamic> req = fake.lastRequest();
      if (req['a'] == 'f') {
        return jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'f': nodes},
        ]);
      }
      if (req['a'] == 'g') {
        return jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'g': 'https://dl.test/file', 's': plain.length},
        ]);
      }
      if (req['a'] == 'ufa') {
        return jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'p': 'https://attr.test/u'},
        ]);
      }
      return '[-9]';
    };

    final _MemoryStore store = _MemoryStore()
      ..session = MegaSession(
        sessionId: 'SID',
        masterKey: masterKey,
        email: 'me@example.com',
      );
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);
    final MegaRemoteClient client = MegaRemoteClient(
      email: 'me@example.com',
      password: 'pw',
      api: api,
      sessionStore: store,
    );
    await client.connect();
    expect(client.rootPath, 'ROOTAAAA');

    final List<RemoteEntry> rootEntries = await client.list(client.rootPath);
    expect(
      rootEntries.map((RemoteEntry e) => e.name).toList(),
      <String>['Kids', 'beta.txt', 'zeta.txt'],
    );
    final List<RemoteEntry> subEntries = await client.list('SUBFAAAA');
    expect(subEntries.single.name, 'Alpha.bin');

    final String local = await client.download('FILEAAAA', 'x.bin');
    expect(File(local).readAsBytesSync(), plain);

    final Uint8List? part = await client.readRange('FILEAAAA', 37, 20);
    expect(part, plain.sublist(37, 57));

    expect(await client.thumbnail('FILEAAAA'), thumbPlain);
    fake.attrFails = true;
    expect(await client.thumbnail('FILEAAAA'), isNull);

    await client.dispose();
    expect(store.clears, 0);
  });

  test('폴더 링크 모드: 세션 없이 목록/다운로드(p 핸들)', () async {
    final Uint8List linkKey = _hex('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    final Uint8List childFolderKey = _hex('bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb');
    final Uint8List fileAes = _hex('cccccccccccccccccccccccccccccccc');
    final Uint8List fileNonce = _hex('dddddddddddddddd');
    final MegaFileMac mac = MegaFileMac(fileAes, fileNonce)..add(plain);
    final Uint8List fileMac = mac.finish();
    final String link =
        'https://mega.nz/folder/LROOTAAA#${megaBase64Encode(linkKey)}';

    final List<Map<String, dynamic>> nodes = <Map<String, dynamic>>[
      <String, dynamic>{
        'h': 'LROOTAAA',
        'p': 'LROOTAAA',
        't': 1,
        'k': _ecbKey(linkKey, linkKey),
        'a': _attr(linkKey, 'Shared'),
        's': 0,
      },
      _node(
        h: 'LSUBAAAA',
        a: _attr(childFolderKey, 'Sub'),
        t: 1,
        p: 'LROOTAAA',
        k: _ecbKey(linkKey, childFolderKey),
      ),
      _node(
        h: 'LFILEAAA',
        a: _attr(fileAes, 'inside.txt'),
        t: 0,
        p: 'LROOTAAA',
        s: plain.length,
        k: _ecbKey(linkKey, _packed(fileAes, fileNonce, fileMac)),
      ),
    ];

    final _FakeMega fake = _FakeMega();
    fake.downloadData = megaAesCtr(fileAes, fileNonce, plain, offset: 0);
    fake.apiJson = () {
      final Map<String, dynamic> req = fake.lastRequest();
      if (req['a'] == 'f') {
        return jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'f': nodes},
        ]);
      }
      if (req['a'] == 'g') {
        return jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'g': 'https://dl.test/link', 's': plain.length},
        ]);
      }
      return '[-9]';
    };

    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);
    final MegaRemoteClient client = MegaRemoteClient(link: link, api: api);
    await client.connect();
    expect(client.rootPath, 'LROOTAAA');
    expect(
      (await client.list(client.rootPath))
          .map((RemoteEntry e) => e.name)
          .toList(),
      <String>['Sub', 'inside.txt'],
    );

    for (final Uri uri in fake.uris) {
      expect(uri.queryParameters.containsKey('sid'), isFalse);
    }
    expect(fake.uris.first.queryParameters['n'], 'LROOTAAA');

    final String local = await client.download('LFILEAAA', 'in.bin');
    expect(File(local).readAsBytesSync(), plain);
    expect(
      fake.bodies.any((String b) => b.contains('"p":"LFILEAAA"')),
      isTrue,
    );
    await client.dispose();
  });

  test('단일 파일 링크: 1개짜리 가상 폴더로 열린다', () async {
    final Uint8List fileAes = _hex('eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee');
    final Uint8List fileNonce = _hex('ffffffffffffffff');
    final MegaFileMac mac = MegaFileMac(fileAes, fileNonce)..add(plain);
    final Uint8List fileMac = mac.finish();
    final Uint8List key32 = _packed(fileAes, fileNonce, fileMac);
    final String link =
        'https://mega.nz/file/FILEZZZZ#${megaBase64Encode(key32)}';

    final _FakeMega fake = _FakeMega();
    fake.downloadData = megaAesCtr(fileAes, fileNonce, plain, offset: 0);
    fake.apiJson = () {
      final Map<String, dynamic> req = fake.lastRequest();
      if (req['a'] == 'g' && req['p'] == 'FILEZZZZ') {
        return jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'g': 'https://dl.test/link',
            's': plain.length,
            'at': _attr(fileAes, 'linked.txt'),
          },
        ]);
      }
      return '[-9]';
    };

    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);
    final MegaRemoteClient client = MegaRemoteClient(link: link, api: api);
    await client.connect();
    expect(client.rootPath, MegaRemoteClient.fileLinkRootPath);

    final List<RemoteEntry> entries = await client.list(client.rootPath);
    expect(entries.length, 1);
    expect(entries.single.name, 'linked.txt');
    expect(entries.single.isDir, isFalse);
    expect(entries.single.path, 'FILEZZZZ');

    final String local = await client.download('FILEZZZZ', 'l.bin');
    expect(File(local).readAsBytesSync(), plain);
    expect(await client.readRange('FILEZZZZ', 10, 5), plain.sublist(10, 15));
    await client.dispose();
  });

  test('파일 링크가 없으면(-9) 계정 오류가 아니라 유효하지 않은 링크로 안내한다', () async {
    final String link =
        'https://mega.nz/file/FILEZZZZ#${megaBase64Encode(Uint8List(32))}';
    final _FakeMega fake = _FakeMega()..apiJson = () => '[-9]';
    final MegaApi api =
        MegaApi(client: _FakeHttp(fake), retryDelay: Duration.zero);
    final MegaRemoteClient client = MegaRemoteClient(link: link, api: api);

    await expectLater(
      client.connect(),
      throwsA(
        isA<MegaApiException>()
            .having((MegaApiException e) => e.code, 'code', -9)
            .having(
              (MegaApiException e) => e.message,
              'message',
              contains('유효하지 않은 링크'),
            ),
      ),
    );
    await client.dispose();
  });
}
