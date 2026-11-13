import 'dart:io';
import 'dart:typed_data';

import 'package:photo_manager/photo_manager.dart';

import 'app_text.dart';
import 'local_fs.dart';
import 'archive_utils.dart';

/// MediaStore(사진·동영상)만 읽는 [LocalFsSource].
///
/// 갤러리모드 화면은 그대로 재사용하고, 소스만 바꿔 전체 파일 접근
/// (`MANAGE_EXTERNAL_STORAGE`) 없이 미디어 접근 권한만 쓴다.
class MediaStoreFsSource implements LocalFsSource {
  final String? albumId;
  final List<LocalEntry> _cache = <LocalEntry>[];
  bool _loaded = false;

  MediaStoreFsSource({this.albumId});

  @override
  String get kind => 'media';

  @override
  String get rootLabel => albumId == null ? tr('기기 사진 전체') : tr('앨범');

  @override
  bool get canMutate => false;

  Future<PermissionState> _permission() =>
      PhotoManager.requestPermissionExtend();

  Future<void> _ensure() async {
    if (_loaded) return;
    final PermissionState ps = await _permission();
    if (!ps.isAuth) {
      throw StateError(tr('사진·동영상 접근 권한이 필요합니다'));
    }
    final List<AssetPathEntity> paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      onlyAll: albumId == null,
      filterOption: FilterOptionGroup(
        orders: <OrderOption>[
          OrderOption(type: OrderOptionType.updateDate, asc: false),
        ],
      ),
    );
    AssetPathEntity? path;
    if (albumId == null) {
      for (final AssetPathEntity p in paths) {
        if (p.isAll) path = p;
      }
      path ??= paths.isEmpty ? null : paths.first;
    } else {
      for (final AssetPathEntity p in paths) {
        if (p.id == albumId) path = p;
      }
    }
    if (path == null) {
      _loaded = true;
      return;
    }
    int page = 0;
    while (true) {
      final List<AssetEntity> assets = await path.getAssetListPaged(
        page: page,
        size: 500,
      );
      if (assets.isEmpty) break;
      for (final AssetEntity a in assets) {
        final File? file = await a.file;
        if (file == null || file.path.isEmpty) continue;
        _cache.add(
          LocalEntry(
            name: (a.title ?? '').isEmpty ? baseName(file.path) : a.title!,
            id: file.path,
            isDir: false,
            mtimeMs: a.modifiedDateTime.millisecondsSinceEpoch,
          ),
        );
      }
      if (assets.length < 500) break;
      page++;
    }
    _loaded = true;
  }

  @override
  Future<List<LocalEntry>> list(String id) async {
    await _ensure();
    return List<LocalEntry>.unmodifiable(_cache);
  }

  @override
  Future<String> readToCache(String id, String name) async => id;

  @override
  Future<List<LocalEntry>> search(
    String rootId,
    String query, {
    int limit = 300,
  }) async {
    await _ensure();
    final String q = query.trim().toLowerCase();
    if (q.isEmpty) return const <LocalEntry>[];
    return <LocalEntry>[
      for (final LocalEntry e in _cache)
        if (e.name.toLowerCase().contains(q)) e,
    ].take(limit).toList(growable: false);
  }

  @override
  Future<void> rename(String id, bool isDir, String newName) =>
      throw UnsupportedError(tr('사진 목록에서는 이름을 바꿀 수 없습니다'));

  @override
  Future<void> delete(String id, bool isDir) =>
      throw UnsupportedError(tr('사진 목록에서는 삭제할 수 없습니다'));

  @override
  Future<void> createDir(String parentId, String name) =>
      throw UnsupportedError(tr('사진 목록에서는 폴더를 만들 수 없습니다'));

  @override
  Future<Uint8List?> readRange(String id, int offset, int length) async => null;

  @override
  Future<Uint8List?> thumbBytes(String id, {int size = 400}) async => null;

  @override
  Future<void> move(String id, bool isDir, String destDirId) =>
      throw UnsupportedError(tr('사진 목록에서는 이동할 수 없습니다'));

  @override
  Future<void> copy(String id, bool isDir, String destDirId) =>
      throw UnsupportedError(tr('사진 목록에서는 복사할 수 없습니다'));

  @override
  void dispose() => _cache.clear();
}
