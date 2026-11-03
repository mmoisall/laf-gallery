import 'dart:io';

import 'package:photo_manager/photo_manager.dart';

import 'archive_scanner.dart';
import 'local_fs.dart';
import 'photos_repository.dart';

/// 저장소 안의 폴더 한 건(사진 또는 아카이브가 들어있는).
class MediaFolder {
  final String name; // 폴더 이름
  final String path; // 절대 경로(예: /storage/emulated/0/DCIM/Camera)
  final int itemCount; // 그 폴더의 사진/아카이브 개수
  final String kind; // 'photo' | 'archive'

  const MediaFolder({
    required this.name,
    required this.path,
    required this.itemCount,
    required this.kind,
  });

  @override
  String toString() => 'MediaFolder($kind, $name, $path, $itemCount)';
}

/// 꼬리 구분자(`/`, `\`)를 반복 제거한다. 경로 전체가 구분자면 빈 문자열.
String _trimTrailing(String path) =>
    path.replaceFirst(RegExp(r'[\\/]+$'), '');

/// 마지막 경로 구분자 위치(`/`와 `\` 중 뒤쪽). 없으면 -1.
int _lastSeparator(String path) {
  final int slash = path.lastIndexOf('/');
  final int back = path.lastIndexOf('\\');
  return slash > back ? slash : back;
}

/// 경로에서 마지막 폴더 이름을 뽑는다(`/a/b/c` → `c`).
String folderName(String path) {
  final String trimmed = _trimTrailing(path);
  if (trimmed.isEmpty) return '';
  final int idx = _lastSeparator(trimmed);
  return idx < 0 ? trimmed : trimmed.substring(idx + 1);
}

/// 경로의 부모 경로를 뽑는다(`/a/b/c` → `/a/b`). 루트면 빈 문자열.
String parentPath(String path) {
  final String trimmed = _trimTrailing(path);
  if (trimmed.isEmpty) return '';
  final int idx = _lastSeparator(trimmed);
  if (idx <= 0) return '';
  return _trimTrailing(trimmed.substring(0, idx));
}

/// `(경로, 개수)` 후보들을 '사진 폴더' 목록으로 병합한다.
///
/// - 같은 경로는 하나로 합치고 [MediaFolder.itemCount]를 더한다.
/// - `itemCount <= 0`인 항목은 제외한다.
/// - 첫 등장 순서를 유지한다.
///
/// [photoFolders]의 플랫폼 의존 부분과 분리한 순수 함수다.
List<MediaFolder> mergePhotoFolders(Iterable<MediaFolder> folders) {
  final Map<String, MediaFolder> byPath = <String, MediaFolder>{};
  for (final MediaFolder f in folders) {
    if (f.itemCount <= 0) continue;
    final MediaFolder? prev = byPath[f.path];
    byPath[f.path] = MediaFolder(
      name: f.name,
      path: f.path,
      itemCount: (prev?.itemCount ?? 0) + f.itemCount,
      kind: 'photo',
    );
  }
  return byPath.values.toList();
}

/// 기기 갤러리(MediaStore) 앨범들을 '사진 폴더'로 바꿔 돌려준다.
///
/// - [PhotosRepository]로 앨범 목록을 얻고, 각 앨범의 첫 항목 파일 경로에서
///   폴더 경로(부모 디렉터리)를 뽑는다.
/// - 경로를 얻지 못한 앨범은 건너뛴다.
/// - 같은 경로가 중복되면 하나로 합치고 `itemCount`를 더한다([mergePhotoFolders]).
/// - 이름은 폴더 이름(경로의 마지막 세그먼트)을 쓴다.
/// - `itemCount`가 0인 항목은 제외한다.
/// - 플랫폼/권한 문제로 개별 앨범 조회가 실패하면 그 앨범은 건너뛴다.
Future<List<MediaFolder>> photoFolders(PhotosRepository repo) async {
  await repo.loadPaths();

  final List<MediaFolder> raw = <MediaFolder>[];
  for (final AssetPathEntity album in repo.albums) {
    try {
      final List<AssetEntity> first =
          await album.getAssetListPaged(page: 0, size: 1);
      if (first.isEmpty) continue;

      File? file = await first.first.file;
      file ??= await first.first.originFile;
      if (file == null || file.path.isEmpty) continue;

      final String parent = parentPath(file.path);
      if (parent.isEmpty) continue;

      final int count = await album.assetCountAsync;
      raw.add(MediaFolder(
        name: folderName(parent),
        path: parent,
        itemCount: count,
        kind: 'photo',
      ));
    } catch (_) {
      // 플랫폼/권한 문제 — 이 앨범은 건너뛴다.
      continue;
    }
  }
  return mergePhotoFolders(raw);
}

/// 로컬 저장소 설정으로 아카이브 폴더 목록을 스캔해 돌려준다.
///
/// [folder_list_screen]의 '라이브러리' 목록과 라이브러리 앨범의 폴더 등록
/// 화면이 같은 스캔을 쓰도록 한 곳에 모은다.
///
/// - 로컬 소스가 연결돼 있지 않으면 [StateError]를 던진다.
Future<List<MediaFolder>> archiveFoldersFromSettings({
  void Function(int scanned, int found)? onProgress,
}) async {
  final LocalFsSource? src = localSourceFromSettings();
  final String? rootId = localRootIdFromSettings();
  if (src == null || rootId == null) {
    throw StateError('로컬 저장소를 먼저 연결하세요');
  }
  final List<ArchiveFile> files = await scanArchives(
    src,
    rootId: rootId,
    onProgress: (int scanned, int found) => onProgress?.call(scanned, found),
  );
  return archiveFolders(files);
}

/// 아카이브 파일들을 부모 폴더별로 묶어 돌려준다.
///
/// - 각 파일의 `id`(경로)에서 부모 경로를 뽑아 그룹핑한다.
/// - 이름은 부모 폴더의 마지막 세그먼트.
/// - `itemCount`는 그 폴더의 아카이브 개수.
/// - 부모 경로를 얻지 못한 파일은 제외한다.
List<MediaFolder> archiveFolders(List<ArchiveFile> files) {
  final Map<String, int> counts = <String, int>{};
  for (final ArchiveFile f in files) {
    final String parent = parentPath(f.id);
    if (parent.isEmpty) continue;
    counts[parent] = (counts[parent] ?? 0) + 1;
  }
  return counts.entries
      .map((MapEntry<String, int> e) => MediaFolder(
            name: folderName(e.key),
            path: e.key,
            itemCount: e.value,
            kind: 'archive',
          ))
      .toList();
}
