import 'dart:io';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../data/albums_store.dart';
import '../data/app_text.dart';
import '../data/archive_utils.dart' show naturalCompare;
import '../data/cover_cache.dart';
import '../data/file_kinds.dart';
import '../data/local_fs.dart';
import '../data/photos_repository.dart';
import '../data/settings_store.dart';
import '../data/thumb_cache.dart';
import '../widgets.dart' show ScrollChromeController;
import '../widgets/entry_chrome.dart';
import '../widgets/entry_view.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'album_folders_screen.dart';

/// 앨범(사진 폴더) / 라이브러리(책 폴더)의 최상위 화면.
///
/// 갤러리모드와 같은 느낌으로 그린다: 타일 크기(줌) · 내부 스택(앞/뒤로가기) ·
/// 하단 툴바. 그룹을 타고 들어가면 하위 그룹까지 볼 수 있다(트리).
/// 홈 탭 안에 push된다.
class AlbumsScreen extends StatefulWidget {
  final CollectionKind kind;

  const AlbumsScreen({super.key, this.kind = CollectionKind.photo});

  @override
  State<AlbumsScreen> createState() => _AlbumsScreenState();
}

/// 화면이 서 있는 위치 한 칸(루트 또는 그룹).
class _Crumb {
  /// null이면 루트(등록 목록).
  final String? groupId;
  final String name;

  const _Crumb(this.groupId, this.name);
}

/// 그룹 이동 메뉴에 쓰는 선택지 한 건.
class _GroupChoice {
  final String id;
  final String label;

  const _GroupChoice(this.id, this.label);
}

/// 그룹 콜라주 한 칸에 쓸 표지.
///
/// 사진 앨범이면 [asset], 라이브러리 책(파일/폴더)이면 [path](표지 이미지
/// 파일 경로)를 쓴다. 둘 다 null이면 표시할 표지가 없다는 뜻이다.
class _Cover {
  final AssetEntity? asset;
  final String? path;

  const _Cover({this.asset, this.path});

  bool get isEmpty => asset == null && path == null;
}

class _AlbumsScreenState extends State<AlbumsScreen> {
  late final AlbumsStore _store = AlbumsStore.forKind(widget.kind);
  final ScrollChromeController _chrome = ScrollChromeController();

  /// 방문 기록(0 = 루트). 그룹으로 들어가면 뒤에 붙는다.
  late final List<_Crumb> _nav = <_Crumb>[
    _Crumb(null, collectionTitle(widget.kind)),
  ];
  int _navIndex = 0;

  bool _searching = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  /// true = 이름순, false = 등록순.
  bool _sortByName = false;

  TabStack? _tabStack;

  /// 폴더별 첫 아카이브 표지 캐시(라이브러리).
  final Map<String, Future<String?>> _bookCovers = <String, Future<String?>>{};

  /// 앨범별 첫 사진 캐시(사진).
  final Map<String, Future<AssetEntity?>> _photoCovers =
      <String, Future<AssetEntity?>>{};

  /// 그룹별 콜라주 표지 캐시(2x2). 그룹 id + 자식 구성으로 키를 잡는다.
  final Map<String, Future<List<_Cover>>> _groupCovers =
      <String, Future<List<_Cover>>>{};

  PhotosRepository? _repo;
  Future<void>? _repoLoad;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (!identical(stack, _tabStack)) {
      if (_tabStack?.interceptBack == _interceptBack) {
        _tabStack!.interceptBack = null;
      }
      if (_tabStack?.interceptForward == _interceptForward) {
        _tabStack!.interceptForward = null;
      }
      _tabStack = stack;
      stack?.interceptBack = _interceptBack;
      stack?.interceptForward = _interceptForward;
    }
  }

  @override
  void dispose() {
    if (_tabStack?.interceptBack == _interceptBack) {
      _tabStack!.interceptBack = null;
    }
    if (_tabStack?.interceptForward == _interceptForward) {
      _tabStack!.interceptForward = null;
    }
    _searchCtrl.dispose();
    _chrome.dispose();
    super.dispose();
  }

  /// 안드로이드 뒤로가기를 먼저 가로채 내부 그룹 스택을 되돌린다.
  bool _interceptBack() => _back();

  /// 하드웨어 앞으로가기를 가로채 내부 그룹 스택을 앞으로 되돌린다.
  bool _interceptForward() {
    if (!_canForward) return false;
    _forward();
    return true;
  }

  // --- 이동 ---------------------------------------------------------------

  _Crumb get _current => _nav[_navIndex];

  bool get _canBack => _navIndex > 0;
  bool get _canForward => _navIndex < _nav.length - 1;

  bool _back() {
    if (!_canBack) return false;
    setState(() => _navIndex -= 1);
    return true;
  }

  void _forward() {
    if (!_canForward) return;
    setState(() => _navIndex += 1);
  }

  void _goTo(int index) {
    if (index < 0 || index >= _nav.length || index == _navIndex) return;
    setState(() => _navIndex = index);
  }

  void _backOrPop() {
    if (!_back()) popTab(context);
  }

  /// 그룹으로 들어간다. 뒤로 간 상태에서 새로 들어가면 앞으로 기록은 지운다.
  void _enterGroup(AlbumGroup g) {
    setState(() {
      if (_navIndex < _nav.length - 1) {
        _nav.removeRange(_navIndex + 1, _nav.length);
      }
      _nav.add(_Crumb(g.id, g.name));
      _navIndex = _nav.length - 1;
    });
  }

  /// 현재 위치(루트 또는 그룹)의 자식 목록.
  List<AlbumNode> get _here {
    final String? gid = _current.groupId;
    if (gid == null) return _store.items;
    return _store.childrenOfGroup(gid);
  }

  /// 현재 위치에서 이름 필터/정렬을 적용한, 화면에 그릴 목록.
  List<AlbumNode> get _visible {
    final String q = _query.trim().toLowerCase();
    final List<AlbumNode> out = q.isEmpty
        ? List<AlbumNode>.of(_here)
        : _here.where((AlbumNode n) => n.name.toLowerCase().contains(q)).toList();
    if (_sortByName) {
      out.sort((AlbumNode a, AlbumNode b) => naturalCompare(a.name, b.name));
    }
    return out;
  }

  // --- 썸네일 -------------------------------------------------------------

  Future<void> _ensureRepo() {
    final Future<void>? existing = _repoLoad;
    if (existing != null) return existing;
    final Future<void> future = () async {
      final PhotosRepository repo = _repo ??= PhotosRepository();
      await repo.loadPaths();
    }();
    _repoLoad = future;
    return future;
  }

  Future<AssetEntity?> _photoCover(String albumId) =>
      _photoCovers.putIfAbsent(albumId, () async {
        try {
          await _ensureRepo();
          final List<AssetPathEntity> paths =
              _repo!.pathsFor(<String>[albumId]);
          if (paths.isEmpty) return null;
          return await _repo!.coverOf(paths.first);
        } catch (_) {
          return null;
        }
      });

  Future<String?> _bookCover(String folderPath) =>
      _bookCovers.putIfAbsent(folderPath, () async {
        try {
          final LocalFsSource? src = localSourceFromSettings();
          if (src == null) return null;
          // 등록된 항목이 책 파일이면 그 파일의 표지를 바로 뽑는다.
          if (_store.isFileEntry(folderPath)) {
            final String local = src.kind == 'direct'
                ? folderPath
                : await src.readToCache(folderPath, _baseName(folderPath));
            return await CoverCache.instance.coverFor(
              local,
              mtimeMs: _mtimeMsOf(local),
              sizeBytes: _sizeOf(local),
            );
          }
          final List<LocalEntry> children = await src.list(folderPath);
          for (final LocalEntry f in children) {
            if (f.isDir || fileKindOf(f.name) != FileKind.book) continue;
            final String local = src.kind == 'direct'
                ? f.id
                : await src.readToCache(f.id, f.name);
            return await CoverCache.instance
                .coverFor(local, mtimeMs: f.mtimeMs ?? 0, sizeBytes: f.size);
          }
          return null;
        } catch (_) {
          return null;
        }
      });

  void _refresh() {
    setState(() {
      _bookCovers.clear();
      _photoCovers.clear();
      _groupCovers.clear();
      _repoLoad = null;
      _repo = null;
    });
  }

  Widget _thumbFor(BuildContext context, String id, double extent) {
    final AlbumNode? n = _store.nodeById(id);
    if (n == null) return const SizedBox.shrink();
    final AlbumFolder? f = n is AlbumFolder ? n : null;
    return _AlbumThumb(
      node: n,
      kind: widget.kind,
      extent: extent,
      radius: 6,
      photo: f == null ? null : _photoCover(f.albumId),
      book: f == null ? null : _bookCover(f.albumId),
      collage: n is AlbumGroup ? _collageCovers(n) : null,
    );
  }

  /// 그룹 타일 콜라주에 쓸 자식 표지(최대 4장)를 모은다.
  ///
  /// 자식이 그룹이면 그 안의 첫 폴더들을 재귀로 채워 최대 4장까지 채운다.
  /// 같은 그룹/같은 자식 구성이면 결과를 재사용한다([_groupCovers]).
  Future<List<_Cover>> _collageCovers(AlbumGroup g) {
    final String key = _collageKey(g);
    if (_groupCovers.length > 64) _groupCovers.clear(); // 오래된 항목 정리
    return _groupCovers.putIfAbsent(key, () async {
      final List<AlbumFolder> folders = <AlbumFolder>[];
      void walk(List<AlbumNode> nodes) {
        for (final AlbumNode n in nodes) {
          if (folders.length >= 4) return;
          if (n is AlbumFolder) {
            folders.add(n);
          } else if (n is AlbumGroup) {
            walk(n.children);
          }
        }
      }

      walk(g.children);
      if (widget.kind == CollectionKind.book) {
        final List<String?> paths = await Future.wait<String?>(
            folders.map((AlbumFolder f) => _bookCover(f.albumId)));
        return <_Cover>[for (final String? p in paths) _Cover(path: p)];
      }
      final List<AssetEntity?> assets = await Future.wait<AssetEntity?>(
          folders.map((AlbumFolder f) => _photoCover(f.albumId)));
      return <_Cover>[for (final AssetEntity? a in assets) _Cover(asset: a)];
    });
  }

  /// 콜라주 캐시 키 — 그룹 id와 하위 트리 구성이 같아야 재사용한다.
  String _collageKey(AlbumGroup g) {
    final StringBuffer buf = StringBuffer(g.id);
    void walk(List<AlbumNode> nodes) {
      for (final AlbumNode n in nodes) {
        buf.write('|');
        buf.write(n.id);
        if (n is AlbumGroup) walk(n.children);
      }
    }

    walk(g.children);
    return buf.toString();
  }

  // --- 항목 ---------------------------------------------------------------

  List<EntryItem> _entryItems(List<AlbumNode> nodes) {
    final SettingsStore s = SettingsStore.instance;
    final EntryViewMode mode = s.entryViewMode;
    final bool listMode =
        mode == EntryViewMode.detail || mode == EntryViewMode.compact;
    return <EntryItem>[
      for (final AlbumNode n in nodes)
        EntryItem(
          id: n.id,
          title: n.name,
          subtitle: _entrySubtitle(n),
          trailing: listMode ? _nodeMenu(n) : null,
          onTap: () => _openNode(n),
          onLongPress: () => _showNodeMenu(n),
        ),
    ];
  }

  /// 타일 아래 한 줄. 그룹은 자식 수, 책 파일은 형식 라벨(예: 'ZIP').
  String? _entrySubtitle(AlbumNode n) {
    if (n is AlbumGroup) {
      return '${tr('그룹')} · ${n.children.length}${tr('개')}';
    }
    if (_store.isFileEntry(n.id)) {
      final String ext = fileExtLabel(n.name);
      return ext.isEmpty ? null : ext;
    }
    return null;
  }

  void _openNode(AlbumNode n) {
    if (n is AlbumGroup) {
      _enterGroup(n);
    } else if (n is AlbumFolder) {
      openAlbumFolder(context, widget.kind, id: n.albumId, name: n.name);
    }
  }

  /// 노드 ⋮ 메뉴(자세히/간결 목록의 트레일링).
  PopupMenuButton<String> _nodeMenu(AlbumNode n) {
    return PopupMenuButton<String>(
      onSelected: (String v) => _onNodeAction(n, v),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        for (final ({String value, String label}) a in _nodeActions(n))
          PopupMenuItem<String>(value: a.value, child: Text(a.label)),
      ],
    );
  }

  /// 그리드/엇갈림 타일에서 길게 눌렀을 때 뜨는 노드 메뉴.
  void _showNodeMenu(AlbumNode n) {
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              title: Text(n.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (final ({String value, String label}) a in _nodeActions(n))
              ListTile(
                title: Text(a.label),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _onNodeAction(n, a.value);
                },
              ),
          ],
        ),
      ),
    );
  }

  List<({String value, String label})> _nodeActions(AlbumNode n) {
    return <({String value, String label})>[
      if (n is AlbumGroup) (value: 'sub', label: tr('하위 그룹 만들기')),
      if (n is AlbumGroup)
        (
          value: 'add',
          label: widget.kind == CollectionKind.book ? tr('책 파일 추가') : tr('폴더 추가'),
        ),
      (value: 'rename', label: tr('이름 변경')),
      if (n is AlbumFolder) (value: 'move', label: tr('그룹에 넣기')),
      (value: 'delete', label: tr('삭제')),
    ];
  }

  Future<void> _onNodeAction(AlbumNode n, String value) async {
    switch (value) {
      case 'rename':
        final String? name = await _askName(tr('이름 변경'), initial: n.name);
        if (name != null && name.isNotEmpty) await _store.rename(n.id, name);
      case 'delete':
        await _store.remove(n.id);
      case 'sub':
        if (n is AlbumGroup) await _createGroup(parentId: n.id);
      case 'add':
        if (n is AlbumGroup) _pushFolderPicker(n.id);
      case 'move':
        if (n is AlbumFolder) await _pickGroup(n);
    }
  }

  /// 폴더를 옮길 그룹을 고른다(최상위 = 루트로 이동).
  Future<void> _pickGroup(AlbumFolder f) async {
    final List<_GroupChoice> choices = _groupChoices();
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            ListTile(
              title: Text(tr('이동할 그룹'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: Text(tr('최상위')),
              onTap: () => Navigator.of(ctx).pop(''),
            ),
            for (final _GroupChoice c in choices)
              ListTile(
                leading: const Icon(Icons.folder_special_outlined),
                title: Text(c.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.of(ctx).pop(c.id),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await _store.moveTo(f.id, picked.isEmpty ? null : picked);
  }

  List<_GroupChoice> _groupChoices() {
    final List<_GroupChoice> out = <_GroupChoice>[];
    void walk(List<AlbumNode> nodes, int depth) {
      for (final AlbumNode n in nodes) {
        if (n is! AlbumGroup) continue;
        out.add(_GroupChoice(n.id, '${'    ' * depth}${n.name}'));
        walk(n.children, depth + 1);
      }
    }

    walk(_store.items, 0);
    return out;
  }

  // --- 추가 ---------------------------------------------------------------

  void _showAddMenu() {
    final String? gid = _current.groupId;
    // 라이브러리는 폴더가 아니라 책 파일을 등록하는 것이 기본 흐름이다.
    final bool book = widget.kind == CollectionKind.book;
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (gid == null) ...<Widget>[
              if (book)
                ListTile(
                  leading: const Icon(Icons.library_add_outlined),
                  title: Text(tr('책 파일 등록하기')),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    pushIntoTab(
                        context, AlbumFoldersScreen(kind: widget.kind));
                  },
                ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: Text(book ? tr('폴더 단위로 등록하기') : tr('폴더 등록하기')),
                onTap: () {
                  Navigator.of(ctx).pop();
                  pushIntoTab(
                    context,
                    AlbumFoldersScreen(kind: widget.kind, foldersMode: book),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.folder_special_outlined),
                title: Text(tr('그룹 만들기')),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _createGroup();
                },
              ),
              ListTile(
                leading: const Icon(Icons.library_add_outlined),
                title: Text(book ? tr('모든 책 파일 등록하기') : tr('모든 폴더 등록하기')),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _registerAll(files: book);
                },
              ),
            ] else ...<Widget>[
              if (book)
                ListTile(
                  leading: const Icon(Icons.library_add_outlined),
                  title: Text(tr('책 파일 추가')),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _pushFolderPicker(gid);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: Text(book ? tr('폴더 단위로 추가') : tr('폴더 추가')),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pushFolderPicker(gid, foldersMode: book);
                },
              ),
              ListTile(
                leading: const Icon(Icons.folder_special_outlined),
                title: Text(tr('하위 그룹 만들기')),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _createGroup(parentId: gid);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _createGroup({String? parentId}) async {
    final String? name = await _askName(tr('그룹 만들기'));
    if (name == null || name.isEmpty) return;
    await _store.createGroup(parentId: parentId, name: name);
  }

  void _pushFolderPicker(String groupId, {bool foldersMode = false}) {
    pushIntoTab(
      context,
      AlbumFoldersScreen(
        kind: widget.kind,
        selectMode: true,
        groupId: groupId,
        foldersMode: foldersMode,
        alreadyIn: _store.childrenOfGroup(groupId)
            .whereType<AlbumFolder>()
            .map((AlbumFolder f) => f.albumId)
            .toSet(),
      ),
    );
  }

  /// 후보를 전부 등록한다. [files]가 true면 책 파일 단위 후보를 쓴다.
  Future<void> _registerAll({bool files = false}) async {
    try {
      final List<FolderCandidate> list = files
          ? await loadBookFileCandidates()
          : await loadFolderCandidates(widget.kind);
      await _store.addFolders(<AlbumFolder>[
        for (final FolderCandidate c in list)
          AlbumFolder(albumId: c.id, name: c.name),
      ]);
      if (mounted) _toast(files ? tr('모든 책 파일을 등록했습니다') : tr('모든 폴더를 등록했습니다'));
    } on PhotoPermissionDenied {
      if (mounted) _toast(tr('사진 접근 권한이 필요합니다'));
    } catch (e) {
      if (mounted) _toast(e is StateError ? e.message : '$e');
    }
  }

  Future<String?> _askName(String title, {String initial = ''}) {
    final TextEditingController ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('이름')),
          onSubmitted: (String v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(tr('확인')),
          ),
        ],
      ),
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // --- 빌드 ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[_store, SettingsStore.instance]),
      builder: (BuildContext context, Widget? _) {
        final List<AlbumNode> visible = _visible;
        return Scaffold(
          // 위/아래 바를 화면 위에 겹쳐 그린다 — 바가 숨을 때 본문이 밀리지 않게.
          extendBodyBehindAppBar: true,
          extendBody: true,
          appBar: _chromeAppBar(context),
          floatingActionButton: FloatingActionButton(
            onPressed: _showAddMenu,
            child: const Icon(Icons.add),
          ),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          body: NotificationListener<ScrollNotification>(
            onNotification: (ScrollNotification n) {
              _chrome.handle(n);
              return false;
            },
            child: NotificationListener<ScrollMetricsNotification>(
              // 스크롤할 것이 없으면 바를 다시 보여준다.
              onNotification: (ScrollMetricsNotification n) {
                if (n.metrics.maxScrollExtent <= 0) {
                  WidgetsBinding.instance.addPostFrameCallback((Duration _) {
                    if (mounted) _chrome.show();
                  });
                }
                return false;
              },
              child: EntryView(
                scrollPadding: _barInsets(context),
                mode: SettingsStore.instance.entryViewMode,
                columns: SettingsStore.instance.entryColumns,
                axis: SettingsStore.instance.galleryAxis == GalleryAxis.horizontal
                    ? Axis.horizontal
                    : Axis.vertical,
                staggerKind: SettingsStore.instance.entryStaggerKind,
                aspectTiles: SettingsStore.instance.galleryAspectTiles,
                onZoomIn: SettingsStore.instance.zoomInEntries,
                onZoomOut: SettingsStore.instance.zoomOutEntries,
                invertLabelOnBright: SettingsStore.instance.invertLabelOnBright,
                empty: _emptyView(),
                thumbBuilder: (EntryItem item, double extent) =>
                    _thumbFor(context, item.id, extent),
                items: _entryItems(visible),
              ),
            ),
          ),
          bottomNavigationBar: _toolbar(context, visible.length),
        );
      },
    );
  }

  Widget _emptyView() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool insideGroup = _current.groupId != null;
    final String message = insideGroup
        ? tr('이 그룹에 항목이 없습니다')
        : (widget.kind == CollectionKind.book
            ? tr('등록된 라이브러리가 없습니다')
            : tr('등록된 앨범이 없습니다'));
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.photo_album_outlined,
              size: 56, color: scheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(message, style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  /// 위/아래 바가 덮는 만큼의 스크롤 여백(바가 숨겨도 값은 그대로).
  EdgeInsets _barInsets(BuildContext context) {
    final double top = ShellInsets.stripOf(context) +
        MediaQuery.paddingOf(context).top +
        kToolbarHeight +
        36;
    // 하단 툴바 + 가운데 FAB가 마지막 줄을 가리지 않게 넉넉히.
    final double bottom = MediaQuery.paddingOf(context).bottom + 48 + 80;
    return EdgeInsets.only(top: top, bottom: bottom);
  }

  /// 스크롤로 숨겨질 때 위로 밀려 올라가는 앱바(경로 줄은 고정).
  PreferredSizeWidget _chromeAppBar(BuildContext context) {
    final double strip = ShellInsets.stripOf(context);
    final double height = kToolbarHeight + 36;
    final Widget bar = AppBar(
      title: Text(_current.name),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: tr('뒤로'),
        onPressed: _backOrPop,
      ),
      actions: <Widget>[
        IconButton(
          icon: const Icon(Icons.arrow_forward),
          tooltip: tr('앞으로'),
          onPressed: _canForward ? _forward : null,
        ),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: tr('새로고침'),
          onPressed: _refresh,
        ),
        PopupMenuButton<String>(
          onSelected: _onTopAction,
          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
            PopupMenuItem<String>(
              value: 'group',
              child: Text(_current.groupId == null
                  ? tr('그룹 만들기')
                  : tr('하위 그룹 만들기')),
            ),
            PopupMenuItem<String>(
              value: 'add',
              child: Text(widget.kind == CollectionKind.book
                  ? (_current.groupId == null ? tr('책 파일 등록하기') : tr('책 파일 추가'))
                  : (_current.groupId == null ? tr('폴더 등록하기') : tr('폴더 추가'))),
            ),
            PopupMenuItem<String>(
              value: 'all',
              child: Text(widget.kind == CollectionKind.book
                  ? tr('모든 책 파일 등록하기')
                  : tr('모든 폴더 등록하기')),
            ),
          ],
        ),
      ],
    );
    return PreferredSize(
      // 탭 바(오버레이) 아래에서 시작하도록 높이를 더한다.
      preferredSize: Size.fromHeight(height + strip),
      child: Padding(
        padding: EdgeInsets.only(top: strip),
        // 제목 줄과 경로 줄이 함께 스크롤에 따라 숨는다(본문은 앱바 뒤로 이어짐).
        child: ClipRect(
          child: ListenableBuilder(
            listenable: _chrome,
            builder: (BuildContext context, Widget? child) => AnimatedSlide(
              offset: _chrome.visible ? Offset.zero : const Offset(0, -1),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              child: child,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                bar,
                Material(
                  key: const Key('alb_breadcrumb'),
                  color: Theme.of(context).colorScheme.surface,
                  child: SizedBox(
                    height: 36,
                    child: _Breadcrumb(
                      crumbs: _nav,
                      index: _navIndex,
                      onGoTo: _goTo,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _onTopAction(String value) {
    switch (value) {
      case 'group':
        _createGroup(parentId: _current.groupId);
      case 'add':
        final String? gid = _current.groupId;
        if (gid == null) {
          pushIntoTab(context, AlbumFoldersScreen(kind: widget.kind));
        } else {
          _pushFolderPicker(gid);
        }
      case 'all':
        _registerAll(files: widget.kind == CollectionKind.book);
    }
  }

  // --- 하단 툴바 ----------------------------------------------------------

  Widget _toolbar(BuildContext context, int count) {
    // 설정(보기 방식/정렬)이 바뀌면 아이콘도 바로 따라 바뀌어야 한다.
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, Widget? _) =>
          _toolbarContent(context, count),
    );
  }

  Widget _toolbarContent(BuildContext context, int count) {
    final SettingsStore s = SettingsStore.instance;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_searching)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (String v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: tr('여기에서 이름 검색'),
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            SizedBox(
              height: 48,
              child: Row(
                children: <Widget>[
                  // 버튼이 많아 좁은 화면에서 넘치므로 가로 스크롤로 둔다.
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          IconButton(
                            icon: Icon(_searching ? Icons.close : Icons.search),
                            tooltip: tr('검색'),
                            onPressed: () {
                              setState(() {
                                _searching = !_searching;
                                if (!_searching) {
                                  _searchCtrl.clear();
                                  _query = '';
                                }
                              });
                            },
                          ),
                          tileViewButton(s),
                          IconButton(
                            icon: const Icon(Icons.zoom_out),
                            tooltip: tr('줌 아웃'),
                            onPressed: s.zoomOutEntries,
                          ),
                          IconButton(
                            icon: const Icon(Icons.zoom_in),
                            tooltip: tr('줌 인'),
                            onPressed: s.zoomInEntries,
                          ),
                          PopupMenuButton<String>(
                            icon: const Icon(Icons.sort),
                            tooltip: tr('정렬'),
                            onSelected: (String v) =>
                                setState(() => _sortByName = v == 'name'),
                            itemBuilder: (BuildContext context) =>
                                <PopupMenuEntry<String>>[
                              CheckedPopupMenuItem<String>(
                                value: 'registered',
                                checked: !_sortByName,
                                child: Text(tr('등록순')),
                              ),
                              CheckedPopupMenuItem<String>(
                                value: 'name',
                                checked: _sortByName,
                                child: Text(tr('이름')),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      '${count}${tr('개')}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 상단 경로 바. 각 세그먼트를 누르면 그 위치로 이동한다.
class _Breadcrumb extends StatelessWidget {
  final List<_Crumb> crumbs;
  final int index;
  final ValueChanged<int> onGoTo;

  const _Breadcrumb({
    required this.crumbs,
    required this.index,
    required this.onGoTo,
  });

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < crumbs.length; i++) {
      if (i > 0) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text('/',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        ));
      }
      final bool current = i == index;
      children.add(InkWell(
        onTap: current ? null : () => onGoTo(i),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text(
            crumbs[i].name,
            style: TextStyle(
              fontSize: 13,
              fontWeight: current ? FontWeight.w700 : FontWeight.w400,
              color: current
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ));
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: children),
      ),
    );
  }
}

/// 폴더/그룹 타일의 썸네일.
///
/// - 그룹: 자식 표지 최대 4장을 2x2 콜라주로(표지가 없으면 그룹 아이콘).
/// - 사진 앨범: 그 앨범의 첫 사진.
/// - 라이브러리 폴더/책 파일: 첫 아카이브 또는 그 파일의 표지.
/// 표지를 못 구하면 종류별 아이콘으로 대체한다.
class _AlbumThumb extends StatelessWidget {
  final AlbumNode node;
  final CollectionKind kind;
  final Future<AssetEntity?>? photo;
  final Future<String?>? book;

  /// 그룹일 때 자식 표지들(최대 4장). null이면 표지 조회를 하지 않는다.
  final Future<List<_Cover>>? collage;

  final double extent;
  final double radius;

  const _AlbumThumb({
    required this.node,
    required this.kind,
    required this.photo,
    required this.book,
    required this.extent,
    required this.radius,
    this.collage,
  });

  @override
  Widget build(BuildContext context) {
    ensureThumbImageCacheLimits();
    if (node is AlbumGroup) {
      if (collage == null) return _iconBox(context, Icons.folder_special);
      return FutureBuilder<List<_Cover>>(
        future: collage,
        builder: (BuildContext context, AsyncSnapshot<List<_Cover>> snap) {
          final List<_Cover> covers = <_Cover>[
            for (final _Cover c in snap.data ?? const <_Cover>[])
              if (!c.isEmpty) c,
          ];
          if (covers.isEmpty) return _iconBox(context, Icons.folder_special);
          return _collage(context, covers);
        },
      );
    }
    if (kind == CollectionKind.book) {
      return FutureBuilder<String?>(
        future: book,
        builder: (BuildContext context, AsyncSnapshot<String?> snap) {
          final String? path = snap.data;
          if (path == null) return _iconBox(context, Icons.folder_zip);
          return ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: FileThumb(
              path: path,
              extent: extent,
              fit: BoxFit.cover,
              fallback: _iconBox(context, Icons.folder_zip),
            ),
          );
        },
      );
    }
    return FutureBuilder<AssetEntity?>(
      future: photo,
      builder: (BuildContext context, AsyncSnapshot<AssetEntity?> snap) {
        final AssetEntity? asset = snap.data;
        if (asset == null) {
          return _iconBox(context, Icons.photo_album_outlined);
        }
        return AssetEntityImage(
          asset,
          isOriginal: false,
          thumbnailSize: ThumbnailSize.square(_thumbPx(context)),
          fit: BoxFit.cover,
        );
      },
    );
  }

  int _thumbPx(BuildContext context) {
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    return (extent * dpr).round().clamp(64, 1024).toInt();
  }

  /// 자식 표지들을 2x2 콜라주로 그린다(1장이면 타일 가득, 2장이면 좌우 2칸).
  Widget _collage(BuildContext context, List<_Cover> covers) {
    if (covers.length == 1) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: _coverCell(context, covers.first, _thumbPx(context)),
      );
    }
    final List<_Cover?> cells = <_Cover?>[
      covers[0],
      covers[1],
      if (covers.length > 2) covers[2],
      if (covers.length > 3) covers[3],
    ];
    Widget row(List<_Cover?> pair) => Expanded(
          child: Row(
            children: <Widget>[
              Expanded(
                child: _coverCell(
                    context, pair[0], _thumbPx(context) ~/ 2),
              ),
              const SizedBox(width: 1),
              Expanded(
                child: _coverCell(
                    context, pair[1], _thumbPx(context) ~/ 2),
              ),
            ],
          ),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Column(
        children: <Widget>[
          row(<_Cover?>[cells[0], cells[1]]),
          if (cells.length > 2) ...<Widget>[
            const SizedBox(height: 1),
            row(<_Cover?>[cells[2], cells.length > 3 ? cells[3] : null]),
          ],
        ],
      ),
    );
  }

  /// 콜라주 한 칸. 표지가 없으면 빈 배경만 그린다.
  Widget _coverCell(BuildContext context, _Cover? cover, int px) {
    if (cover == null || cover.isEmpty) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      );
    }
    final String? path = cover.path;
    if (path != null) {
      return FileThumb(
        path: path,
        extent: extent / 2,
        fit: BoxFit.cover,
        fallback: _iconBox(context, Icons.menu_book),
      );
    }
    return AssetEntityImage(
      cover.asset!,
      isOriginal: false,
      thumbnailSize: ThumbnailSize.square(px),
      fit: BoxFit.cover,
    );
  }

  Widget _iconBox(BuildContext context, IconData icon) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(icon,
          size: (extent * 0.4).clamp(20.0, 56.0).toDouble(),
          color: scheme.primary),
    );
  }
}

/// 경로의 마지막 이름(`/a/b/c.zip` → `c.zip`).
String _baseName(String path) => path.split(RegExp(r'[\\/]')).last;

/// 로컬 파일의 수정 시각(ms). 못 읽으면 0.
int _mtimeMsOf(String path) {
  try {
    return File(path).statSync().modified.millisecondsSinceEpoch;
  } catch (_) {
    return 0;
  }
}

/// 로컬 파일 크기(바이트). 못 읽으면 0.
int _sizeOf(String path) {
  try {
    return File(path).lengthSync();
  } catch (_) {
    return 0;
  }
}