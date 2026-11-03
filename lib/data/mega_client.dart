import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'mega_api.dart';
import 'mega_crypto.dart';
import 'mega_link.dart';
import 'remote_client.dart';
import 'settings_store.dart';

/// 재사용 가능한 MEGA 로그인 세션.
class MegaSession {
  /// API `sid` 쿼리 값.
  final String sessionId;

  /// 마스터 키(16바이트).
  final Uint8List masterKey;

  /// 세션을 만든 이메일.
  final String email;

  const MegaSession({
    required this.sessionId,
    required this.masterKey,
    required this.email,
  });
}

/// MEGA 세션 저장소. 실제 앱은 [SettingsMegaSessionStore]를 쓴다.
abstract class MegaSessionStore {
  /// [email]에 해당하는 세션(없거나 이메일이 다르면 null).
  Future<MegaSession?> load(String email);

  Future<void> save(MegaSession session);

  Future<void> clear();
}

/// [SettingsStore]에 세션을 저장하는 기본 구현.
class SettingsMegaSessionStore implements MegaSessionStore {
  const SettingsMegaSessionStore();

  @override
  Future<MegaSession?> load(String email) async {
    final SettingsStore settings = SettingsStore.instance;
    if (!settings.megaSessionConnected) return null;
    if (settings.megaSessionEmail.trim().toLowerCase() !=
        email.trim().toLowerCase()) {
      return null;
    }
    final Uint8List key;
    try {
      key = megaBase64Decode(settings.megaMasterKey);
    } catch (_) {
      return null;
    }
    if (key.length != 16) return null;
    return MegaSession(
      sessionId: settings.megaSessionId,
      masterKey: key,
      email: settings.megaSessionEmail,
    );
  }

  @override
  Future<void> save(MegaSession session) async {
    SettingsStore.instance.setMegaSession(
      sessionId: session.sessionId,
      masterKeyBase64: megaBase64Encode(session.masterKey),
      email: session.email,
    );
  }

  @override
  Future<void> clear() async {
    SettingsStore.instance.clearMegaSession();
  }
}

/// MEGA 연결 방식.
enum MegaConnectionMode {
  /// 이메일/비밀번호 계정(Cloud Drive).
  account,

  /// 폴더 공유 링크.
  folderLink,

  /// 단일 파일 공유 링크.
  fileLink,
}

/// 노드 복호에 필요한 키 묶음.
class _NodeKey {
  /// 속성/본문 AES 키(16바이트).
  final Uint8List aesKey;

  /// 파일만: CTR nonce와 MAC.
  final MegaFileKey? file;

  _NodeKey.folder(Uint8List key)
      : aesKey = Uint8List.fromList(key.sublist(0, 16)),
        file = null;

  _NodeKey.file(MegaFileKey packed)
      : aesKey = Uint8List.fromList(packed.aesKey),
        file = packed;
}

/// 내부 노드 정보.
class _MegaNode {
  final String handle;
  final String? parent;
  final String name;
  final bool isDir;
  final int size;
  final Uint8List aesKey;
  final Uint8List? nonce;
  final Uint8List? metaMac;
  final String? thumbHandle;

  const _MegaNode({
    required this.handle,
    required this.parent,
    required this.name,
    required this.isDir,
    required this.size,
    required this.aesKey,
    this.nonce,
    this.metaMac,
    this.thumbHandle,
  });
}

/// MEGA 읽기 전용 원격 클라이언트.
///
/// 두 가지 모드가 있다.
/// - **계정 모드**: 이메일/비밀번호로 로그인(2단계 인증 콜백 지원)하고
///   Cloud Drive(또는 [root]로 지정한 폴더)를 연다. 세션은
///   [MegaSessionStore]에 저장해 다음에 재사용한다.
/// - **공유 링크 모드**: [link]가 있으면 세션 없이 연다.
///   - 폴더 링크: 링크 키(16바이트)로 각 노드 키를 AES-**ECB** 복호한다.
///   - 파일 링크: 링크 키(32바이트)가 곧 파일 키(packed)다.
///
/// 목록 id는 MEGA 노드 핸들(base64url)이다. 쓰기/삭제/이동은 지원하지 않는다.
class MegaRemoteClient implements RemoteClient {
  /// 단일 파일 링크를 "폴더처럼" 열 때 쓰는 가상 루트 id.
  static const String fileLinkRootPath = 'mega-file-link';

  /// 썸네일로 인정하는 최대 크기(이보다 크면 원본을 준 것으로 본다).
  static const int maxThumbBytes = 200 * 1024;

  final String email;
  final String password;

  /// 시작 폴더 핸들(계정/폴더 링크). 비우면 최상위.
  final String root;

  /// MEGA 공유 링크(비우면 계정 모드).
  final String link;

  /// 테스트 주입용 API. 주입하면 [dispose]에서 닫지 않는다.
  final MegaApi? api;

  /// 테스트 주입용 세션 저장소.
  final MegaSessionStore? sessionStore;

  /// 2단계 인증 코드를 물어보는 콜백(계정 모드).
  final Future<String?> Function()? mfaPrompt;

  MegaApi? _ownedApi;

  MegaConnectionMode _mode = MegaConnectionMode.account;

  String? _sessionId;
  Uint8List? _masterKey;
  MegaRsaPrivateKey? _rsaKey;

  /// 폴더 링크: 링크 폴더 핸들 및 링크 키(16바이트).
  String? _linkHandle;
  Uint8List? _linkKey;

  /// 파일 링크: 파일 핸들과 링크 키(파일 키).
  String? _fileLinkHandle;
  MegaFileKey? _linkFileKey;

  String? _rootHandle;

  final Map<String, _MegaNode> _nodes = <String, _MegaNode>{};
  final Map<String, List<String>> _children = <String, List<String>>{};

  MegaRemoteClient({
    this.email = '',
    this.password = '',
    this.root = '',
    this.link = '',
    this.api,
    this.sessionStore,
    this.mfaPrompt,
  });

  MegaApi get _api => api ?? (_ownedApi ??= MegaApi());

  MegaSessionStore get _store =>
      sessionStore ?? const SettingsMegaSessionStore();

  bool get _isLinkMode => _mode != MegaConnectionMode.account;

  @override
  String get rootPath {
    if (_mode == MegaConnectionMode.fileLink) return fileLinkRootPath;
    final String configured = root.trim();
    if (configured.isNotEmpty && configured != '/') return configured;
    return _rootHandle ?? '';
  }

  @override
  Future<void> connect() async {
    final String linkText = link.trim();
    if (linkText.isNotEmpty) {
      try {
        await _connectLink(MegaLink.parse(linkText));
      } on MegaApiException catch (e) {
        // 링크 모드의 -9는 계정 오류가 아니라 링크/노드를 찾지 못한 것이다.
        if (e.code == -9) {
          throw const MegaApiException(-9, 'MEGA 유효하지 않은 링크입니다 (MEGA -9)');
        }
        rethrow;
      }
      return;
    }
    await _connectAccount();
  }

  Future<void> _connectAccount() async {
    final String mail = email.trim();
    if (mail.isEmpty) {
      throw const MegaApiException(0, 'MEGA 이메일을 입력하세요');
    }
    if (password.isEmpty) {
      throw const MegaApiException(0, 'MEGA 비밀번호를 입력하세요');
    }
    final MegaSessionStore store = _store;
    final MegaSession? cached = await store.load(mail);
    if (cached != null) {
      _sessionId = cached.sessionId;
      _masterKey = cached.masterKey;
      try {
        await _loadAccountNodes();
        return;
      } catch (_) {
        // 세션이 만료됐거나 마스터 키가 맞지 않는다 — 지우고 새로 로그인한다.
        await store.clear();
        _sessionId = null;
        _masterKey = null;
        _rsaKey = null;
      }
    }
    await _login();
    await _loadAccountNodes();
  }

  Future<void> _login() async {
    final String mail = email.trim();
    final MegaLoginResult result = await _api.login(
      email: mail,
      password: password,
      mfaPrompt: mfaPrompt,
    );
    _sessionId = result.sessionId;
    _masterKey = result.masterKey;
    _rsaKey = result.rsaKey;
    await _store.save(
      MegaSession(
        sessionId: result.sessionId,
        masterKey: result.masterKey,
        email: mail,
      ),
    );
  }

  Future<void> _loadAccountNodes() async {
    final List<Map<String, dynamic>> raw = await _withRelogin(
      (String sid) => _api.fetchNodes(sid),
    );
    final String rootHandle = _buildTree(raw);
    _pickRoot(rootHandle);
  }

  Future<void> _connectLink(MegaLink parsed) async {
    if (parsed.isFolder) {
      _mode = MegaConnectionMode.folderLink;
      _linkHandle = parsed.id;
      _linkKey = parsed.key;
      _sessionId = null;
      _masterKey = null;
      final List<Map<String, dynamic>> raw = await _api.fetchNodes(
        null,
        linkHandle: _linkHandle,
      );
      final String rootHandle = _buildTree(raw);
      if (rootHandle != parsed.id) {
        throw const MegaApiException(0, '폴더 링크의 루트 노드를 확인하지 못했습니다');
      }
      _pickRoot(rootHandle);
      return;
    }

    _mode = MegaConnectionMode.fileLink;
    _fileLinkHandle = parsed.id;
    _linkFileKey = MegaFileKey.fromPacked(parsed.key);
    final Map<String, dynamic> info = await _api.getFileLinkInfo(parsed.id);
    final Object? sizeValue = info['s'];
    final int size = sizeValue is num ? sizeValue.toInt() : 0;
    String name = '';
    final Object? at = info['at'];
    if (at is String && at.isNotEmpty) {
      try {
        final Map<String, dynamic> attrs = megaDecryptAttributes(
          _linkFileKey!.aesKey,
          at,
        );
        name = (attrs['n'] as String?) ?? '';
      } catch (_) {
        name = '';
      }
    }
    final String? thumb = _thumbHandleFromFa((info['fa'] as String?) ?? '');
    final _MegaNode node = _MegaNode(
      handle: parsed.id,
      parent: fileLinkRootPath,
      name: name.isEmpty ? parsed.id : name,
      isDir: false,
      size: size,
      aesKey: _linkFileKey!.aesKey,
      nonce: _linkFileKey!.nonce,
      metaMac: _linkFileKey!.metaMac,
      thumbHandle: thumb,
    );
    _nodes.clear();
    _children.clear();
    _nodes[node.handle] = node;
    _children[fileLinkRootPath] = <String>[node.handle];
    _rootHandle = fileLinkRootPath;
  }

  void _pickRoot(String rootHandle) {
    final String configured = root.trim();
    if (configured.isNotEmpty && configured != '/') {
      final _MegaNode? node = _nodes[configured];
      if (node == null) {
        throw MegaApiException(0, 'MEGA 시작 폴더를 찾지 못했습니다: $configured');
      }
      if (!node.isDir) {
        throw MegaApiException(0, 'MEGA 시작 경로가 폴더가 아닙니다: $configured');
      }
      _rootHandle = configured;
    } else {
      _rootHandle = rootHandle;
    }
  }

  /// 노드 목록을 트리로 만든다. 루트 핸들을 돌려준다.
  String _buildTree(List<Map<String, dynamic>> raw) {
    if (raw.isEmpty) {
      throw const MegaApiException(0, 'MEGA 노드 목록이 비어 있습니다');
    }
    final String rootHandle = (raw.first['h'] as String?) ?? '';
    if (rootHandle.isEmpty) {
      throw const MegaApiException(0, 'MEGA 루트 노드 핸들이 없습니다');
    }
    _nodes.clear();
    _children.clear();
    for (final Map<String, dynamic> json in raw) {
      final _MegaNode? node = _parseNode(json, rootHandle);
      if (node == null) continue;
      _nodes[node.handle] = node;
    }
    if (!_nodes.containsKey(rootHandle)) {
      throw const MegaApiException(
        0,
        'MEGA 루트 폴더를 해석하지 못했습니다(키/속성 불일치)',
      );
    }
    for (final _MegaNode node in _nodes.values) {
      final String? parent = node.parent;
      if (parent == null || parent == node.handle) continue;
      if (!_nodes.containsKey(parent)) continue;
      _children.putIfAbsent(parent, () => <String>[]).add(node.handle);
    }
    return rootHandle;
  }

  _MegaNode? _parseNode(Map<String, dynamic> json, String rootHandle) {
    final String handle = (json['h'] as String?) ?? '';
    if (handle.isEmpty) return null;
    final bool isRoot = handle == rootHandle;
    final int type = (json['t'] as num?)?.toInt() ?? 1;
    final bool isDir = type != 0;
    final String attrText = (json['a'] as String?) ?? '';
    final String keyText = (json['k'] as String?) ?? '';

    _NodeKey? chosen;
    Map<String, dynamic>? attrs;

    if (isRoot && isDir && _isLinkMode && keyText.isEmpty && _linkKey != null) {
      // 폴더 링크 루트는 키가 생략될 수 있다 — 링크 키가 곧 루트 폴더 키다.
      chosen = _NodeKey.folder(_linkKey!);
      attrs = _tryAttrs(chosen.aesKey, attrText);
    }

    if (chosen == null && keyText.isNotEmpty) {
      for (final String segment in keyText.split('/')) {
        final int colon = segment.indexOf(':');
        final String part = colon >= 0 ? segment.substring(colon + 1) : segment;
        if (part.isEmpty) continue;
        final Uint8List rawKey;
        try {
          rawKey = megaBase64Decode(part);
        } catch (_) {
          continue;
        }
        final _NodeKey? candidate =
            _isLinkMode ? _decryptLinkNodeKey(rawKey, isDir) : _decryptAccountNodeKey(rawKey, isDir);
        if (candidate == null) continue;
        final Map<String, dynamic>? candidateAttrs =
            _tryAttrs(candidate.aesKey, attrText);
        if (candidateAttrs == null) continue;
        chosen = candidate;
        attrs = candidateAttrs;
        break;
      }
    }

    if (chosen == null) return null;

    final String? parent = (json['p'] as String?);
    final Object? sizeValue = json['s'];
    return _MegaNode(
      handle: handle,
      parent: isRoot ? null : (parent == null || parent.isEmpty ? null : parent),
      name: (attrs?['n'] as String?) ?? '',
      isDir: isDir,
      size: isDir
          ? 0
          : (sizeValue is num
              ? sizeValue.toInt()
              : int.tryParse('${sizeValue ?? ''}') ?? 0),
      aesKey: chosen.aesKey,
      nonce: chosen.file?.nonce,
      metaMac: chosen.file?.metaMac,
      thumbHandle: _thumbHandleFromFa((json['fa'] as String?) ?? ''),
    );
  }

  Map<String, dynamic>? _tryAttrs(Uint8List aesKey, String attrText) {
    if (attrText.isEmpty) return const <String, dynamic>{};
    try {
      return megaDecryptAttributes(aesKey, attrText);
    } catch (_) {
      return null;
    }
  }

  _NodeKey? _decryptAccountNodeKey(Uint8List raw, bool isDir) {
    final Uint8List masterKey = _masterKey!;
    final int want = isDir ? 16 : 32;
    Uint8List plain;
    if (raw.length == 16 || raw.length == 32) {
      try {
        plain = megaAesEcbDecrypt(masterKey, raw);
      } catch (_) {
        return null;
      }
    } else if (raw.length > 32 && _rsaKey != null) {
      try {
        plain = _rsaKey!.decryptLowBytes(raw, want);
      } catch (_) {
        return null;
      }
    } else {
      return null;
    }
    if (plain.length < want) return null;
    if (isDir) return _NodeKey.folder(plain.sublist(0, 16));
    return _NodeKey.file(MegaFileKey.fromPacked(plain.sublist(0, 32)));
  }

  _NodeKey? _decryptLinkNodeKey(Uint8List raw, bool isDir) {
    final Uint8List? linkKey = _linkKey;
    if (linkKey == null) return null;
    final int want = isDir ? 16 : 32;
    if (raw.length != want) return null;
    Uint8List plain;
    try {
      plain = megaAesEcbDecrypt(linkKey, raw);
    } catch (_) {
      return null;
    }
    if (isDir) return _NodeKey.folder(plain.sublist(0, 16));
    return _NodeKey.file(MegaFileKey.fromPacked(plain.sublist(0, 32)));
  }

  /// `fa` 문자열(`"0*핸들/1*핸들"`)에서 썸네일(type 0) 핸들을 꺼낸다.
  static String? _thumbHandleFromFa(String fa) {
    for (final String part in fa.split('/')) {
      final int star = part.indexOf('*');
      if (star <= 0) continue;
      final String typeText = part.substring(0, star).replaceAll(':', '');
      if (int.tryParse(typeText) == 0) {
        final String handle = part.substring(star + 1).trim();
        if (handle.isNotEmpty) return handle;
      }
    }
    return null;
  }

  _MegaNode _nodeFor(String path) {
    final String id = path.trim();
    final _MegaNode? node = _nodes[id];
    if (node == null) {
      throw MegaApiException(0, 'MEGA 노드를 찾지 못했습니다: $id');
    }
    return node;
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final String id = path.trim().isEmpty ? rootPath : path.trim();
    if (_mode == MegaConnectionMode.fileLink) {
      if (id == fileLinkRootPath) {
        final _MegaNode? node = _nodes[_fileLinkHandle];
        if (node == null) return <RemoteEntry>[];
        return <RemoteEntry>[
          RemoteEntry(
            name: node.name,
            path: node.handle,
            isDir: false,
            size: node.size,
          ),
        ];
      }
      throw const MegaApiException(0, 'MEGA 파일 링크에는 하위 폴더가 없습니다');
    }
    final List<String>? ids = _children[id];
    if (ids == null) {
      if (_nodes.containsKey(id)) return <RemoteEntry>[];
      throw MegaApiException(0, 'MEGA 폴더를 찾지 못했습니다: $id');
    }
    final List<RemoteEntry> entries = <RemoteEntry>[
      for (final String childId in ids)
        if (_nodes[childId] case final _MegaNode child)
          RemoteEntry(
            name: child.name,
            path: child.handle,
            isDir: child.isDir,
            size: child.size,
          ),
    ];
    entries.sort(_compareEntries);
    return entries;
  }

  static int _compareEntries(RemoteEntry a, RemoteEntry b) {
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  @override
  Future<List<RemoteEntry>> listShares() async => <RemoteEntry>[];

  @override
  Future<String> download(String path, String name) async {
    final _MegaNode node = _nodeFor(path);
    if (node.isDir) {
      throw const MegaApiException(0, 'MEGA 폴더는 내려받을 수 없습니다');
    }
    final Uint8List? nonce = node.nonce;
    if (nonce == null) {
      throw const MegaApiException(0, 'MEGA 파일 키가 없어 내려받을 수 없습니다');
    }
    final String url = await _urlFor(node);
    final response = await _api.getStream(url);
    if (response.statusCode != 200) {
      await response.stream.drain<void>();
      throw MegaApiException(
        0,
        'MEGA 다운로드에 실패했습니다 (HTTP ${response.statusCode})',
      );
    }

    final Directory dir = Directory.systemTemp.createTempSync('laf_mega_');
    final File local = File(
      '${dir.path}/${sanitizeRemoteName(name.isEmpty ? node.name : name)}',
    );
    final IOSink sink = local.openWrite();
    final MegaFileMac mac = MegaFileMac(node.aesKey, nonce);
    try {
      int offset = 0;
      await for (final List<int> chunk in response.stream) {
        final Uint8List plain = megaAesCtr(
          node.aesKey,
          nonce,
          Uint8List.fromList(chunk),
          offset: offset,
        );
        offset += chunk.length;
        mac.add(plain);
        sink.add(plain);
      }
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        local.deleteSync();
      } catch (_) {}
      throw MegaApiException(0, 'MEGA 다운로드에 실패했습니다: $e');
    }

    final Uint8List? expected = node.metaMac;
    if (expected != null && !_isZero(expected) && !mac.verify(expected)) {
      try {
        local.deleteSync();
      } catch (_) {}
      throw const MegaApiException(
        0,
        'MEGA 파일 무결성 검증(MAC)에 실패했습니다. 파일이 손상되었거나 키가 맞지 않습니다',
      );
    }
    return local.path;
  }

  static bool _isZero(Uint8List bytes) {
    for (final int b in bytes) {
      if (b != 0) return false;
    }
    return true;
  }

  @override
  Future<Uint8List?> readRange(String path, int offset, int length) async {
    if (length <= 0 || offset < 0) return null;
    final _MegaNode? node = _nodes[path.trim()];
    if (node == null || node.isDir || node.nonce == null) return null;
    try {
      final String url = await _urlFor(node);
      final response = await _api.getStream(
        url,
        range: 'bytes=$offset-${offset + length - 1}',
      );
      if (response.statusCode != 206) {
        await response.stream.drain<void>();
        return null;
      }
      final BytesBuilder builder = BytesBuilder(copy: false);
      await for (final List<int> chunk in response.stream) {
        builder.add(chunk);
      }
      final Uint8List bytes = builder.takeBytes();
      if (bytes.isEmpty) return null;
      return megaAesCtr(node.aesKey, node.nonce!, bytes, offset: offset);
    } catch (_) {
      return null;
    }
  }

  /// 썸네일. MEGA는 썸네일을 파일 속성(`fa`, type 0)으로 보관한다.
  ///
  /// [size]는 MEGA 썸네일이 서버 고정 크기(보통 128px)라 쓰지 않는다.
  @override
  Future<Uint8List?> thumbnail(String path, {int size = 400}) async {
    final _MegaNode? node = _nodes[path.trim()];
    final String? handle = node?.thumbHandle;
    if (node == null || node.isDir || handle == null) return null;
    try {
      final String url = await _attrUrl(handle);
      final Uint8List raw = await _api.fetchFileAttribute(url, handle);
      // 응답: 속성 핸들(8바이트 LE) + 길이(4바이트 LE) + 암호문.
      if (raw.length < 12) return null;
      final ByteData header = ByteData.sublistView(raw, 8, 12);
      final int len = header.getUint32(0, Endian.little);
      if (len <= 0 || len % 16 != 0 || 12 + len > raw.length) return null;
      final Uint8List plain =
          megaAesCbcDecrypt(node.aesKey, raw.sublist(12, 12 + len));
      int end = plain.length;
      while (end > 0 && plain[end - 1] == 0) {
        end--;
      }
      if (end <= 0 || end > maxThumbBytes) return null;
      return Uint8List.fromList(plain.sublist(0, end));
    } catch (_) {
      return null;
    }
  }

  Future<String> _attrUrl(String handle) {
    switch (_mode) {
      case MegaConnectionMode.account:
        return _withRelogin(
          (String sid) => _api.getFileAttributeUrl(
            sessionId: sid,
            attrHandle: handle,
          ),
        );
      case MegaConnectionMode.folderLink:
        return _api.getFileAttributeUrl(
          attrHandle: handle,
          linkHandle: _linkHandle,
        );
      case MegaConnectionMode.fileLink:
        // 단일 파일 링크에서 `ufa`가 공개 핸들을 받는지는 SDK 소스로
        // 확인하지 못했다. 실패하면 null(썸네일 없음)로 처리한다.
        return _api.getFileAttributeUrl(
          attrHandle: handle,
          publicFileHandle: _fileLinkHandle,
        );
    }
  }

  Future<String> _urlFor(_MegaNode node) async {
    switch (_mode) {
      case MegaConnectionMode.fileLink:
        final Map<String, dynamic> info =
            await _api.getFileLinkInfo(node.handle);
        final Object? url = info['g'];
        if (url is! String || url.isEmpty) {
          throw const MegaApiException(0, 'MEGA가 다운로드 주소를 주지 않았습니다');
        }
        return url;
      case MegaConnectionMode.folderLink:
        // 폴더 링크 안의 노드는 공개 핸들(p)로 받는다(SDK CommandGetFile).
        // 서버가 거부하면 비공개 핸들(n)로 한 번 더 시도한다.
        try {
          return await _api.getDownloadUrl(
            handle: node.handle,
            linkHandle: _linkHandle,
            publicHandle: true,
          );
        } on MegaApiException {
          return _api.getDownloadUrl(
            handle: node.handle,
            linkHandle: _linkHandle,
          );
        }
      case MegaConnectionMode.account:
        return _withRelogin(
          (String sid) => _api.getDownloadUrl(
            sessionId: sid,
            handle: node.handle,
          ),
        );
    }
  }

  Future<T> _withRelogin<T>(Future<T> Function(String sid) op) async {
    final String? sid = _sessionId;
    if (sid == null) {
      throw const MegaApiException(
        0,
        'MEGA 로그인 세션이 없습니다. 서버 편집에서 다시 연결하세요',
      );
    }
    try {
      return await op(sid);
    } on MegaApiException catch (e) {
      if (e.code != -15 || _mode != MegaConnectionMode.account) rethrow;
      // 세션 만료: 비밀번호로 다시 로그인하고 한 번만 재시도한다.
      await _login();
      return op(_sessionId!);
    }
  }

  /// API 클라이언트(직접 만든 것만) 닫는다. 세션은 지우지 않는다.
  @override
  Future<void> dispose() async {
    _ownedApi?.close();
    _ownedApi = null;
  }
}
