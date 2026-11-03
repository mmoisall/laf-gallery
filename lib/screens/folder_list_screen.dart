import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/folder_lists.dart';
import '../data/local_fs.dart';
import '../data/photos_repository.dart';
import '../widgets/entry_view.dart';
import '../data/settings_store.dart';

/// 홈 탭에서 여는 폴더 목록의 종류.
enum FolderListKind {
  /// 기기 갤러리(MediaStore)의 사진 폴더.
  photo,

  /// 아카이브(zip · 7z · cbz …)가 들어 있는 폴더.
  archive,
}

/// 사진 폴더 / 라이브러리(아카이브 폴더) 목록.
///
/// 홈 탭 안에서 열리고, 폴더를 고르면 [onPick]이 불린다(탐색기 탭의
/// 갤러리모드가 그 폴더를 연다).
class FolderListScreen extends StatefulWidget {
  final FolderListKind kind;

  /// 폴더를 골랐을 때(절대 경로, 이름).
  final void Function(String path, String name) onPick;

  /// 테스트용 로더(없으면 실제 스캔).
  final Future<List<MediaFolder>> Function()? loader;

  const FolderListScreen({
    super.key,
    required this.kind,
    required this.onPick,
    this.loader,
  });

  @override
  State<FolderListScreen> createState() => _FolderListScreenState();
}

class _FolderListScreenState extends State<FolderListScreen> {
  final PhotosRepository _photos = PhotosRepository();
  List<MediaFolder> _folders = <MediaFolder>[];
  bool _loading = true;
  String? _error;
  int _scanProgress = 0;

  bool get _isPhoto => widget.kind == FolderListKind.photo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _scanProgress = 0;
    });
    try {
      final List<MediaFolder> folders = await (widget.loader ?? _scan)();
      if (!mounted) return;
      setState(() {
        _folders = folders;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<List<MediaFolder>> _scan() async {
    if (_isPhoto) return photoFolders(_photos);
    return archiveFoldersFromSettings(
      onProgress: (int scanned, int found) {
        if (!mounted) return;
        setState(() => _scanProgress = scanned);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final SettingsStore s = SettingsStore.instance;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isPhoto ? tr('사진 폴더') : tr('라이브러리')),
        actions: <Widget>[
          IconButton(
            tooltip: tr('새로고침'),
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _loading
          ? Center(
              child: Text(
                _isPhoto
                    ? tr('사진 폴더를 찾는 중…')
                    : '${tr('아카이브를 찾는 중… (')}$_scanProgress${tr('개 폴더)')}',
              ),
            )
          : _error != null
              ? _info(_error!, showConnect: !_isPhoto)
              : _folders.isEmpty
                  ? _info(
                      _isPhoto ? tr('사진 폴더가 없습니다') : tr('아카이브가 없습니다'),
                      showConnect: !_isPhoto,
                    )
                  : EntryView(
                      mode: s.entryViewMode,
                      columns: s.entryColumns,
                      axis: s.galleryAxis == GalleryAxis.horizontal
                          ? Axis.horizontal
                          : Axis.vertical,
                      staggerKind: s.entryStaggerKind,
                      aspectTiles: s.galleryAspectTiles,
                      invertLabelOnBright: s.invertLabelOnBright,
                      onZoomIn: s.zoomInEntries,
                      onZoomOut: s.zoomOutEntries,
                      empty: const SizedBox.shrink(),
                      items: <EntryItem>[
                        for (final MediaFolder f in _folders)
                          EntryItem(
                            id: f.path,
                            title: f.name,
                            subtitle: '${f.itemCount}${tr('개')}',
                            group: parentPath(f.path),
                            thumb: Icon(
                              _isPhoto
                                  ? Icons.photo_album_outlined
                                  : Icons.folder_zip,
                              size: 40,
                            ),
                            onTap: () => widget.onPick(f.path, f.name),
                          ),
                      ],
                    ),
    );
  }

  Widget _info(String message, {required bool showConnect}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(message, textAlign: TextAlign.center),
            if (showConnect) ...<Widget>[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _connectStorage,
                child: Text(tr('전체 파일 접근 허용')),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _pickSafFolder,
                child: Text(tr('폴더 선택(SAF)')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _connectStorage() async {
    final bool ok = await DirectFsSource.requestAccess();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('저장소 접근이 허용되지 않았습니다'))),
      );
      return;
    }
    SettingsStore.instance.setFsSource('direct');
    await _load();
  }

  Future<void> _pickSafFolder() async {
    final LocalEntry? picked = await SafFsSource.open();
    if (!mounted || picked == null) return;
    SettingsStore.instance
        .setFsSource('saf', uri: picked.id, name: picked.name);
    await _load();
  }
}
