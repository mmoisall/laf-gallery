import 'dart:async';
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
/// - [readRange]는 `Range: bytes=…`로 미디어 일부만 받는다(헤더 확인 등).
///   서버가 Range를 무시(200)하거나 응답이 실패하면 null을 준다.
/// - [thumbnail]은 `thumbnailLink`가 주는 **작은 미리보기**를 받는다(원본을
///   통째로 내려받지 않게). 링크가 없거나 실패하면 null(호출측이 전체
///   다운로드로 폴백).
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

  /// 최초 [_ensureApi]가 만든 Future(동시 호출이 같은 Future를 공유한다).
  ///
  /// 그래서 토큰 복원(`auth()`)이 최초 한 번만 불린다.
  Future<drive.DriveApi>? _apiFuture;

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

  /// 인증 클라이언트를 얻는다(주입 [_injected]가 있으면 그것).
  ///
  /// 반환된 클라이언트의 **소유권은 이 클래스에 없다** — 주입 클라이언트도,
  /// `auth()`(=[GDriveAuth.restore])가 준 공유 캐시 클라이언트도 여기서 닫지
  /// 않는다([dispose] 참고). 캐시 클라이언트의 수명은 [GDriveAuth]가 쥔다.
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

  /// Drive API 핸들. 최초 한 번만 만들고, 동시 호출은 같은 Future를 공유한다.
  Future<drive.DriveApi> _ensureApi() {
    final drive.DriveApi? existing = _api;
    if (existing != null) return Future<drive.DriveApi>.value(existing);
    final Future<drive.DriveApi>? pending = _apiFuture;
    if (pending != null) return pending;
    final Future<drive.DriveApi> created = _createApi();
    _apiFuture = created;
    // 실패하면 다음 호출에서 다시 시도할 수 있게 진행 표시를 비운다.
    unawaited(created.then((drive.DriveApi _) {}, onError: (Object _) {
      if (identical(_apiFuture, created)) _apiFuture = null;
    }));
    return created;
  }

  Future<drive.DriveApi> _createApi() async {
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

  /// 미디어 일부만 `Range` 헤더로 받는다(헤더 확인/앞부분 읽기용).
  ///
  /// - `206 Partial Content`면 그 바이트. `200`이면 서버가 Range를 무시한
  ///   것이므로 null(호출측이 전체 다운로드로 넘어간다).
  /// - `416`/`404`/`403` 등이나 예외도 null.
  @override
  Future<Uint8List?> readRange(String path, int offset, int length) async {
    if (length <= 0) return null;
    try {
      final http.Client client = await _httpClient();
      final Uri uri = Uri.https(
        'www.googleapis.com',
        '/drive/v3/files/${Uri.encodeComponent(_idFor(path))}',
        <String, String>{'alt': 'media'},
      );
      final http.Request request = http.Request('GET', uri)
        ..headers['Range'] = 'bytes=$offset-${offset + length - 1}';
      final http.StreamedResponse response = await client.send(request);
      if (response.statusCode != 206) {
        await response.stream.drain<void>();
        return null;
      }
      final BytesBuilder builder = BytesBuilder(copy: false);
      await for (final List<int> chunk in response.stream) {
        builder.add(chunk);
      }
      final Uint8List bytes = builder.takeBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  /// [drive.File.thumbnailLink]가 주는 작은 미리보기를 받는다.
  ///
  /// 원본을 통째로 내려받지 않고 타일용 이미지를 바로 받기 위해 쓴다.
  /// - 링크가 없거나 요청이 실패하면 null(호출측이 전체 다운로드로 폴백).
  /// - 결과가 비었거나 [_maxThumbBytes]를 넘으면(원본을 준 경우 등) null.
  @override
  Future<Uint8List?> thumbnail(String path, {int size = 400}) async {
    try {
      final drive.DriveApi api = await _ensureApi();
      final Object result = await api.files.get(
        _idFor(path),
        $fields: 'thumbnailLink',
      );
      if (result is! drive.File) return null;
      final String? link = result.thumbnailLink;
      if (link == null || link.isEmpty) return null;
      final http.Client client = await _httpClient();
      final http.Response response =
          await client.get(Uri.parse(_sizedThumbLink(link, size)));
      if (response.statusCode != 200) return null;
      final Uint8List bytes = response.bodyBytes;
      if (bytes.isEmpty || bytes.length > _maxThumbBytes) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// 썸네일로 받아도 되는 최대 크기(이보다 크면 원본을 준 것으로 본다).
  static const int _maxThumbBytes = 200 * 1024;

  /// `thumbnailLink`의 `=sNNN` 크기 지정을 원하는 값으로 바꾼다(없으면 붙인다).
  static String _sizedThumbLink(String link, int size) {
    final int s = size < 1 ? 400 : size;
    final RegExp re = RegExp(r'=s\d+');
    if (re.hasMatch(link)) return link.replaceFirst(re, '=s$s');
    return '$link=s$s';
  }

  /// 아무것도 닫지 않는다.
  ///
  /// 인증 클라이언트(주입 `client` 또는 `auth()`=[GDriveAuth.restore]가 준
  /// 공유 캐시 클라이언트)를 여기서 닫으면, 다른 화면이 함께 쓰는 클라이언트가
  /// 죽는다. 수명은 [GDriveAuth]가 쥐고 [GDriveAuth.dispose]가 닫는다.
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
