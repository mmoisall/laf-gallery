import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

// MEGA 암호 규격(공개 SDK `meganz/sdk`·megatools 구현을 근거로 함).
//
// - AES는 **128비트**(16바이트 키)만 쓴다. MEGA SDK의 `SymmCipher::KEYLENGTH`
//   는 16이다(`include/mega/crypto/cryptopp.h`).
// - 비밀번호 키는 PBKDF2-HMAC-SHA512(반복 100000, 32바이트)다. 앞 16바이트가
//   AES 키, 뒤 16바이트가 로그인 인증 키(`uh`)다
//   (`MegaClient::deriveKey`, `MegaClient::login2`).
// - 마스터 키는 로그인 응답 `k`(base64)를 위 16바이트 키로 **AES-ECB** 복호한
//   16바이트다(`CommandLogin::procresult`의 `key.ecb_decrypt(hash)`).
// - 노드 키는 마스터 키로 AES-ECB 복호한다. 폴더 키는 16바이트, 파일 키는
//   32바이트다(`FILENODEKEYLENGTH`). 파일 키 32바이트는 "패킹"돼 있어서
//   AES 키 = 앞 16 XOR 뒤 16, CTR nonce = 16..24, 파일 MAC = 24..32다
//   (`Transfer` 생성부의 `xorblock`/`MemAccess::get`).
// - 속성(`a`)은 노드 AES 키로 **AES-CBC(IV=0)** 복호한다
//   (`Node::decryptattr` → `cbc_decrypt(buf, len)`은 기본 IV가 0).
// - 파일 본문은 **AES-CTR**, 카운터 블록 = nonce(8바이트) + (byteOffset>>4)를
//   big-endian 8바이트로 쓴 값이다(`SymmCipher::ctr_crypt`).
// - 파일 MAC은 청크별 CBC-MAC(IV = nonce를 두 번 이어붙인 16바이트)을
//   XOR+AES-ECB로 접은 뒤 8바이트로 줄인 값이다(`chunkmac_map::macsmac`,
//   megatools `chunked_cbc_mac_finish8`). 청크 **크기**는 128K, 256K, …,
//   1M, 이후 1M이고, 경계는 그 크기를 누적한 위치다(128K, 384K, 768K, …)
//   (`ChunkedHash::chunkfloor/chunkceil`).
//
// 확인하지 못한 부분: 앱 키(`ak`) 없이도 API가 동작하는지는 서버 정책이라
// 코드로 확인할 수 없다. [MegaApi]에 주입 가능한 값으로 남겨 둔다.

/// AES 블록 크기.
const int megaAesBlockSize = 16;

/// 32비트 워드 단위를 쓰는 MEGA의 청크 최소 단위(128KiB).
const int megaChunkUnit = 131072;

/// base64url(패딩 없음)로 디코드한다.
///
/// MEGA API는 `-_`를 쓰고 `=`를 붙이지 않지만, 일부 필드는 표준 base64로
/// 오기도 해서 둘 다 받는다.
Uint8List megaBase64Decode(String input) {
  String s = input.trim();
  if (s.isEmpty) return Uint8List(0);
  s = s.replaceAll('-', '+').replaceAll('_', '/');
  final int rem = s.length % 4;
  if (rem == 2) {
    s += '==';
  } else if (rem == 3) {
    s += '=';
  } else if (rem == 1) {
    throw const FormatException('base64 길이가 올바르지 않습니다');
  }
  return base64Decode(s);
}

/// base64url(패딩 없음)로 인코드한다(MEGA의 `Base64::btoa`와 같은 형태).
String megaBase64Encode(List<int> bytes) => base64Url
    .encode(bytes)
    .replaceAll('=', '');

/// 암호용 난수 바이트.
Uint8List megaRandomBytes(int length) {
  final Random rng = Random.secure();
  final Uint8List out = Uint8List(length);
  for (int i = 0; i < length; i++) {
    out[i] = rng.nextInt(256);
  }
  return out;
}

/// PBKDF2-HMAC-SHA512(반복 100000)로 MEGA 비밀번호 키(32바이트)를 만든다.
///
/// [salt]는 prelogin(`us0`) 응답의 `s`(base64)를 디코드한 바이트다.
Uint8List megaPasswordKey(String password, Uint8List salt) {
  final PBKDF2KeyDerivator kdf = PBKDF2KeyDerivator(
    HMac(SHA512Digest(), 128),
  )..init(Pbkdf2Parameters(salt, 100000, 32));
  return kdf.process(Uint8List.fromList(utf8.encode(password)));
}

/// AES-ECB 복호(데이터 길이는 16의 배수여야 한다).
Uint8List megaAesEcbDecrypt(Uint8List key, Uint8List data) =>
    _ecb(key, data, false);

/// AES-ECB 암호(데이터 길이는 16의 배수여야 한다).
Uint8List megaAesEcbEncrypt(Uint8List key, Uint8List data) =>
    _ecb(key, data, true);

Uint8List _ecb(Uint8List key, Uint8List data, bool encrypt) {
  if (key.length != megaAesBlockSize) {
    throw ArgumentError('AES-128 키는 16바이트여야 합니다');
  }
  if (data.length % megaAesBlockSize != 0) {
    throw ArgumentError('ECB 입력은 16바이트의 배수여야 합니다');
  }
  final ECBBlockCipher ecb = ECBBlockCipher(AESEngine())
    ..init(encrypt, KeyParameter(key));
  final Uint8List out = Uint8List(data.length);
  for (int i = 0; i < data.length; i += megaAesBlockSize) {
    ecb.processBlock(data, i, out, i);
  }
  return out;
}

/// AES-CBC 복호(IV 기본값은 0, 데이터 길이는 16의 배수).
Uint8List megaAesCbcDecrypt(
  Uint8List key,
  Uint8List data, {
  Uint8List? iv,
}) =>
    _cbc(key, data, false, iv);

/// AES-CBC 암호(IV 기본값은 0, 데이터 길이는 16의 배수).
Uint8List megaAesCbcEncrypt(
  Uint8List key,
  Uint8List data, {
  Uint8List? iv,
}) =>
    _cbc(key, data, true, iv);

Uint8List _cbc(
  Uint8List key,
  Uint8List data,
  bool encrypt,
  Uint8List? iv,
) {
  if (key.length != megaAesBlockSize) {
    throw ArgumentError('AES-128 키는 16바이트여야 합니다');
  }
  if (data.length % megaAesBlockSize != 0) {
    throw ArgumentError('CBC 입력은 16바이트의 배수여야 합니다');
  }
  final Uint8List realIv =
      iv == null ? Uint8List(megaAesBlockSize) : Uint8List.fromList(iv);
  if (realIv.length != megaAesBlockSize) {
    throw ArgumentError('CBC IV는 16바이트여야 합니다');
  }
  final CBCBlockCipher cbc = CBCBlockCipher(AESEngine())
    ..init(encrypt, ParametersWithIV(KeyParameter(key), realIv));
  final Uint8List out = Uint8List(data.length);
  for (int i = 0; i < data.length; i += megaAesBlockSize) {
    cbc.processBlock(data, i, out, i);
  }
  return out;
}

/// MEGA 파일 본문 AES-CTR. 임의 바이트 위치에서 시작할 수 있다.
///
/// 카운터 블록은 `nonce(8) || bigEndian64(offset >> 4)`이고, `offset % 16`
/// 만큼 키스트림을 먼저 버려서 정확한 위치부터 XOR한다.
/// CTR은 암복호가 같으므로 [encrypt] 구분 없이 한 함수로 쓴다.
Uint8List megaAesCtr(Uint8List key, Uint8List nonce8, Uint8List data,
    {required int offset}) {
  if (key.length != megaAesBlockSize) {
    throw ArgumentError('AES-128 키는 16바이트여야 합니다');
  }
  if (nonce8.length != 8) {
    throw ArgumentError('MEGA CTR nonce는 8바이트여야 합니다');
  }
  if (offset < 0) throw ArgumentError('offset은 0 이상이어야 합니다');
  final Uint8List iv = Uint8List(megaAesBlockSize);
  iv.setRange(0, 8, nonce8);
  // big-endian 64비트 블록 인덱스.
  int block = offset >> 4;
  for (int i = 15; i >= 8; i--) {
    iv[i] = block & 0xff;
    block >>= 8;
  }
  final SICStreamCipher ctr = SICStreamCipher(AESEngine())
    ..init(true, ParametersWithIV(KeyParameter(key), iv));
  final Uint8List out = Uint8List(data.length);
  final int skip = offset & 15;
  if (skip > 0) {
    final Uint8List discard = Uint8List(skip);
    ctr.processBytes(discard, 0, skip, discard, 0);
  }
  if (data.isNotEmpty) ctr.processBytes(data, 0, data.length, out, 0);
  return out;
}

/// 파일 노드 키(32바이트)를 푼 결과.
class MegaFileKey {
  /// 본문/속성 AES 키(16바이트).
  final Uint8List aesKey;

  /// CTR nonce(8바이트).
  final Uint8List nonce;

  /// 파일 MAC(8바이트).
  final Uint8List metaMac;

  const MegaFileKey({
    required this.aesKey,
    required this.nonce,
    required this.metaMac,
  });

  /// 패킹된 32바이트 파일 키를 푼다.
  ///
  /// - AES 키 = `packed[0..16] XOR packed[16..32]`
  /// - nonce = `packed[16..24]`
  /// - meta MAC = `packed[24..32]`
  factory MegaFileKey.fromPacked(Uint8List packed) {
    if (packed.length != 32) {
      throw ArgumentError('MEGA 파일 키는 32바이트여야 합니다');
    }
    final Uint8List aesKey = Uint8List(16);
    for (int i = 0; i < 16; i++) {
      aesKey[i] = packed[i] ^ packed[16 + i];
    }
    return MegaFileKey(
      aesKey: aesKey,
      nonce: Uint8List.fromList(packed.sublist(16, 24)),
      metaMac: Uint8List.fromList(packed.sublist(24, 32)),
    );
  }
}

/// 노드 속성(`a`)을 복호해 `MEGA{...}` JSON을 돌려준다.
///
/// 실패하면 [FormatException]을 던진다(호출측이 해당 노드를 건너뛴다).
Map<String, dynamic> megaDecryptAttributes(
  Uint8List aesKey,
  String base64Attr,
) {
  final Uint8List cipher = megaBase64Decode(base64Attr);
  if (cipher.isEmpty || cipher.length % megaAesBlockSize != 0) {
    throw const FormatException('MEGA 속성 길이가 올바르지 않습니다');
  }
  final Uint8List plain = megaAesCbcDecrypt(aesKey, cipher);
  int end = plain.length;
  while (end > 0 && plain[end - 1] == 0) {
    end--;
  }
  final String text = utf8.decode(plain.sublist(0, end), allowMalformed: true);
  if (!text.startsWith('MEGA{')) {
    throw const FormatException('MEGA 속성 머리말이 없습니다');
  }
  final dynamic decoded = jsonDecode(text.substring(4));
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('MEGA 속성이 JSON 객체가 아닙니다');
  }
  return decoded;
}

BigInt _bigIntFromBytes(List<int> bytes) {
  BigInt value = BigInt.zero;
  for (final int b in bytes) {
    value = (value << 8) | BigInt.from(b);
  }
  return value;
}

/// MEGA가 `privk`에 넣는 RSA 개인키 직렬화(MPI p, q, d, u)를 푼다.
///
/// MPI는 `uint16be(비트수)` + 최소 big-endian 바이트다(megatools의
/// `append_mpi_from_bn`/`MPI2BN`과 SDK `AsymmCipher::setkey` 형식).
/// `u`는 CRT 계수(q⁻¹ mod p)이고, pointycastle이 다시 계산하므로 쓰지 않는다.
class MegaRsaPrivateKey {
  final RSAPrivateKey _key;

  MegaRsaPrivateKey._(this._key);

  factory MegaRsaPrivateKey.fromMegaSerialized(Uint8List data) {
    int pos = 0;
    BigInt read() {
      if (pos + 2 > data.length) {
        throw const FormatException('RSA 키(MPI)가 잘렸습니다');
      }
      final int bits = (data[pos] << 8) | data[pos + 1];
      final int len = (bits + 7) >> 3;
      if (pos + 2 + len > data.length) {
        throw const FormatException('RSA 키(MPI)가 잘렸습니다');
      }
      final BigInt value = _bigIntFromBytes(data.sublist(pos + 2, pos + 2 + len));
      pos += 2 + len;
      return value;
    }

    final BigInt p = read();
    final BigInt q = read();
    final BigInt d = read();
    read(); // u(사용하지 않음)
    if (p <= BigInt.one || q <= BigInt.one || d <= BigInt.zero) {
      throw const FormatException('RSA 키 값이 올바르지 않습니다');
    }
    return MegaRsaPrivateKey._(RSAPrivateKey(p * q, d, p, q));
  }

  /// RSA 복호 결과의 **아래쪽 [count]바이트**를 돌려준다.
  ///
  /// MEGA SDK `AsymmCipher::decrypt(..., numbytes)`가 결과 정수의 하위
  /// numbytes를 꺼내는 것과 같은 규칙이다(세션 ID 43바이트, 노드 키 16/32).
  Uint8List decryptLowBytes(Uint8List cipher, int count) {
    final RSAEngine engine = RSAEngine()
      ..init(false, PrivateKeyParameter<RSAPrivateKey>(_key));
    BigInt value = _bigIntFromBytes(engine.process(cipher));
    final Uint8List out = Uint8List(count);
    for (int i = count - 1; i >= 0; i--) {
      out[i] = (value & BigInt.from(0xff)).toInt();
      value >>= 8;
    }
    return out;
  }
}

/// 파일 전체의 MEGA MAC(8바이트)을 스트리밍으로 계산한다.
///
/// 청크 경계마다 CBC-MAC 상태를 XOR+AES-ECB로 접고, 끝에서 8바이트로 줄인다.
/// [add]는 파일 평문을 순서대로 넣으면 되고, 조각 크기는 상관없다.
class MegaFileMac {
  final Uint8List _key;
  final Uint8List _iv = Uint8List(megaAesBlockSize);
  final ECBBlockCipher _ecb;
  final Uint8List _state = Uint8List(megaAesBlockSize);
  final Uint8List _meta = Uint8List(megaAesBlockSize);

  /// 지금까지 넣은 전체 바이트 수.
  int _position = 0;

  /// 현재 청크 시작 위치.
  int _chunkStart = 0;

  /// 청크 개수(경계 계산용).
  int _chunkIndex = 0;

  /// 현재 블록 안에서 채운 바이트 수(0..15).
  int _blockPos = 0;

  bool _finished = false;

  MegaFileMac(Uint8List aesKey, Uint8List nonce8)
      : _key = Uint8List.fromList(aesKey),
        _ecb = ECBBlockCipher(AESEngine()) {
    if (aesKey.length != megaAesBlockSize) {
      throw ArgumentError('AES-128 키는 16바이트여야 합니다');
    }
    if (nonce8.length != 8) {
      throw ArgumentError('MEGA MAC nonce는 8바이트여야 합니다');
    }
    _iv.setRange(0, 8, nonce8);
    _iv.setRange(8, 16, nonce8);
    _state.setRange(0, 16, _iv);
    _ecb.init(true, KeyParameter(_key));
  }

  Uint8List _encryptBlock(Uint8List block) {
    final Uint8List out = Uint8List(megaAesBlockSize);
    _ecb.processBlock(block, 0, out, 0);
    return out;
  }

  /// 청크 경계(그 청크의 끝 위치).
  ///
  /// MEGA는 128K, 256K, …, 1M, 이후 1M을 **누적**한 위치가 경계다
  /// (SDK `ChunkedHash::chunkfloor/chunkceil`, megatools `get_chunk_size`).
  /// 즉 경계는 128K, 384K, 768K, 1280K, … 이다.
  static int _chunkEnd(int index) {
    if (index < 8) {
      return ((index + 1) * (index + 2) ~/ 2) * megaChunkUnit;
    }
    return (36 + (index - 7) * 8) * megaChunkUnit;
  }

  /// 평문 조각을 넣는다.
  void add(Uint8List data) {
    if (_finished) throw StateError('이미 끝난 MAC입니다');
    int i = 0;
    while (i < data.length) {
      final int boundary = _chunkEnd(_chunkIndex);
      final int room = boundary - _position;
      final int n = room < data.length - i ? room : data.length - i;
      for (int j = 0; j < n; j++) {
        _state[_blockPos++] ^= data[i + j];
        if (_blockPos == megaAesBlockSize) {
          final Uint8List next = _encryptBlock(_state);
          _state.setRange(0, 16, next);
          _blockPos = 0;
        }
      }
      _position += n;
      i += n;
      if (_position == boundary) {
        _closeChunk();
        _chunkIndex++;
      }
    }
  }

  void _closeChunk() {
    for (int i = 0; i < megaAesBlockSize; i++) {
      _meta[i] ^= _state[i];
    }
    final Uint8List next = _encryptBlock(_meta);
    _meta.setRange(0, 16, next);
    _state.setRange(0, 16, _iv);
    _blockPos = 0;
    _chunkStart = _position;
  }

  /// 8바이트 MAC을 돌려준다(한 번만 호출 가능).
  Uint8List finish() {
    if (_finished) throw StateError('이미 끝난 MAC입니다');
    _finished = true;
    if (_blockPos > 0) {
      final Uint8List next = _encryptBlock(_state);
      _state.setRange(0, 16, next);
      _blockPos = 0;
    }
    if (_position > _chunkStart) {
      _closeChunk();
    }
    final Uint8List out = Uint8List(8);
    for (int i = 0; i < 4; i++) {
      out[i] = _meta[i] ^ _meta[i + 4];
      out[i + 4] = _meta[i + 8] ^ _meta[i + 12];
    }
    return out;
  }

  /// 기대 MAC과 같은지(길이가 8이 아니면 false).
  bool verify(Uint8List expected) {
    final Uint8List actual = finish();
    if (expected.length != 8) return false;
    int diff = 0;
    for (int i = 0; i < 8; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }
}
