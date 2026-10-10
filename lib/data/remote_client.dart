import 'dart:io';
import 'dart:typed_data';

import 'ftp_range_reader.dart';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:ftpconnect/ftpconnect.dart';

class RemoteEntry {
  final String name;
  final String path;
  final bool isDir;
  final int size;

  const RemoteEntry({
    required this.name,
    required this.path,
    required this.isDir,
    required this.size,
  });
}

abstract class RemoteClient {
  /// Initial browse path. FTP starts at '/', SMB at the share root ''.
  String get rootPath;

  Future<void> connect();

  Future<List<RemoteEntry>> list(String path);

  /// Lists available shares (SMB only). Returns an empty list for FTP.
  Future<List<RemoteEntry>> listShares();

  Future<String> download(String path, String name);

  /// 파일 일부만 읽는다(헤더 확인용). 지원하지 않으면 null.
  Future<Uint8List?> readRange(String path, int offset, int length) async =>
      null;

  Future<void> dispose();
}

/// SMB dialect choices shown in the server editor.
const List<String> kSmbVersions = <String>[
  'any',
  'any3',
  'v311',
  'v302',
  'v300',
  'any2',
  'v210',
];

Smb2Version smb2VersionFromIndex(int index) => switch (index) {
      2 => Smb2Version.v311,
      3 => Smb2Version.v302,
      4 => Smb2Version.v300,
      5 => Smb2Version.any2,
      6 => Smb2Version.v210,
      1 => Smb2Version.any3,
      _ => Smb2Version.any,
    };

String _joinPath(String base, String name) {
  final String b = base.isEmpty || base == '/' ? '/' : base;
  if (b.endsWith('/')) return '$b$name';
  return '$b/$name';
}

String _sanitize(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

class FtpRemoteClient implements RemoteClient {
  final String host;
  final int? port;
  final String user;
  final String pass;
  final String root;

  FTPConnect? _ftp;

  FtpRemoteClient({
    required this.host,
    required this.user,
    required this.pass,
    this.port,
    this.root = '/',
  });

  @override
  String get rootPath => root.isEmpty ? '/' : root;

  @override
  Future<void> connect() async {
    final FTPConnect ftp = FTPConnect(
      host,
      port: (port == null || port == 0) ? null : port,
      user: user,
      pass: pass,
      timeout: 20,
      listCommand: ListCommand.list,
    );
    final bool ok = await ftp.connect();
    if (!ok) throw Exception('FTP 연결에 실패했습니다');
    _ftp = ftp;
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final String p = path.isEmpty ? '/' : path;
    final List<FTPEntry> entries = await _ftp!.listDirectoryContent(p);
    return entries
        .where((FTPEntry e) => e.name != '.' && e.name != '..')
        .map((FTPEntry e) => RemoteEntry(
              name: e.name,
              path: _joinPath(p, e.name),
              isDir: e.type == FTPEntryType.dir,
              size: e.size ?? 0,
            ))
        .toList();
  }

  @override
  Future<List<RemoteEntry>> listShares() async => <RemoteEntry>[];

  @override
  Future<String> download(String path, String name) async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_remote_');
    final String local = '${dir.path}/${_sanitize(name)}';
    final bool ok = await _ftp!.downloadFile(path, File(local));
    if (!ok || !File(local).existsSync()) {
      throw Exception('다운로드에 실패했습니다');
    }
    return local;
  }

  /// FTP는 `ftpconnect`가 REST를 노출하지 않아, 헤더용 짧은 연결을 직접 만든다.
  @override
  Future<Uint8List?> readRange(String path, int offset, int length) {
    return FtpRangeReader.read(
      host: host,
      user: user,
      pass: pass,
      port: port,
      path: path,
      offset: offset,
      length: length,
    );
  }

  @override
  Future<void> dispose() async {
    try {
      await _ftp?.disconnect();
    } catch (_) {}
  }
}

/// SMB2/3 client backed by libsmb2 (via `dart_smb2`).
///
/// Supports custom ports (`host:port`), SMB3 signing and **SMB3 encryption**
/// (`seal`). Paths are relative to the connected share root.
class Smb2RemoteClient implements RemoteClient {
  final String host;
  final int port;
  final String user;
  final String pass;
  final String share;
  final bool seal;
  final int versionIndex;

  Smb2Pool? _pool;

  Smb2RemoteClient({
    required this.host,
    required this.user,
    required this.pass,
    required this.share,
    this.port = 0,
    this.seal = true,
    this.versionIndex = 1,
  });

  @override
  String get rootPath => '';

  @override
  Future<void> connect() async {
    final String server = share.trim();
    if (server.isEmpty || server == '/') {
      throw Exception('SMB는 시작 경로에 공유이름을 입력해야 합니다');
    }
    final String endpoint = (port == 0) ? host : '$host:$port';
    _pool = await Smb2Pool.connect(
      host: endpoint,
      share: server,
      user: user.isEmpty ? null : user,
      password: pass.isEmpty ? null : pass,
      workers: 1,
      seal: seal,
      signing: true,
      version: smb2VersionFromIndex(versionIndex),
    );
  }

  static String _norm(String path) {
    String s = path.replaceAll('\\', '/');
    while (s.startsWith('/')) {
      s = s.substring(1);
    }
    return s;
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final String rel = _norm(path);
    final List<Smb2DirEntry> entries = await _pool!.listDirectory(rel);
    final List<RemoteEntry> out = entries.map((Smb2DirEntry e) {
      final String name = e.name;
      return RemoteEntry(
        name: name,
        path: rel.isEmpty ? name : '$rel/$name',
        isDir: e.isDirectory,
        size: e.size,
      );
    }).toList();
    out.sort((RemoteEntry a, RemoteEntry b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  @override
  Future<List<RemoteEntry>> listShares() async {
    final String endpoint = (port == 0) ? host : '$host:$port';
    final List<Smb2ShareInfo> shares = await Smb2Pool.listSharesOn(
      host: endpoint,
      user: user.isEmpty ? null : user,
      password: pass.isEmpty ? null : pass,
    );
    final List<RemoteEntry> list = shares
        .where((Smb2ShareInfo s) => s.isDisk && !s.isHidden)
        .map((Smb2ShareInfo s) => RemoteEntry(
              name: s.name,
              path: s.name,
              isDir: true,
              size: 0,
            ))
        .toList();
    list.sort((RemoteEntry a, RemoteEntry b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  Future<String> download(String path, String name) async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_remote_');
    final File local = File('${dir.path}/${_sanitize(name)}');
    await _pool!.downloadToFile(_norm(path), local);
    if (!local.existsSync()) {
      throw Exception('다운로드에 실패했습니다');
    }
    return local.path;
  }
  @override
  Future<Uint8List?> readRange(String path, int offset, int length) async {
    final Smb2Pool? pool = _pool;
    if (pool == null) return null;
    try {
      return await pool.readFileRange(
        _norm(path),
        offset: offset,
        length: length,
      );
    } catch (_) {
      return null;
    }
  }


  @override
  Future<void> dispose() async {
    try {
      await _pool?.disconnect();
    } catch (_) {}
  }
}

RemoteClient buildRemoteClient({
  required String protocol,
  required String host,
  required int port,
  required String user,
  required String pass,
  required String root,
  bool seal = true,
  int smbVersion = 1,
}) {
  if (protocol == 'smb') {
    return Smb2RemoteClient(
      host: host,
      port: port,
      user: user,
      pass: pass,
      share: root,
      seal: seal,
      versionIndex: smbVersion,
    );
  }
  return FtpRemoteClient(
    host: host,
    port: port,
    user: user,
    pass: pass,
    root: root,
  );
}
