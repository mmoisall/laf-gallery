import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../data/albums_store.dart';
import '../data/app_text.dart';
import '../data/archive_scanner.dart';
import '../data/file_kinds.dart';
import '../data/folder_lists.dart';
import '../data/local_fs.dart';
import '../data/photos_repository.dart';
import '../widgets.dart' show ScrollChromeController;
import '../widgets/tab_stack.dart';
import 'book_preview_screen.dart';
import 'device_gallery.dart';
import 'gallery_mode_screen.dart';

/// 사진 접근 권한이 없을 때 [loadFolderCandidates]가 던진다.
class PhotoPermissionDenied implements Exception {
  const PhotoPermissionDenied();
}

/// 등록 화면에 나열할 폴더 후보 한 건.
class FolderCandidate {
  /// 사진이면 앨범 id, 라이브러리면 폴더/파일의 절대 경로.
  final String id;
  final String name;
  final int count;

  /// 라이브러리 후보가 폴더가 아니라 책 파일인가.
  final bool isFile;

  /// 파일 크기(바이트). 폴더 후보는 0.
  final int sizeBytes;

  /// 사진 폴더의 첫 사진(썸네일용). 라이브러리는 null.
  final Future<AssetEntity?>? cover;

  const FolderCandidate({
    required this.id,
    required this.name,
    required this.count,
    this.isFile = false,
    this.sizeBytes = 0,
    this.cover,
  });
}

/// 종류별 '등록 가능한 폴더' 후보를 읽는다.
///
/// - 사진: 기기 사진 앨범(권한 필요, 없으면 [PhotoPermissionDenied]).
/// - 라이브러리: 스캔된 아카이브 폴더.
Future<List<FolderCandidate>> loadFolderCandidates(CollectionKind kind) async {
  if (kind == CollectionKind.book) {
    final List<MediaFolder> folders = await archiveFoldersFromSettings();
    return <FolderCandidate>[
      for (final MediaFolder f in folders)
        FolderCandidate(id: f.path, name: f.name, count: f.itemCount),
    ];
  }
  final PhotosRepository repo = PhotosRepository();
  final PermissionState ps = await repo.requestPermission();
  if (!ps.isAuth) throw const PhotoPermissionDenied();
  await repo.loadPaths();
  final List<FolderCandidate> out = <FolderCandidate>[];
  for (final AssetPathEntity p in repo.albums) {
    // 이름이 없는 버킷(기기마다 생기는 빈 이름 앨범)은 고를 수 없으니 뺀다.
    if (p.name.trim().isEmpty) continue;
    final int count = await p.assetCountAsync;
    out.add(FolderCandidate(
      id: p.id,
      name: p.name,
      count: count,
      cover: p.getAssetListRange(start: 0, end: 1).then(
            (List<AssetEntity> l) => l.isEmpty ? null : l.first,
          ),
    ));
  }
  return out;
}

/// 라이브러리에 등록할 '책 파일' 후보를 읽는다.
///
/// 로컬 저장소를 재귀 스캔해 아카이브 파일(zip · cbz · rar · cbr · 7z · cb7 ·
/// pdf) 하나하나를 후보로 돌려준다. 폴더가 아니라 파일 자체를 등록하는 것이
/// 라이브러리의 기본 흐름이다.
///
/// - 로컬 소스가 연결돼 있지 않으면 [StateError]를 던진다.
Future<List<FolderCandidate>> loadBookFileCandidates({
  void Function(int scanned, int found)? onProgress,
}) async {
  final LocalFsSource? src = localSourceFromSettings();
  final String? rootId = localRootIdFromSettings();
  if (src == null || rootId == null) {
    throw StateError(tr('로컬 저장소를 먼저 연결하세요'));
  }
  final List<ArchiveFile> files = await scanArchives(
    src,
    rootId: rootId,
    onProgress: (int scanned, int found) => onProgress?.call(scanned, found),
  );
  return <FolderCandidate>[
    for (final ArchiveFile f in files)
      FolderCandidate(
        id: f.id,
        name: f.name,
        count: 1,
        isFile: true,
        sizeBytes: f.size,
      ),
  ];
}

/// 그 폴더를 갤모드로 열 수 있는가.
///
/// 갤모드는 로컬 저장소를 직접 경로(direct)로 볼 때만 폴더를 읽을 수 있다.
/// 경로를 못 찾았거나(권한 없음 등) SAF/미연결이면 기기 사진 화면으로 대체한다.
@visibleForTesting
bool canOpenFolderInGalleryMode(String? path, LocalFsSource? src) =>
    path != null && canUseGalleryModeForDevicePhotos(src);

/// 등록된 폴더/파일을 종류에 맞는 화면으로 연다.
///
/// - 라이브러리의 **책 파일**은 새 미리보기 화면([showBookPreview])으로.
/// - 라이브러리의 **폴더**는 탐색기 갤모드(미디어 파일만)로.
/// - 사진 앨범은 기기 사진 전체 진입점과 같은 규칙([openDeviceGallery])으로
///   연다 — 앨범의 실제 폴더 경로를 찾아 갤모드(미디어만)로, 경로를 못
///   찾거나(권한 없음 등) 직접 경로로 연결돼 있지 않으면 MediaStore를
///   뒤지는 기기 사진 화면으로 대체한다.
Future<void> openAlbumFolder(
  BuildContext context,
  CollectionKind kind, {
  required String id,
  required String name,
}) async {
  if (kind == CollectionKind.book) {
    if (AlbumsStore.forKind(kind).isFileEntry(id)) {
      await showBookPreview(context, path: id, name: name);
      return;
    }
    pushIntoTab(
      context,
      GalleryModeScreen(
        chrome: ScrollChromeController(),
        startPath: id,
        mediaOnly: true,
      ),
    );
    return;
  }
  // 사진 앨범도 기기 사진 전체와 같은 규칙으로 연다 — 로컬 저장소가 직접
  // 경로(direct)면 탐색기 갤모드(미디어만), 아니면 기존 기기 사진 화면.
  await openDeviceGallery(context, albumId: id, name: name);
}

/// 폴더/책 파일 등록/숨김/그룹 추가 화면.
///
/// - 라이브러리(kind=book)는 기본이 **책 파일** 목록이고, [foldersMode]로
///   아카이브가 든 폴더 목록으로도 열 수 있다(⋮ 메뉴에서 전환).
/// - 사진(kind=photo)은 기기 사진 앨범 목록만 보여준다.
/// - [selectMode]가 false(등록 화면): 행 탭 = 그 폴더/파일 열기,
///   트레일링 = 등록 토글 + 숨기기.
/// - [selectMode]가 true(그룹에 추가): 행 탭 = 그룹에 추가,
///   트레일링 아이콘 = 열기.
class AlbumFoldersScreen extends StatefulWidget {
  final CollectionKind kind;
  final bool selectMode;

  /// 그룹에 추가 모드일 때 대상 그룹 id.
  final String? groupId;

  /// 이미 그룹에 들어 있는 폴더 id 집합.
  final Set<String>? alreadyIn;

  /// 라이브러리(kind=book)에서 처음에 보여줄 목록.
  ///
  /// 기본 false = 책 파일(주 흐름), true = 아카이브가 든 폴더(하위 호환).
  final bool foldersMode;

  const AlbumFoldersScreen({
    super.key,
    required this.kind,
    this.selectMode = false,
    this.groupId,
    this.alreadyIn,
    this.foldersMode = false,
  });

  @override
  State<AlbumFoldersScreen> createState() => _AlbumFoldersScreenState();
}

class _AlbumFoldersScreenState extends State<AlbumFoldersScreen> {
  late final AlbumsStore _store = AlbumsStore.forKind(widget.kind);

  /// 라이브러리에서 '폴더 단위'로 볼지 여부([FolderCandidate.isFile]의 반대).
  late bool _folders = widget.foldersMode;

  @override
  void didUpdateWidget(AlbumFoldersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 같은 화면이 다른 모드로 다시 만들어지면 그 값을 따른다.
    if (oldWidget.foldersMode != widget.foldersMode) {
      _folders = widget.foldersMode;
    }
  }

  List<FolderCandidate> _candidates = <FolderCandidate>[];
  bool _loading = true;
  bool _denied = false;
  String? _error;
  bool _showHidden = false;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStore);
    _load();
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  /// 라이브러리에서 책 파일 단위로 보는 중인가(등록 UI의 기본 흐름).
  bool get _fileMode => widget.kind == CollectionKind.book && !_folders;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _denied = false;
      _error = null;
    });
    try {
      final List<FolderCandidate> list = _fileMode
          ? await loadBookFileCandidates()
          : await loadFolderCandidates(widget.kind);
      if (!mounted) return;
      setState(() {
        _candidates = list;
        _loading = false;
      });
    } on PhotoPermissionDenied {
      if (!mounted) return;
      setState(() {
        _denied = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is StateError ? e.message : '$e';
        _loading = false;
      });
    }
  }

  /// 라이브러리 목록을 책 파일 ↔ 폴더 단위로 바꾼다.
  void _toggleMode() {
    setState(() => _folders = !_folders);
    _load();
  }

  Future<void> _registerAll() async {
    final Set<String> hidden = _store.hiddenAlbumIds;
    await _store.addFolders(<AlbumFolder>[
      for (final FolderCandidate c in _candidates)
        if (!hidden.contains(c.id)) AlbumFolder(albumId: c.id, name: c.name),
    ]);
    if (mounted) {
      _toast(context, _fileMode ? tr('모든 책 파일을 등록했습니다') : tr('모든 폴더를 등록했습니다'));
    }
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final String title = switch ((widget.kind, _fileMode, widget.selectMode)) {
      (CollectionKind.book, true, true) => tr('책 파일 추가'),
      (CollectionKind.book, true, false) => tr('책 파일 등록'),
      (CollectionKind.book, false, true) => tr('폴더 추가'),
      (CollectionKind.book, false, false) => tr('라이브러리 폴더 등록'),
      (_, _, true) => tr('폴더 추가'),
      (_, _, false) => tr('폴더 등록'),
    };
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => popTab(context),
        ),
        title: Text(title),
        actions: <Widget>[
          PopupMenuButton<String>(
            onSelected: (String value) {
              if (value == 'hidden') {
                setState(() => _showHidden = !_showHidden);
              } else if (value == 'all') {
                _registerAll();
              } else if (value == 'mode') {
                _toggleMode();
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              CheckedPopupMenuItem<String>(
                value: 'hidden',
                checked: _showHidden,
                child: Text(tr('숨긴 폴더 보기')),
              ),
              if (widget.kind == CollectionKind.book)
                PopupMenuItem<String>(
                  value: 'mode',
                  child: Text(_fileMode ? tr('폴더 단위로 보기') : tr('책 파일 단위로 보기')),
                ),
              if (!widget.selectMode)
                PopupMenuItem<String>(
                  value: 'all',
                  child: Text(_fileMode ? tr('모든 책 파일 등록') : tr('모든 폴더 등록')),
                ),
            ],
          ),
        ],
      ),
      body: _loading
          ? Center(
              child: Text(switch ((widget.kind, _fileMode)) {
                (CollectionKind.book, true) => tr('책 파일을 찾는 중…'),
                (CollectionKind.book, false) => tr('아카이브 폴더를 찾는 중…'),
                _ => tr('앨범 목록 불러오는 중…'),
              }),
            )
          : _denied
              ? _permissionView()
              : _error != null
                  ? _message(tr('목록을 불러오지 못했습니다'), _error!, Icons.error_outline)
                  : _list(),
    );
  }

  Widget _permissionView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.photo_library_outlined, size: 56),
            const SizedBox(height: 16),
            Text(tr('사진 접근 권한이 필요합니다'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(tr('기기 사진 폴더를 보려면 권한을 허용해 주세요.'),
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.check),
              label: Text(tr('권한 허용')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(String title, String subtitle, IconData icon) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 48),
            const SizedBox(height: 16),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Widget _list() {
    final Set<String> hidden = _store.hiddenAlbumIds;
    final List<FolderCandidate> shown = _candidates.where((FolderCandidate c) {
      final bool h = hidden.contains(c.id);
      return _showHidden ? h : !h;
    }).toList();
    if (shown.isEmpty) {
      return _message(
        _fileMode
            ? (_showHidden ? tr('숨긴 파일이 없습니다') : tr('표시할 파일이 없습니다'))
            : (_showHidden ? tr('숨긴 폴더가 없습니다') : tr('표시할 폴더가 없습니다')),
        widget.kind == CollectionKind.book
            ? (_fileMode ? tr('책 파일을 찾지 못했습니다.') : tr('아카이브가 든 폴더가 없습니다.'))
            : tr('기기 사진 폴더를 찾지 못했습니다.'),
        Icons.folder_off_outlined,
      );
    }
    return ListView.builder(
      itemCount: shown.length,
      itemBuilder: (BuildContext context, int i) => _row(shown[i]),
    );
  }

  bool _inGroup(String albumId) {
    // 트리 어디든(하위 그룹 포함) 등록돼 있으면 '이미 그룹에 있음'으로 본다.
    if (_store.isRegistered(albumId)) return true;
    return widget.alreadyIn?.contains(albumId) ?? false;
  }

  /// 후보 한 줄 설명. 파일은 크기(없으면 '책 파일'), 폴더는 항목 수.
  String _subtitleOf(FolderCandidate c) {
    if (!c.isFile) return '${c.count}${tr('개')}';
    final String size = _sizeLabel(c.sizeBytes);
    return size.isEmpty ? tr('책 파일') : size;
  }

  Widget _row(FolderCandidate c) {
    final bool registered = _store.isRegistered(c.id);
    final bool inGroup = _inGroup(c.id);
    return ListTile(
      leading: SizedBox(width: 44, height: 44, child: _thumb(c)),
      title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(_subtitleOf(c)),
      trailing: widget.selectMode
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (inGroup)
                  Icon(Icons.check,
                      color: Theme.of(context).colorScheme.primary),
                IconButton(
                  tooltip: c.isFile ? tr('미리보기 열기') : tr('사진 열기'),
                  icon: const Icon(Icons.open_in_new, size: 20),
                  onPressed: () => openAlbumFolder(context, widget.kind,
                      id: c.id, name: c.name),
                ),
              ],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: _showHidden ? tr('숨김 해제') : tr('숨기기'),
                  icon: Icon(
                    _showHidden ? Icons.visibility : Icons.visibility_off,
                    size: 20,
                  ),
                  onPressed: () => _store.setHidden(c.id, !_showHidden),
                ),
                Checkbox(
                  value: registered,
                  onChanged: (bool? on) {
                    if (on == true) {
                      _store.addFolder(
                          AlbumFolder(albumId: c.id, name: c.name));
                    } else {
                      _store.remove(c.id);
                    }
                  },
                ),
              ],
            ),
      onTap: () {
        if (widget.selectMode) {
          final String? gid = widget.groupId;
          if (gid == null || inGroup) return;
          _store.addToGroup(gid, AlbumFolder(albumId: c.id, name: c.name));
          return;
        }
        openAlbumFolder(context, widget.kind, id: c.id, name: c.name);
      },
    );
  }

  Widget _thumb(FolderCandidate c) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    if (c.isFile) {
      // 책 파일은 표지를 뽑지 않고(스캔 비용) 종류 아이콘으로만 보여준다.
      return Icon(
        fileKindOf(c.name) == FileKind.book
            ? Icons.menu_book
            : Icons.insert_drive_file,
        size: 32,
        color: scheme.primary,
      );
    }
    if (c.cover == null) {
      return Icon(
        widget.kind == CollectionKind.book
            ? Icons.folder_zip
            : Icons.photo_album_outlined,
        size: 32,
        color: scheme.primary,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: FutureBuilder<AssetEntity?>(
        future: c.cover,
        builder: (BuildContext context, AsyncSnapshot<AssetEntity?> snap) {
          final AssetEntity? cover = snap.data;
          if (cover == null) {
            return const ColoredBox(
              color: Colors.black12,
              child: Icon(Icons.photo_library_rounded, size: 18),
            );
          }
          return AssetEntityImage(
            cover,
            isOriginal: false,
            thumbnailSize: const ThumbnailSize.square(120),
            fit: BoxFit.cover,
          );
        },
      ),
    );
  }
}

/// 파일 크기 한 줄(예: '12.3 MB'). 0 이하면 빈 문자열.
String _sizeLabel(int bytes) {
  if (bytes <= 0) return '';
  const List<String> units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  double v = bytes.toDouble();
  int i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  if (i == 0) return '${v.toInt()} ${units[i]}';
  return '${v.toStringAsFixed(1)} ${units[i]}';
}
