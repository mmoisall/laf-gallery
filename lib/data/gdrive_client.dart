import 'dart:io';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;

import 'gdrive_auth.dart';
import 'remote_client.dart';

/// Google Drive(v3) 원격 클라이언트.
///
/// - 경로는 **Drive 파일 ID**다(사람이 읽는 경로가 아니다). 빈 id는 루트
///   폴더([rootPath])를 뜻하고, 루트는 `'root'`(내 드라이브) 또는 설정한
///   폴더 ID다.
/// - 읽기 전용 권한(`drive.readonly`)만 쓴다.
/// - Google 문서/시트/슬라이드 같은 **구글 앱 문서는 원본 바이트가 없어**
///   내려받을 수 없으므로 [list]에서 뺀다([googleAppDocMimes]). 폴더는 남긴다.
///   (export로 변환해 받는 방법도 있지만 이 앱은 원본 파일만 다룬다.)
/// - Drive API의 미디어 다운로드는 `Range` 헤더를 받지 않으므로
///   [readRange]는 항상 null을 준다(호출측이 전체 다운로드로 넘어간다).
class GoogleDriveRemoteClient implements RemoteClient {
  /// 폴더를 나타내는 MIME 타입.
  static const String folderMime = 'application/vnd.google-apps.folder';

  /// 원본 바이트가 없어 그대로는 내려받을 수 없는 구글 앱 문서들.
  static const Set<String> googleAppDocMimes = <String>{
    'application/vnd.google-apps.document',
    'application/vnd.google-apps.spreadsheet',
    'application/vnd.google-apps.presentation',
    'application/vnd.google-apps.drawing',
    'application/vnd.google-apps.form',
    'application/vnd.google-apps.script',
    'application/vnd.google-apps.site',
    'application/vnd.google-apps.jam',
    'application/vnd.google-apps.map',
    'application/vnd.google-apps.fusiontable',
  };

  /// 인증 클라이언트를 만드는 함수. 실제 앱에서는 [GDriveAuth.restore]를 준다.
  final Future<AuthClient?> Function() auth;

  final String _rootId;

  /// 테스트 주입용 HTTP 클라이언트. 주면 인증 없이 이것으로 Drive를 부른다.
  final http.Client? _injected;

  drive.DriveApi? _api;

  GoogleDriveRemoteClient({
    required this.auth,
    String? rootId,
    http.Client? client,
  })  : _rootId = (rootId == null || rootId.trim().isEmpty)
            ? 'root'
            : rootId.trim(),
        _injected = client;

  @override
  String get rootPath => _rootId;

  Future<http.Client> _httpClient() async {
    final http.Client? injected = _injected;
    if (injected != null) return injected;
    final AuthClient? client = await auth();
    if (client == null) {
      throw Exception(
        'Google Drive에 연결되어 있지 않습니다. 서버 편집에서 Google 계정을 먼저 연결하세요.',
      );
    }
    return client;
  }

  Future<drive.DriveApi> _ensureApi() async {
    final drive.DriveApi? existing = _api;
    if (existing != null) return existing;
    final drive.DriveApi api = drive.DriveApi(await _httpClient());
    _api = api;
    return api;
  }

  @override
  Future<void> connect() async {
    // 목록/다운로드가 실제로 되는지 확인하는 가장 싼 호출(about)로 검증한다.
    final drive.DriveApi api = await _ensureApi();
    try {
      await api.about.get($fields: 'user');
    } on drive.ApiRequestError catch (e) {
      throw Exception(GDriveAuth.describeApiError(e));
    }
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final drive.DriveApi api = await _ensureApi();
    final String parent = _idFor(path);
    final List<RemoteEntry> out = <RemoteEntry>[];
    String? pageToken;
    try {
      do {
        final drive.FileList page = await api.files.list(
          q: "'${_escapeDriveId(parent)}' in parents and trashed = false",
          // 쓰지 않는 필드는 받지 않는다(RemoteEntry에는 수정 시각 자리가 없다).
          $fields: 'files(id,name,mimeType,size),nextPageToken',
          pageSize: 1000,
          pageToken: pageToken,
        );
        for (final drive.File f in page.files ?? const <drive.File>[]) {
          final RemoteEntry? entry = _toEntry(f);
          if (entry != null) out.add(entry);
        }
        pageToken = page.nextPageToken;
      } while (pageToken != null && pageToken.isNotEmpty);
    } on drive.ApiRequestError catch (e) {
      throw Exception(GDriveAuth.describeApiError(e));
    }
    out.sort(_compareEntries);
    return out;
  }

  /// Drive에는 "공유" 개념이 없다(내 드라이브 + 공유 드라이브가 한 목록에 온다).
  @override
  Future<List<RemoteEntry>> listShares() async => <RemoteEntry>[];

  @override
  Future<String> download(String path, String name) async {
    final drive.DriveApi api = await _ensureApi();
    final drive.Media media;
    try {
      final Object result = await api.files.get(
        _idFor(path),
        downloadOptions: drive.DownloadOptions.fullMedia,
      );
      if (result is! drive.Media) {
        throw Exception('Google Drive가 파일 본문을 주지 않았습니다: $path');
      }
      media = result;
    } on drive.ApiRequestError catch (e) {
      throw Exception(_downloadError(e));
    }

    final Directory dir = Directory.systemTemp.createTempSync('laf_remote_');
    final File local = File('${dir.path}/${sanitizeRemoteName(name)}');
    final IOSink sink = local.openWrite();
    try {
      await sink.addStream(media.stream);
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        local.deleteSync();
      } catch (_) {}
      throw Exception('Google Drive 다운로드에 실패했습니다: $e');
    }
    if (!local.existsSync()) {
      throw Exception('다운로드에 실패했습니다');
    }
    return local.path;
  }

  /// Drive API는 미디어 다운로드에 `Range`를 받지 않는다 → 항상 null.
  ///
  /// 호출측(헤더 확인 등)은 null을 보고 전체 다운로드로 넘어간다.
  @override
  Future<Uint8List?> readRange(String path, int offset, int length) async =>
      null;

  /// 인증 클라이언트는 [GDriveAuth]가 소유하므로 여기서 닫지 않는다(no-op).
  @override
  Future<void> dispose() async {}

  /// id는 Drive 파일 ID다. 빈 값은 설정한 루트 폴더를 뜻한다.
  String _idFor(String path) {
    final String id = path.trim();
    return id.isEmpty ? _rootId : id;
  }

  RemoteEntry? _toEntry(drive.File f) {
    final String id = f.id ?? '';
    final String name = f.name ?? '';
    if (id.isEmpty || name.isEmpty) return null;
    final String mime = f.mimeType ?? '';
    final bool isDir = mime == folderMime;
    // 구글 앱 문서(문서·시트 등)는 원본을 줄 수 없다 — 목록에서 뺀다.
    if (!isDir && googleAppDocMimes.contains(mime)) return null;
    return RemoteEntry(
      name: name,
      path: id,
      isDir: isDir,
      size: isDir ? 0 : (int.tryParse(f.size ?? '') ?? 0),
    );
  }

  /// Drive 쿼리 문자열용 이스케이프(`'`와 `\`).
  static String _escapeDriveId(String id) =>
      id.replaceAll('\\', r'\\').replaceAll("'", r"\'");

  /// 다운로드 실패를 원인별로 알아보기 쉽게 바꾼다.
  static String _downloadError(drive.ApiRequestError e) {
    if (e is drive.DetailedApiRequestError) {
      final String raw = '${e.message ?? ''} ${e.jsonResponse ?? ''}';
      if (raw.contains('fileNotDownloadable')) {
        return '이 파일은 원본을 내려받을 수 없습니다(구글 문서·시트·슬라이드 등).';
      }
      if (e.status == 404) {
        return 'Google Drive에서 파일을 찾지 못했습니다(삭제되었을 수 있습니다).';
      }
      if (e.status == 401) {
        return 'Google Drive 인증이 만료되었습니다. 설정에서 다시 연결하세요.';
      }
    }
    return 'Google Drive 다운로드에 실패했습니다: ${GDriveAuth.describeApiError(e)}';
  }

  static int _compareEntries(RemoteEntry a, RemoteEntry b) {
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }
}
