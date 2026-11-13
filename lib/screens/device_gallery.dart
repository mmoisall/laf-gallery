import 'package:flutter/material.dart';

import '../data/media_store_fs_source.dart';
import '../widgets.dart' show ScrollChromeController;
import '../widgets/tab_stack.dart';
import 'gallery_mode_screen.dart';

/// 기기 사진(앨범)을 로컬 탐색기와 같은 갤러리모드로 연다.
///
/// 화면은 [GalleryModeScreen] 하나만 쓰고, 소스만 MediaStore(사진·동영상
/// 권한)로 바꾼다. 전체 파일 접근 권한은 요구하지 않는다.
Widget deviceGalleryScreen({
  Key? key,
  required ScrollChromeController chrome,
  String? albumId,
  String? name,
}) {
  return GalleryModeScreen(
    key: key ?? ValueKey<String>('device:${albumId ?? ''}:${name ?? ''}'),
    chrome: chrome,
    source: MediaStoreFsSource(albumId: albumId),
    mediaOnly: true,
  );
}

/// 기기 사진 갤러리를 탭 위에 쌓아 연다.
Future<void> openDeviceGallery(
  BuildContext context, {
  String? albumId,
  String? name,
}) async {
  pushIntoTab(
    context,
    deviceGalleryScreen(
      chrome: ScrollChromeController(),
      albumId: albumId,
      name: name,
    ),
  );
}
