import 'dart:convert';
import 'dart:typed_data';

import 'mega_crypto.dart';

/// MEGA 공유 링크 종류.
enum MegaLinkType {
  /// `https://mega.nz/file/<id>#<key>` (키 32바이트 = 파일 노드 키)
  file,

  /// `https://mega.nz/folder/<id>#<key>` (키 16바이트 = 폴더 노드 키)
  folder,
}

/// 잘못된 MEGA 링크(사용자에게 그대로 보여줄 한국어 메시지).
class MegaLinkException implements Exception {
  final String message;

  const MegaLinkException(this.message);

  @override
  String toString() => message;
}

/// MEGA 공유 링크 파서.
///
/// 지원 형식(MEGA SDK `MegaClient::parsepubliclink` 기준):
/// - `https://mega.nz/file/<8자 id>#<key>`
/// - `https://mega.nz/folder/<8자 id>#<key>`
/// - `https://mega.co.nz/...`, `https://mega.io/...` 도메인
/// - 옛 형식 `https://mega.nz/#!<id>!<key>`(파일), `#F!<id>!<key>`(폴더)
///
/// 키는 base64url(`-`/`_`, 패딩 없음)이며, 링크 종류에 따라 길이가 다르다:
/// 파일 32바이트, 폴더 **16바이트**(SDK `FOLDERNODEKEYLENGTH`).
/// (`Folder links use a 128-bit key; file links use the 256-bit packed file key.`)
class MegaLink {
  /// 파일/폴더 구분.
  final MegaLinkType type;

  /// 공개 핸들(8자 base64url). API의 `n`/`p` 값으로 그대로 쓴다.
  final String id;

  /// 링크 키(파일 32바이트, 폴더 16바이트).
  final Uint8List key;

  const MegaLink({
    required this.type,
    required this.id,
    required this.key,
  });

  bool get isFolder => type == MegaLinkType.folder;

  /// 표준 base64(패딩 포함) 표현.
  String get keyBase64 => base64.encode(key);

  /// MEGA API가 쓰는 base64url(패딩 없음) 표현.
  String get keyApiBase64 => megaBase64Encode(key);

  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{8}$');
  static final RegExp _keyPattern = RegExp(r'^[A-Za-z0-9_\-+/=]+$');
  static final RegExp _pathLink = RegExp(
    r'/(file|folder)/([A-Za-z0-9_-]{8})(?:[/?#]|$)',
  );

  /// 링크를 해석한다. 형식이 틀리면 [MegaLinkException].
  static MegaLink parse(String raw) {
    final String input = raw.trim();
    if (input.isEmpty) {
      throw const MegaLinkException('MEGA 공유 링크를 입력하세요');
    }

    String? kind;
    String? id;
    String? keyText;

    final Uri? uri = Uri.tryParse(
      input.startsWith('http://') || input.startsWith('https://')
          ? input
          : 'https://$input',
    );
    if (uri != null && uri.host.isNotEmpty) {
      final String host = uri.host.toLowerCase();
      final bool megaHost = host == 'mega.nz' ||
          host.endsWith('.mega.nz') ||
          host == 'mega.co.nz' ||
          host.endsWith('.mega.co.nz') ||
          host == 'mega.io' ||
          host.endsWith('.mega.io');
      if (!megaHost) {
        throw MegaLinkException('MEGA 링크가 아닙니다: $host');
      }
      final RegExpMatch? m = _pathLink.firstMatch(uri.path);
      if (m != null) {
        kind = m.group(1);
        id = m.group(2);
        keyText = uri.fragment.trim().isEmpty ? null : uri.fragment.trim();
      } else {
        // 옛 형식: #!id!key 또는 #F!id!key
        final String frag = uri.fragment;
        final List<String> parts = frag.split('!');
        if (parts.length >= 3) {
          if (parts[0] == 'F') {
            kind = 'folder';
            id = parts[1];
            keyText = parts[2];
          } else if (parts[0].isEmpty) {
            kind = 'file';
            id = parts[1];
            keyText = parts[2];
          }
        } else if (frag.startsWith('F!')) {
          final List<String> p = frag.substring(2).split('!');
          if (p.length >= 2) {
            kind = 'folder';
            id = p[0];
            keyText = p[1];
          }
        }
      }
    }

    if (kind == null || id == null) {
      throw const MegaLinkException(
        'MEGA 링크 형식이 올바르지 않습니다 (예: https://mega.nz/folder/<id>#<key>)',
      );
    }
    if (!_idPattern.hasMatch(id)) {
      throw const MegaLinkException('MEGA 링크의 id는 8자여야 합니다');
    }
    if (keyText == null || keyText.isEmpty) {
      throw const MegaLinkException(
        'MEGA 링크에 복호 키가 없습니다. 링크 전체( # 뒤 포함)를 붙여넣으세요',
      );
    }
    // 키 뒤에 붙은 추적 파라미터(`#key?utm=...`)를 잘라낸다.
    final int cut = keyText.indexOf(RegExp(r'[?#]'));
    if (cut >= 0) keyText = keyText.substring(0, cut);
    if (!_keyPattern.hasMatch(keyText)) {
      throw const MegaLinkException('MEGA 링크 키에 쓸 수 없는 문자가 있습니다');
    }

    final Uint8List keyBytes;
    try {
      keyBytes = megaBase64Decode(keyText);
    } catch (_) {
      throw const MegaLinkException('MEGA 링크 키를 base64로 해석하지 못했습니다');
    }

    if (kind == 'folder') {
      if (keyBytes.length != 16) {
        throw MegaLinkException(
          '폴더 링크 키는 16바이트여야 합니다(지금 ${keyBytes.length}바이트)',
        );
      }
      return MegaLink(type: MegaLinkType.folder, id: id, key: keyBytes);
    }
    if (keyBytes.length != 32) {
      throw MegaLinkException(
        '파일 링크 키는 32바이트여야 합니다(지금 ${keyBytes.length}바이트)',
      );
    }
    return MegaLink(type: MegaLinkType.file, id: id, key: keyBytes);
  }
}
