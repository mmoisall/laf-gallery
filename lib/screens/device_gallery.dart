import 'dart:io';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../data/folder_lists.dart';
import '../data/local_fs.dart';
import '../data/photos_repository.dart';
import '../widgets.dart' show ScrollChromeController;
import '../widgets/tab_stack.dart';
import 'gallery_mode_screen.dart';
import 'gallery_screen.dart';

/// 기기 사진(앨범)을 여는 화면을 한 곳에서 고른다.
///
/// 앨범 화면에서 앨범을 열 때 쓴다. 탐색기 갤모드는 로컬 저장소를 직접
/// 경로(direct)로 연결했을 때만 파일 경로를 읽을 수 있다. 그때는 앨범
/// 사진도 갤모드(미디어 파일만)로 열어 형식을 통일한다. SAF/미연결이면
/// 경로를 읽지 못하므로 MediaStore 기반 기기 사진 화면([GalleryScreen])으로
/// 대체한다(폴백).
///
/// 홈의 '메인갤러리'(기기 전체)는 예전처럼 MediaStore 기기 사진 화면을 쓰고
/// ([ExplorerTabRoot]의 devicePhotos 범위), '미디어 탐색기'가 미디어만 보는
/// 갤모드(deviceMedia 범위)를 맡는다.
bool canUseGalleryModeForDevicePhotos(LocalFsSource? src) =>
    src?.kind == 'direct';

/// 기기 사진 화면 하나를 만든다(전체 갤러리 또는 앨범 하나).
///
/// [folderPath]는 그 사진들이 실제로 있는 폴더 경로다(전체 갤러리면 로컬
/// 저장소 루트). 직접 경로로 읽을 수 있으면 그 폴더를 갤모드로 열고,
/// 아니면 [albumId]로 MediaStore를 뒤지는 [GalleryScreen]을 쓴다.
/// [name]은 폴백 화면의 앱바 제목으로만 쓴다.
Widget deviceGalleryScreen({
  Key? key,
  required ScrollChromeController chrome,
  String? albumId,
  String? name,
  String? folderPath,
}) {
  if (folderPath != null &&
      canUseGalleryModeForDevicePhotos(localSourceFromSettings())) {
    return GalleryModeScreen(
      key: key,
      chrome: chrome,
      startPath: folderPath,
      mediaOnly: true,
    );
  }
  return GalleryScreen(
    key: key,
    chrome: chrome,
    albumIds: albumId == null ? null : <String>[albumId],
    title: name,
  );
}

/// 기기 사진 갤러리를 탭 위에 쌓아 연다.
///
/// [albumId]가 없으면 전체 갤러리(로컬 저장소 루트)를 연다.
Future<void> openDeviceGallery(
  BuildContext context, {
  String? albumId,
  String? name,
}) async {
  // 앨범 id는 MediaStore 앨범 id라 경로가 아니다 — 첫 사진의 파일 경로에서
  // 부모 폴더를 뽑아야 갤모드로 열 수 있다.
  final String? folderPath = albumId == null
      ? localRootIdFromSettings()
      : await photoAlbumPath(albumId);
  if (!context.mounted) return;
  pushIntoTab(
    context,
    deviceGalleryScreen(
      chrome: ScrollChromeController(),
      albumId: albumId,
      name: name,
      folderPath: folderPath,
    ),
  );
}

/// 사진 앨범의 실제 폴더 경로(첫 사진의 부모 디렉터리). 못 찾으면 null.
Future<String?> photoAlbumPath(String albumId) async {
  try {
    final PhotosRepository repo = PhotosRepository();
    final PermissionState ps = await repo.requestPermission();
    if (!ps.isAuth) return null;
    await repo.loadPaths();
    final List<AssetPathEntity> paths = repo.pathsFor(<String>[albumId]);
    if (paths.isEmpty) return null;
    // 앨범 전체를 읽지 않고 첫 사진 한 장만 본다.
    final AssetEntity? first = await repo.coverOf(paths.first);
    if (first == null) return null;
    final File? file = await first.file;
    if (file == null || file.path.isEmpty) return null;
    final String parent = parentPath(file.path);
    return parent.isEmpty ? null : parent;
  } catch (_) {
    return null;
  }
}
