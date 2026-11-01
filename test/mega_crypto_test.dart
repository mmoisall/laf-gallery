import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/mega_crypto.dart';

Uint8List _hex(String s) {
  final Uint8List out = Uint8List(s.length ~/ 2);
  for (int i = 0; i < out.length; i++) {
    out[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _toHex(List<int> b) =>
    b.map((int v) => v.toRadixString(16).padLeft(2, '0')).join();

/// 300KiB 테스트 데이터(여러 청크 경계를 넘는다).
Uint8List _bigData(int size) {
  final Uint8List data = Uint8List(size);
  for (int i = 0; i < size; i++) {
    data[i] = (i * 7 + 3) & 0xff;
  }
  return data;
}

void main() {
  final Uint8List key = Uint8List.fromList(<int>[
    0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
    0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f,
  ]);
  final Uint8List nonce8 = _hex('a1a2a3a4a5a6a7a8');

  group('PBKDF2-HMAC-SHA512', () {
    test('문서 벡터: password/000102..07 → 32바이트', () {
      final Uint8List salt = Uint8List.fromList(<int>[0, 1, 2, 3, 4, 5, 6, 7]);
      final Uint8List out = megaPasswordKey('password', salt);
      expect(
        _toHex(out),
        'f3b35b84f4dc06ba967aec6a8afb2d1eccd2d759f917e5036f746d03554ce6c1',
      );
    });

    test('같은 입력은 같은 출력(결정적)', () {
      final Uint8List salt = Uint8List.fromList(<int>[0, 1, 2, 3, 4, 5, 6, 7]);
      expect(
        _toHex(megaPasswordKey('password', salt)),
        _toHex(megaPasswordKey('password', salt)),
      );
    });
  });

  group('AES', () {
    test('ECB 복호/암호 왕복 + 고정 벡터', () {
      final Uint8List plain = Uint8List.fromList(utf8.encode('MEGA test block!'));
      final Uint8List cipher = megaAesEcbEncrypt(key, plain);
      expect(_toHex(cipher), '7b0f6b4b3562636953b16987c47c8907');
      expect(_toHex(megaAesEcbDecrypt(key, cipher)), _toHex(plain));
    });

    test('CBC(IV=0) 속성 복호', () {
      final Uint8List cipher =
          _hex('3d729a291397fb729f84245a7b5cddeaaa7c64e508820882896198a7f2d1fc31');
      final Map<String, dynamic> attrs =
          megaDecryptAttributes(key, megaBase64Encode(cipher));
      expect(attrs['n'], 'hello.txt');
    });

    test('CTR: offset 0 고정 벡터', () {
      final Uint8List plain = Uint8List.fromList(
        List<int>.generate(48, (int i) => i),
      );
      final Uint8List cipher =
          megaAesCtr(key, nonce8, plain, offset: 0);
      expect(
        _toHex(cipher),
        '3091b9b50aefe06e703da9b060db92a039c4f96b757f4964be04df8b6a2d3edc'
        'a257c15c22104c7e91b0e7b79bf74765',
      );
      expect(_toHex(megaAesCtr(key, nonce8, cipher, offset: 0)), _toHex(plain));
    });

    test('CTR: 임의 offset(37)에서 시작', () {
      final Uint8List plain = Uint8List.fromList(
        List<int>.generate(48, (int i) => i),
      );
      final Uint8List full = megaAesCtr(key, nonce8, plain, offset: 0);
      final Uint8List part = Uint8List.fromList(full.sublist(37));
      final Uint8List out = megaAesCtr(key, nonce8, part, offset: 37);
      expect(out, plain.sublist(37));
    });
  });

  group('파일 키/청크 MAC', () {
    test('패킹된 32바이트 키 풀기', () {
      final Uint8List aes = Uint8List.fromList(
        List<int>.generate(16, (int i) => 0x10 + i),
      );
      final Uint8List nonce = Uint8List.fromList(
        List<int>.generate(8, (int i) => 0x20 + i),
      );
      final Uint8List mac = Uint8List.fromList(
        List<int>.generate(8, (int i) => 0x30 + i),
      );
      final Uint8List packed = Uint8List(32);
      final Uint8List tail = Uint8List.fromList(<int>[...nonce, ...mac]);
      for (int i = 0; i < 16; i++) {
        packed[i] = aes[i] ^ tail[i];
      }
      packed.setRange(16, 32, tail);
      final MegaFileKey unpacked = MegaFileKey.fromPacked(packed);
      expect(unpacked.aesKey, aes);
      expect(unpacked.nonce, nonce);
      expect(unpacked.metaMac, mac);
    });

    test('MAC 고정 벡터(100바이트/128KiB/300KiB/빈 파일)', () {
      final Uint8List big = _bigData(300 * 1024);
      Uint8List mac(Uint8List data) {
        final MegaFileMac m = MegaFileMac(key, nonce8);
        m.add(data);
        return m.finish();
      }

      expect(_toHex(mac(big.sublist(0, 100))), 'cd58d5eca5cfa9b4');
      expect(_toHex(mac(big.sublist(0, 131072))), '7d5b77dc0187ad0d');
      expect(_toHex(mac(big)), '3fc22e62e251d965');
      expect(_toHex(mac(Uint8List(0))), '0000000000000000');
    });

    test('조각을 나눠 넣어도 같은 MAC', () {
      final Uint8List big = _bigData(300 * 1024);
      final MegaFileMac whole = MegaFileMac(key, nonce8)..add(big);
      final MegaFileMac split = MegaFileMac(key, nonce8);
      for (int i = 0; i < big.length; i += 7777) {
        split.add(big.sublist(i, i + 7777 > big.length ? big.length : i + 7777));
      }
      expect(split.finish(), whole.finish());
    });
  });

  test('base64url 인코드/디코드(패딩 없음)', () {
    expect(megaBase64Encode(<int>[1, 2, 3]), 'AQID');
    expect(megaBase64Decode('AQID'), <int>[1, 2, 3]);
    expect(megaBase64Decode('-_8'), <int>[0xfb, 0xff]);
  });
}
