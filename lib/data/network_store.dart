import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A saved SMB/FTP/WebDAV/Google Drive/MEGA server connection.
class SavedServer {
  final String id;
  String name;
  /// 'smb' | 'ftp' | 'webdav' | 'gdrive' | 'mega'.
  ///
  /// WebDAV는 [host]에 `https://server/dav` 꼴 URL을 그대로 담고
  /// [port]는 쓰지 않는다(0).
  /// Google Drive는 [host]에 `'gdrive'` 표식만 담고(주소가 아니다)
  /// [root]에 루트 폴더 ID(비면 'root' = 내 드라이브)를 담는다. 인증 정보
  /// (클라이언트 ID/시크릿/리프레시 토큰)는 `SettingsStore`에 있다.
  /// MEGA는 [host]에 `'mega'` 표식만 담는다. [link]가 비어 있지 않으면
  /// 공유 링크로 열고(로그인 없음), 비어 있으면 [user](이메일)/
  /// [pass](비밀번호)로 로그인한다. [root]는 시작 폴더 핸들(선택)이다.
  String protocol;
  String host;
  int port;
  String user;
  String pass;
  String root;
  bool smbSeal;
  int smbVersion;

  /// MEGA 공유 링크(`https://mega.nz/folder/...`). 빈 값이면 계정 모드.
  String link;

  SavedServer({
    required this.id,
    required this.name,
    required this.protocol,
    required this.host,
    this.port = 0,
    this.user = '',
    this.pass = '',
    this.root = '/',
    this.smbSeal = true,
    this.smbVersion = 1,
    this.link = '',
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'protocol': protocol,
        'host': host,
        'port': port,
        'user': user,
        'pass': pass,
        'root': root,
        'smbSeal': smbSeal,
        'smbVersion': smbVersion,
        'link': link,
      };

  factory SavedServer.fromJson(Map<String, dynamic> j) => SavedServer(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? '',
        protocol: (j['protocol'] as String?) ?? 'ftp',
        host: (j['host'] as String?) ?? '',
        port: (j['port'] as num?)?.toInt() ?? 0,
        user: (j['user'] as String?) ?? '',
        pass: (j['pass'] as String?) ?? '',
        root: (j['root'] as String?) ?? '/',
        smbSeal: (j['smbSeal'] as bool?) ?? true,
        smbVersion: (j['smbVersion'] as num?)?.toInt() ?? 1,
        // 예전 저장 데이터에는 없다.
        link: (j['link'] as String?) ?? '',
      );
}

class NetworkStore {
  static const String _key = 'laf_servers_v1';
  static NetworkStore? _instance;

  static NetworkStore get instance {
    final NetworkStore? i = _instance;
    if (i == null) {
      throw StateError('NetworkStore.init() must be awaited before use');
    }
    return i;
  }

  final List<SavedServer> _servers;

  NetworkStore._(this._servers);

  static Future<void> init() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final String? raw = p.getString(_key);
    final List<SavedServer> list = <SavedServer>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final List<dynamic> data = jsonDecode(raw) as List<dynamic>;
        for (final dynamic e in data) {
          list.add(SavedServer.fromJson(e as Map<String, dynamic>));
        }
      } catch (_) {}
    }
    _instance = NetworkStore._(list);
  }

  List<SavedServer> get servers => List<SavedServer>.unmodifiable(_servers);

  void add(SavedServer s) {
    _servers.add(s);
    _persist();
  }

  void update(SavedServer s) {
    final int i = _servers.indexWhere((SavedServer x) => x.id == s.id);
    if (i >= 0) _servers[i] = s;
    _persist();
  }

  void remove(String id) {
    _servers.removeWhere((SavedServer x) => x.id == id);
    _persist();
  }

  void _persist() {
    final String raw = jsonEncode(
      _servers.map((SavedServer s) => s.toJson()).toList(),
    );
    SharedPreferences.getInstance()
        .then((SharedPreferences p) => p.setString(_key, raw));
  }
}
