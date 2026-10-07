import 'package:flutter/material.dart';

import '../data/gallery_request.dart';
import '../data/local_fs.dart';
import '../data/net_fs_source.dart';
import '../data/network_store.dart';
import '../data/settings_store.dart';
import '../widgets.dart';
import 'device_gallery.dart';
import 'gallery_mode_screen.dart';

/// 탐색기 탭의 뿌리.
///
/// 갤러리모드 고정이다. 범위(scope)에 따라
/// - [GalleryScope.devicePhotos] → 기기 사진 갤러리(로컬 저장소가 직접
///   경로로 연결돼 있으면 갤모드(미디어만), 아니면 기기 사진 화면)
/// - [GalleryScope.folder] → 폴더 갤러리모드
/// - [GalleryScope.network] → SMB/FTP 서버 갤러리모드
/// 를 보여준다. 홈에서 새 위치 요청이 오면 셸이 이 위젯을 새로 만들어
/// 갈아끼운다.
class ExplorerTabRoot extends StatefulWidget {
  final ScrollChromeController chrome;

  /// 처음 열 범위(없으면 설정의 기본 화면).
  final GalleryRequest? initial;

  const ExplorerTabRoot({
    super.key,
    required this.chrome,
    this.initial,
  });

  @override
  State<ExplorerTabRoot> createState() => _ExplorerTabRootState();
}

class _ExplorerTabRootState extends State<ExplorerTabRoot> {
  late GalleryScope _scope;
  String? _path;

  /// 네트워크 범위일 때 쓰는 소스(이 화면이 소유하고 dispose한다).
  NetFsSource? _netSource;

  @override
  void initState() {
    super.initState();
    final GalleryRequest request =
        widget.initial ?? _defaultRequest();
    _scope = request.scope;
    _path = request.path;
    if (_scope == GalleryScope.network && _path != null) {
      final SavedServer? server = _serverById(_path!);
      if (server != null) _netSource = NetFsSource(server);
    }
  }

  SavedServer? _serverById(String id) {
    for (final SavedServer s in NetworkStore.instance.servers) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  void dispose() {
    _netSource?.dispose();
    super.dispose();
  }

  GalleryRequest _defaultRequest() {
    final SettingsStore s = SettingsStore.instance;
    if (s.explorerRootMode == ExplorerRootMode.devicePhotos) {
      return const GalleryRequest.devicePhotos();
    }
    if (s.explorerRootMode == ExplorerRootMode.lastView) {
      final List<String> ids = s.explorerLastPathIds;
      if (ids.isNotEmpty) return GalleryRequest.folder(ids.last);
    }
    return GalleryRequest.folder(localRootIdFromSettings());
  }

  @override
  Widget build(BuildContext context) {
    if (_scope == GalleryScope.devicePhotos) {
      // 기기 사진도 탐색기 기본 화면과 같은 규칙으로 그린다 —
      // 로컬 저장소가 직접 경로(direct)면 갤모드(미디어만), 아니면
      // MediaStore 기반 기기 사진 화면(폴백). 설정이 바뀌면 바로 따라간다.
      return ListenableBuilder(
        listenable: SettingsStore.instance,
        builder: (BuildContext context, Widget? _) => deviceGalleryScreen(
          key: const ValueKey<String>('device-photos'),
          chrome: widget.chrome,
          folderPath: localRootIdFromSettings(),
        ),
      );
    }
    if (_scope == GalleryScope.network) {
      final NetFsSource? src = _netSource;
      if (src == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('네트워크')),
          body: const Center(child: Text('서버를 찾을 수 없습니다')),
        );
      }
      return GalleryModeScreen(
        key: ValueKey<String>('net:${_path ?? ''}'),
        chrome: widget.chrome,
        source: src,
        startPath: '',
      );
    }
    final String? root = _path ?? localRootIdFromSettings();
    return GalleryModeScreen(
      key: ValueKey<String>('folder:${root ?? ''}'),
      chrome: widget.chrome,
      startPath: root,
    );
  }
}
