import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../data/albums_store.dart';
import '../data/folder_lists.dart';
import '../data/photos_repository.dart';
import '../widgets.dart' show ScrollChromeController;
import '../widgets/tab_stack.dart';
import 'gallery_mode_screen.dart';
import 'gallery_screen.dart';

/// 사진 접근 권한이 없을 때 [loadFolderCandidates]가 던진다.
class PhotoPermissionDenied implements Exception {
  const PhotoPermissionDenied();
}

/// 등록 화면에 나열할 폴더 후보 한 건.
class FolderCandidate {
  /// 사진이면 앨범 id, 라이브러리면 폴더의 절대 경로.
  final String id;
  final String name;
  final int count;

  /// 사진 폴더의 첫 사진(썸네일용). 라이브러리는 null.
  final Future<AssetEntity?>? cover;

  const FolderCandidate({
    required this.id,
    required this.name,
    required this.count,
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

/// 등록된 폴더를 종류에 맞는 갤러리로 연다.
void openAlbumFolder(
  BuildContext context,
  CollectionKind kind, {
  required String id,
  required String name,
}) {
  if (kind == CollectionKind.book) {
    pushIntoTab(
      context,
      GalleryModeScreen(chrome: ScrollChromeController(), startPath: id),
    );
    return;
  }
  pushIntoTab(
    context,
    GalleryScreen(
      chrome: ScrollChromeController(),
      albumIds: <String>[id],
      title: name,
    ),
  );
}

/// 폴더 등록/숨김/그룹 추가 화면.
///
/// - [selectMode]가 false(등록 화면): 행 탭 = 그 폴더 사진 열기,
///   트레일링 = 등록 토글 + 숨기기.
/// - [selectMode]가 true(그룹에 추가): 행 탭 = 그룹에 추가,
///   트레일링 아이콘 = 사진 열기.
class AlbumFoldersScreen extends StatefulWidget {
  final CollectionKind kind;
  final bool selectMode;

  /// 그룹에 추가 모드일 때 대상 그룹 id.
  final String? groupId;

  /// 이미 그룹에 들어 있는 폴더 id 집합.
  final Set<String>? alreadyIn;

  const AlbumFoldersScreen({
    super.key,
    required this.kind,
    this.selectMode = false,
    this.groupId,
    this.alreadyIn,
  });

  @override
  State<AlbumFoldersScreen> createState() => _AlbumFoldersScreenState();
}

class _AlbumFoldersScreenState extends State<AlbumFoldersScreen> {
  late final AlbumsStore _store = AlbumsStore.forKind(widget.kind);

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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _denied = false;
      _error = null;
    });
    try {
      final List<FolderCandidate> list =
          await loadFolderCandidates(widget.kind);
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

  Future<void> _registerAll() async {
    final Set<String> hidden = _store.hiddenAlbumIds;
    await _store.addFolders(<AlbumFolder>[
      for (final FolderCandidate c in _candidates)
        if (!hidden.contains(c.id)) AlbumFolder(albumId: c.id, name: c.name),
    ]);
    if (mounted) _toast(context, '모든 폴더를 등록했습니다');
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final String title = widget.selectMode
        ? '폴더 추가'
        : (widget.kind == CollectionKind.book ? '라이브러리 폴더 등록' : '폴더 등록');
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
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              CheckedPopupMenuItem<String>(
                value: 'hidden',
                checked: _showHidden,
                child: const Text('숨긴 폴더 보기'),
              ),
              if (!widget.selectMode)
                const PopupMenuItem<String>(
                  value: 'all',
                  child: Text('모든 폴더 등록'),
                ),
            ],
          ),
        ],
      ),
      body: _loading
          ? Center(
              child: Text(widget.kind == CollectionKind.book
                  ? '아카이브 폴더를 찾는 중…'
                  : '앨범 목록 불러오는 중…'),
            )
          : _denied
              ? _permissionView()
              : _error != null
                  ? _message('폴더를 불러오지 못했습니다', _error!, Icons.error_outline)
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
            const Text('사진 접근 권한이 필요합니다',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('기기 사진 폴더를 보려면 권한을 허용해 주세요.',
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.check),
              label: const Text('권한 허용'),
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
        _showHidden ? '숨긴 폴더가 없습니다' : '표시할 폴더가 없습니다',
        widget.kind == CollectionKind.book
            ? '아카이브가 든 폴더가 없습니다.'
            : '기기 사진 폴더를 찾지 못했습니다.',
        Icons.folder_off_outlined,
      );
    }
    return ListView.builder(
      itemCount: shown.length,
      itemBuilder: (BuildContext context, int i) => _row(shown[i]),
    );
  }

  bool _inGroup(String albumId) {
    final String? gid = widget.groupId;
    if (gid == null) {
      return widget.alreadyIn?.contains(albumId) ?? false;
    }
    for (final AlbumNode n in _store.items) {
      if (n is AlbumGroup && n.id == gid) {
        return n.children.any((AlbumFolder f) => f.albumId == albumId);
      }
    }
    return false;
  }

  Widget _row(FolderCandidate c) {
    final bool registered = _store.isRegistered(c.id);
    final bool inGroup = _inGroup(c.id);
    return ListTile(
      leading: SizedBox(width: 44, height: 44, child: _thumb(c)),
      title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${c.count}개'),
      trailing: widget.selectMode
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (inGroup)
                  Icon(Icons.check,
                      color: Theme.of(context).colorScheme.primary),
                IconButton(
                  tooltip: '사진 열기',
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
                  tooltip: _showHidden ? '숨김 해제' : '숨기기',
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
