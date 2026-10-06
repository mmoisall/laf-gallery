import 'package:flutter/material.dart';

import '../data/cover_cache.dart';
import '../data/external_open.dart';
import '../data/file_kinds.dart';
import '../data/file_times.dart';
import '../data/image_size_probe.dart';
import '../data/local_fs.dart';
import '../data/platform_kind.dart';
import '../data/local_sort.dart';
import '../data/net_fs_source.dart';
import '../data/settings_store.dart';
import '../data/text_preview.dart';
import '../data/thumb_cache.dart';
import '../widgets.dart' show ScrollChromeController;
import '../widgets/entry_view.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'book_gallery_screen.dart';
import 'book_preview_screen.dart';
import 'reading_mode_screen.dart';

/// 갤러리모드가 그리는 항목 하나(폴더 또는 파일).
class GalleryEntry {
  final String name;

  /// 절대 경로(direct) 또는 SAF 문서 id(saf).
  final String path;
  final bool isDir;
  final int size;
  final int mtimeMs;

  const GalleryEntry({
    required this.name,
    required this.path,
    required this.isDir,
    this.size = 0,
    this.mtimeMs = 0,
  });

  FileKind get kind => fileKindOf(name, isDir: isDir);

  static GalleryEntry fromLocal(LocalEntry e) => GalleryEntry(
        name: e.name,
        path: e.id,
        isDir: e.isDir,
        size: e.size,
        mtimeMs: e.mtimeMs ?? 0,
      );
}

/// 탐색기 탭의 기본 화면. 로컬 저장소를 그리드로 보여주고 폴더를 타고 들어간다.
class GalleryModeScreen extends StatefulWidget {
  /// 스크롤 방향에 따라 상단 크롬을 감추는 공용 컨트롤러.
  final ScrollChromeController chrome;

  /// 처음 열 위치(절대 경로 또는 SAF root id). null이면 저장소 루트.
  final String? startPath;

  /// 소스 오버라이드(네트워크 등). 주면 설정 대신 이 소스를 쓴다.
  final LocalFsSource? source;

  /// 테스트/외부 연결용 오버라이드(기본 구현을 대체).
  final void Function(BuildContext context, List<GalleryEntry> scope, int index)?
      onOpenItem;

  final Future<void> Function(BuildContext context, GalleryEntry entry)?
      onOpenOther;

  const GalleryModeScreen({
    super.key,
    required this.chrome,
    this.startPath,
    this.source,
    this.onOpenItem,
    this.onOpenOther,
  });

  @override
  State<GalleryModeScreen> createState() => _GalleryModeScreenState();
}

class _GalleryModeScreenState extends State<GalleryModeScreen> {
  LocalFsSource? _source;

  /// 루트부터 현재 폴더까지의 방문 기록(0 = 루트).
  final List<GalleryEntry> _navStack = <GalleryEntry>[];
  int _navIndex = 0;

  List<GalleryEntry> _entries = <GalleryEntry>[];
  bool _loading = false;
  String? _error;

  /// 늦게 도착한 목록 응답이 현재 폴더를 덮어쓰지 않게 하는 요청 토큰.
  int _loadToken = 0;

  bool _searching = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  LocalSortBy _sortBy = LocalSortBy.name;
  bool _sortAsc = true;

  /// 경로별 생성 시각(ms) 캐시. 네이티브 조회가 없으면 비어 있다.
  final Map<String, int> _createdMs = <String, int>{};

  /// 경로별 사진 세로/가로 비(헤더만 읽어 채운다).
  final Map<String, double> _aspects = <String, double>{};

  bool _setupBusy = false;

  final Map<String, Future<String?>> _localPaths = <String, Future<String?>>{};
  final Map<String, Future<String?>> _covers = <String, Future<String?>>{};
  final Map<String, Future<TextPreviewData?>> _texts =
      <String, Future<TextPreviewData?>>{};
  final Map<String, Future<String?>> _folderCovers = <String, Future<String?>>{};

  TabStack? _tabStack;

  @override
  void initState() {
    super.initState();
    _restoreSource();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (!identical(stack, _tabStack)) {
      if (_tabStack?.interceptBack == _interceptBack) {
        _tabStack!.interceptBack = null;
      }
      if (_tabStack?.rootBack == _interceptBack) {
        _tabStack!.rootBack = null;
      }
      _tabStack = stack;
      stack?.interceptBack = _interceptBack;
      // 탭 루트에서도 폴더 상위로 갈 수 있게 별도 훅을 남겨 둔다.
      stack?.rootBack = _interceptBack;
    } else if (stack != null && stack.rootBack == null) {
      // 다른 화면이 훅을 비웠다면 되살린다.
      stack.rootBack = _interceptBack;
    }
  }

  @override
  void dispose() {
    if (_tabStack?.interceptBack == _interceptBack) {
      _tabStack!.interceptBack = null;
    }
    if (_tabStack?.rootBack == _interceptBack) {
      _tabStack!.rootBack = null;
    }
    final LocalFsSource? src = _source;
    if (src is NetFsSource) src.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 안드로이드 뒤로가기를 먼저 가로채 내부 폴더 스택을 되돌린다.
  bool _interceptBack() => _back();

  // --- 소스 ---------------------------------------------------------------

  LocalFsSource? _resolveSource() {
    final LocalFsSource? injected = widget.source;
    if (injected != null) return injected;
    // iOS에는 전체 파일 접근/SAF가 없다. 앱 문서 폴더만 로컬로 쓴다.
    if (isIOS) return DirectFsSource();
    final SettingsStore s = SettingsStore.instance;
    if (s.fsMode == 'saf' && s.safUri.isNotEmpty) {
      return SafFsSource(s.safUri, s.safName.isEmpty ? 'SAF 폴더' : s.safName);
    }
    if (s.fsMode == 'direct') return DirectFsSource();
    return null;
  }

  void _restoreSource() {
    final LocalFsSource? src = _resolveSource();
    _source = src;
    if (src == null) {
      _navStack.clear();
      _entries = <GalleryEntry>[];
      return;
    }
    final GalleryEntry root = GalleryEntry(
      name: _rootName(src),
      path: widget.startPath == null || widget.startPath!.isEmpty
          ? _defaultRootId(src)
          : widget.startPath!,
      isDir: true,
    );
    _navStack
      ..clear()
      ..add(root);
    _navIndex = 0;
    _entries = <GalleryEntry>[];
    _load();
  }

  String _defaultRootId(LocalFsSource src) {
    if (src is SafFsSource) return src.rootUri;
    if (src is DirectFsSource) return DirectFsSource.root;
    // 네트워크는 ''(SMB 공유 루트 / FTP '/')부터 시작한다.
    return '';
  }

  String _rootName(LocalFsSource src) {
    final String? sp = widget.startPath;
    if (sp == null || sp.isEmpty) return src.rootLabel;
    if (src.kind == 'saf') return src.rootLabel;
    final List<String> parts = sp
        .replaceAll('\\', '/')
        .split('/')
        .where((String p) => p.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? src.rootLabel : parts.last;
  }

  GalleryEntry get _current => _navStack[_navIndex];

  /// 폴더를 옮길 때마다 마지막 위치를 저장한다(탐색기의 '마지막 위치' 모드용).
  ///
  /// 네트워크 소스는 로컬 루트 id로 다시 열 수 없으므로 저장하지 않는다.
  void _rememberLocation() {
    if (_navStack.isEmpty) return;
    if (_source?.kind == 'net') return;
    SettingsStore.instance.setExplorerLastView(
      ids: <String>[for (final GalleryEntry e in _navStack) e.path],
      names: <String>[for (final GalleryEntry e in _navStack) e.name],
      rootId: _navStack.first.path,
      scroll: 0,
    );
  }

  Future<void> _load() async {
    final LocalFsSource? src = _source;
    if (src == null) return;
    final int token = ++_loadToken;
    _rememberLocation();
    setState(() {
      _loading = true;
      _error = null;
    });
    final String path = _current.path;
    try {
      final List<LocalEntry> list = await src.list(path);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _entries = <GalleryEntry>[
          for (final LocalEntry e in list)
            if (!e.name.startsWith('.')) GalleryEntry.fromLocal(e),
        ];
        _loading = false;
      });
      // 자세히 보기에서 생성 시각을 보여주기 위해 미리 받아 둔다(실패는 무시).
      _loadCreatedTimes();
      // 스태거드 배치용 사진 비율도 백그라운드로 채운다.
      _probeAspects();
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _entries = <GalleryEntry>[];
        _error = '폴더를 열 수 없습니다';
        _loading = false;
      });
    }
  }

  /// 자세히 보기용 생성 시각을 네이티브에서 받아 캐시한다(없으면 그대로 둔다).
  ///
  /// SAF(content://) 처럼 파일 경로가 아닌 항목은 값이 비어 나온다.
  Future<void> _loadCreatedTimes() async {
    final List<String> paths = <String>[
      for (final GalleryEntry e in _entries) e.path,
    ];
    if (paths.isEmpty) return;
    final List<FileTimes> times = await readFileTimes(paths);
    if (!mounted || times.length != paths.length) return;
    bool changed = false;
    for (int i = 0; i < paths.length; i++) {
      final int? created = times[i].createdMs;
      if (created != null && created > 0 && _createdMs[paths[i]] != created) {
        _createdMs[paths[i]] = created;
        changed = true;
      }
    }
    if (changed) setState(() {});
  }

  Future<void> _pickSafFolder() async {
    if (_setupBusy) return;
    setState(() => _setupBusy = true);
    try {
      final LocalEntry? result = await SafFsSource.open();
      if (result == null) return;
      SettingsStore.instance
          .setFsSource('saf', uri: result.id, name: result.name);
      if (!mounted) return;
      setState(_restoreSource);
    } finally {
      if (mounted) setState(() => _setupBusy = false);
    }
  }

  Future<void> _enableDirect() async {
    if (_setupBusy) return;
    setState(() => _setupBusy = true);
    try {
      final bool granted = await DirectFsSource.requestAccess();
      if (!granted) {
        if (mounted) _toast('전체 파일 접근이 허용되지 않았습니다');
        return;
      }
      SettingsStore.instance.setFsSource('direct');
      if (!mounted) return;
      setState(_restoreSource);
    } finally {
      if (mounted) setState(() => _setupBusy = false);
    }
  }

  // --- 정렬/필터 -----------------------------------------------------------

  /// 현재 폴더에서 이름 필터를 적용하고 정렬한, 화면에 실제로 그릴 목록.
  List<GalleryEntry> get _visibleEntries {
    final bool split = SettingsStore.instance.gallerySplitFolders;
    final String q = _query.trim().toLowerCase();
    final List<GalleryEntry> filtered = q.isEmpty
        ? <GalleryEntry>[..._entries]
        : _entries
            .where((GalleryEntry e) => e.name.toLowerCase().contains(q))
            .toList();
    final List<LocalEntry> sorted = sortEntries(
      <LocalEntry>[
        for (final GalleryEntry e in filtered)
          LocalEntry(
            name: e.name,
            id: e.path,
            isDir: e.isDir,
            size: e.size,
            mtimeMs: e.mtimeMs > 0 ? e.mtimeMs : null,
          ),
      ],
      by: _sortBy,
      asc: _sortAsc,
      // 영역을 나눌 때만 폴더를 위로 모은다. 안 나누면 기준대로 한 줄로.
      foldersFirst: split,
    );
    return <GalleryEntry>[
      for (final LocalEntry e in sorted) GalleryEntry.fromLocal(e),
    ];
  }

  // --- 이동 ---------------------------------------------------------------

  bool get _canBack => _navIndex > 0;
  bool get _canForward => _navIndex < _navStack.length - 1;

  bool _back() {
    if (!_canBack) return false;
    setState(() => _navIndex -= 1);
    _load();
    return true;
  }

  void _forward() {
    if (!_canForward) return;
    setState(() => _navIndex += 1);
    _load();
  }

  void _goTo(int index) {
    if (index < 0 || index >= _navStack.length || index == _navIndex) return;
    setState(() => _navIndex = index);
    _load();
  }

  void _enter(GalleryEntry dir) {
    setState(() {
      if (_navIndex < _navStack.length - 1) {
        _navStack.removeRange(_navIndex + 1, _navStack.length);
      }
      _navStack.add(dir);
      _navIndex = _navStack.length - 1;
    });
    _load();
  }

  // --- 열기 ---------------------------------------------------------------

  void _open(GalleryEntry entry, List<GalleryEntry> scope) {
    final void Function(BuildContext, List<GalleryEntry>, int)? override =
        widget.onOpenItem;
    if (override != null) {
      override(context, scope, scope.indexOf(entry));
      return;
    }
    switch (entry.kind) {
      case FileKind.folder:
        _enter(entry);
      case FileKind.image:
      case FileKind.video:
        _openMedia(entry, scope);
      case FileKind.book:
      case FileKind.text:
        _openBookPreview(entry);
      case FileKind.other:
        _openOther(entry);
    }
  }

  void _push(Widget screen) {
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      stack.push(screen);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (BuildContext _) => screen),
    );
  }

  Future<String?> _localPathOf(String path, String name) {
    final LocalFsSource? src = _source;
    // 직접 파일 경로(direct)는 그대로 쓰고, SAF/네트워크는 캐시로 내려받아 쓴다.
    if (src == null || src.kind == 'direct') {
      return Future<String?>.value(path);
    }
    return _localPaths.putIfAbsent(path, () async {
      try {
        return await src.readToCache(path, name);
      } catch (_) {
        return null;
      }
    });
  }

  Future<void> _openMedia(GalleryEntry tapped, List<GalleryEntry> scope) async {
    final LocalFsSource? src = _source;
    // direct가 아니면(SAF/네트워크) 미리 내려받지 않고 누를 때 지연 해석한다.
    final bool direct = src == null || src.kind == 'direct';
    final List<GalleryEntry> media = <GalleryEntry>[
      for (final GalleryEntry e in scope)
        if (e.kind == FileKind.image || e.kind == FileKind.video) e,
    ];
    final List<ReadingItem> items = <ReadingItem>[];
    int start = 0;
    for (final GalleryEntry e in media) {
      // 항목이 빠져도 누른 항목의 위치가 어긋나지 않게 여기서 센다.
      if (identical(e, tapped) || e.path == tapped.path) start = items.length;
      if (direct) {
        items.add(e.kind == FileKind.video
            ? ReadingItem.video(e.name, e.path, id: e.path)
            : ReadingItem.image(e.name, e.path, id: e.path));
        continue;
      }
      final String name = e.name;
      final String path = e.path;
      items.add(ReadingItem.lazy(
        name,
        e.kind == FileKind.video ? ReadingItemKind.video : ReadingItemKind.image,
        () => _localPathOf(path, name),
        id: path,
      ));
    }
    if (items.isEmpty || !mounted) return;
    _push(ReadingModeScreen(
      items: items,
      start: start.clamp(0, items.length - 1),
      startId: tapped.path,
      title: _current.name,
    ));
  }

  Future<void> _openBookPreview(GalleryEntry entry) async {
    final String? local = await _localPathOf(entry.path, entry.name);
    if (local == null) {
      if (mounted) _toast('파일을 읽을 수 없습니다');
      return;
    }
    if (!mounted) return;
    final bool isBook = entry.kind == FileKind.book;
    _push(BookPreviewScreen(
      path: local,
      name: entry.name,
      sizeBytes: entry.size,
      mtimeMs: entry.mtimeMs,
      mimeType: mimeTypeForName(entry.name),
      onOpenGallery: (BuildContext context) async {
        final Widget screen = BookGalleryScreen(path: local, name: entry.name);
        final TabStack? stack = TabStackScope.maybeOf(context);
        if (stack != null) {
          stack.push(screen);
        } else {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => screen),
          );
        }
      },
      onOpenReading: (BuildContext context) async {
        final ReadingItem item = isBook
            ? ReadingItem.book(entry.name, local)
            : ReadingItem.text(entry.name, local);
        _push(ReadingModeScreen(
          items: <ReadingItem>[item],
          start: 0,
          title: entry.name,
        ));
      },
    ));
  }

  Future<void> _openOther(GalleryEntry entry) async {
    final Future<void> Function(BuildContext, GalleryEntry)? injected =
        widget.onOpenOther;
    if (injected != null) {
      await injected(context, entry);
      return;
    }
    final String? local = await _localPathOf(entry.path, entry.name);
    if (local == null) {
      if (mounted) _toast('파일을 읽을 수 없습니다');
      return;
    }
    final bool ok = await ExternalOpen.openWith(
      local,
      mimeType: mimeTypeForName(entry.name),
    );
    if (!ok && mounted) _toast('이 파일을 열 수 있는 앱이 없습니다');
  }

  // --- 썸네일 -------------------------------------------------------------

  Future<String?> _coverOf(GalleryEntry entry) => _covers.putIfAbsent(
        entry.path,
        () async {
          final String? local = await _localPathOf(entry.path, entry.name);
          if (local == null) return null;
          return CoverCache.instance
              .coverFor(local, mtimeMs: entry.mtimeMs, sizeBytes: entry.size);
        },
      );

  Future<TextPreviewData?> _textOf(GalleryEntry entry) =>
      _texts.putIfAbsent(entry.path, () async {
        final String? local = await _localPathOf(entry.path, entry.name);
        if (local == null) return null;
        return TextPreview.load(local);
      });

  Future<String?> _folderCoverOf(GalleryEntry dir) =>
      _folderCovers.putIfAbsent(dir.path, () async {
        final LocalFsSource? src = _source;
        if (src == null) return null;
        // 네트워크는 폴더마다 목록+다운로드가 필요해 그리드에서 부하가 크다.
        if (src.kind == 'net') return null;
        try {
          final List<LocalEntry> children = await src.list(dir.path);
          for (final LocalEntry f in children) {
            if (f.isDir) continue;
            final FileKind k = fileKindOf(f.name);
            if (k == FileKind.image) {
              return await _localPathOf(f.id, f.name);
            }
            if (k == FileKind.book) {
              final String? local = await _localPathOf(f.id, f.name);
              if (local == null) return null;
              final String? cover = await CoverCache.instance
                  .coverFor(local, mtimeMs: 0, sizeBytes: f.size);
              if (cover != null) return cover;
            }
          }
        } catch (_) {}
        return null;
      });

  Widget _thumb(BuildContext context, GalleryEntry e, double extent) {
    final double radius = extent >= 60 ? 16 : 6;
    switch (e.kind) {
      case FileKind.folder:
        return _FolderThumb(
          entry: e,
          cover: _folderCoverOf(e),
          radius: radius,
          extent: extent,
        );
      case FileKind.image:
      case FileKind.video:
        return _ImageThumb(
          path: _localPathOf(e.path, e.name),
          isVideo: !e.isDir && isVideoName(e.name),
          // 사진/동영상은 모서리를 깎지 않고 잘리지 않게 담는다.
          radius: 0,
          extent: extent,
          icon: e.kind == FileKind.video
              ? Icons.play_circle_outline
              : Icons.broken_image_outlined,
        );
      case FileKind.book:
        return _CoverThumb(
          cover: _coverOf(e),
          label: fileExtLabel(e.name),
          radius: radius,
          extent: extent,
          icon: Icons.menu_book_outlined,
        );
      case FileKind.text:
        return _TextThumb(
          text: _textOf(e),
          label: fileExtLabel(e.name),
          radius: radius,
        );
      case FileKind.other:
        return _OtherThumb(label: fileExtLabel(e.name));
    }
  }

  // --- 빌드 ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, Widget? _) {
        final bool hasSource = _source != null;
        final List<GalleryEntry> visible = hasSource
            ? _visibleEntries
            : const <GalleryEntry>[];
        final Map<String, GalleryEntry> byId = <String, GalleryEntry>{
          for (final GalleryEntry e in visible) e.path: e,
        };
        return Scaffold(
          // 위/아래 바를 화면 위에 겹쳐 그린다 — 바가 숨을 때 본문이 밀리지 않게.
          extendBodyBehindAppBar: true,
          extendBody: true,
          appBar: _chromeAppBar(context, hasSource),
          body: NotificationListener<ScrollNotification>(
            onNotification: (ScrollNotification n) {
              widget.chrome.handle(n);
              return false;
            },
            child: NotificationListener<ScrollMetricsNotification>(
              // 스크롤할 것이 없으면 바를 다시 보여준다(숨으면 되돌릴 수 없으므로).
              // 레이아웃 도중 상태를 바꾸면 바가 겹쳐 보이므로 프레임 뒤로 미룬다.
              onNotification: (ScrollMetricsNotification n) {
                if (n.metrics.maxScrollExtent <= 0) {
                  WidgetsBinding.instance.addPostFrameCallback((Duration _) {
                    if (mounted) widget.chrome.show();
                  });
                }
                return false;
              },
            child: !hasSource
                ? _Setup(
                    busy: _setupBusy,
                    onDirect: _enableDirect,
                    onSaf: _pickSafFolder,
                  )
                : Column(
                    children: <Widget>[
                      if (_loading) const LinearProgressIndicator(minHeight: 2),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            _error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error),
                          ),
                        ),
                      Expanded(
                        child: EntryView(
                          // 바가 덮는 만큼 스크롤 내용에 여백을 준다(스크롤과 함께 사라짐).
                          scrollPadding: _barInsets(context),
                          mode: SettingsStore.instance.entryViewMode,
                          columns: SettingsStore.instance.entryColumns,
                          // 스크롤 방향과 엇갈림 방식은 각각 따로 고른다.
                          axis: SettingsStore.instance.galleryAxis ==
                                  GalleryAxis.horizontal
                              ? Axis.horizontal
                              : Axis.vertical,
                          staggerKind:
                              SettingsStore.instance.entryStaggerKind,
                          onZoomIn: SettingsStore.instance.zoomInEntries,
                          onZoomOut: SettingsStore.instance.zoomOutEntries,
                          empty: const Center(child: Text('항목이 없습니다')),
                          // 사진은 잘리지 않게, 모서리 라운딩 없이 보여준다.
                          tileRadius: 0,
                          // 배경이 밝으면 라벨 글자색을 뒤집는다(옵션).
                          invertLabelOnBright:
                              SettingsStore.instance.invertLabelOnBright,
                          thumbBuilder: (EntryItem item, double extent) {
                            final GalleryEntry e = byId[item.id] ??
                                GalleryEntry(
                                  name: item.title,
                                  path: item.id,
                                  isDir: false,
                                );
                            return _thumb(context, e, extent);
                          },
                          items: _entryItems(visible),
                        ),
                      ),
                    ],
                  ),
            ),
          ),
          bottomNavigationBar:
              hasSource ? _chromeToolbar(context, visible.length) : null,
        );
      },
    );
  }

  List<EntryItem> _entryItems(List<GalleryEntry> visible) {
    final SettingsStore s = SettingsStore.instance;
    final bool split = s.gallerySplitFolders;
    final bool detail = s.entryViewMode == EntryViewMode.detail;
    return <EntryItem>[
      for (final GalleryEntry e in visible)
        EntryItem(
          id: e.path,
          title: e.name,
          subtitle: e.isDir ? null : _fmtSize(e.size),
          // 스태거드가 실제로 엇갈리도록 종류별 비율을 준다(폴더는 정사각형).
          aspect: _tileAspect(e),
          group: split ? (e.isDir ? '폴더' : '파일') : null,
          detail: detail ? _detailLine(e) : null,
          // 종류별 설정한 줌 단계를 넘으면 이름 라벨을 그리지 않는다(0 = 항상 표시).
          showLabel: _labelVisible(e.kind),
          // 라벨 배경 밝기 판단에 쓸 경로(폴더는 표지 경로가 없어 건너뛴다).
          thumbPath: e.isDir ? null : e.path,
          onTap: () => _open(e, visible),
        ),
    ];
  }

  /// 위/아래 바가 덮는 만큼의 스크롤 여백(바가 숨겨도 값은 그대로).
  EdgeInsets _barInsets(BuildContext context) {
    final double top = ShellInsets.stripOf(context) +
        MediaQuery.paddingOf(context).top +
        kToolbarHeight +
        (_navStack.isNotEmpty ? 36 : 0);
    final double bottom = MediaQuery.paddingOf(context).bottom + 48;
    return EdgeInsets.only(top: top, bottom: bottom);
  }

  /// 스크롤로 숨겨질 때 위로 밀려 올라가는 앱바(레이아웃은 그대로).
  PreferredSizeWidget _chromeAppBar(BuildContext context, bool hasSource) {
    final double strip = ShellInsets.stripOf(context);
    final bool showCrumb = hasSource && _navStack.isNotEmpty;
    final double height = kToolbarHeight + (showCrumb ? 36 : 0);
    final Widget bar = AppBar(
      title: Text(hasSource ? _current.name : '갤러리모드'),
      leading: (hasSource && _canBack)
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: '상위 폴더',
              onPressed: _back,
            )
          : null,
      actions: <Widget>[
        if (hasSource && !_searching)
          IconButton(
            icon: const Icon(Icons.arrow_forward),
            tooltip: '앞으로',
            onPressed: _canForward ? _forward : null,
          ),
        if (hasSource)
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '새로고침',
            onPressed: _load,
          ),
      ],
    );
    return PreferredSize(
      // 탭 바(오버레이) 아래에서 시작하도록 높이를 더한다.
      preferredSize: Size.fromHeight(height + strip),
      child: Padding(
        padding: EdgeInsets.only(top: strip),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // 제목 줄만 스크롤할 때 위로 숨는다. 본문은 앱바 뒤로 이어지므로
            // (extendBodyBehindAppBar) 숨어도 빈 띠가 남지 않는다.
            ClipRect(
              child: ListenableBuilder(
                listenable: widget.chrome,
                builder: (BuildContext context, Widget? child) => AnimatedSlide(
                  offset: widget.chrome.visible
                      ? Offset.zero
                      : const Offset(0, -1),
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  child: child,
                ),
                child: bar,
              ),
            ),
            // 경로(브레드크럼)는 스크롤해도 사라지지 않는다.
            if (showCrumb)
              Material(
                key: const Key('gm_breadcrumb'),
                color: Theme.of(context).colorScheme.surface,
                child: SizedBox(
                  height: 36,
                  child: _Breadcrumb(
                    stack: _navStack,
                    index: _navIndex,
                    onGoTo: _goTo,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
  ///
  /// 종류별로 설정값이 다르다(설정 > 탐색기 정보 라벨).
  int _labelLimitOf(FileKind kind) {
    final SettingsStore s = SettingsStore.instance;
    return switch (kind) {
      FileKind.folder => s.labelMinColumnsFolder,
      FileKind.book || FileKind.text => s.labelMinColumnsBook,
      FileKind.image || FileKind.video => s.labelMinColumnsSupported,
      FileKind.other => s.labelMinColumnsUnsupported,
    };
  }

  /// 지금 줌 단계에서 그 종류의 이름 라벨을 그릴지.
  bool _labelVisible(FileKind kind) {
    if (kind == FileKind.image || kind == FileKind.video) {
      // 하단 툴바의 라벨 토글이 우선한다.
      if (!SettingsStore.instance.galleryContentLabels) return false;
    }
    final int limit = _labelLimitOf(kind);
    if (limit <= 0) return true;
    return SettingsStore.instance.entryColumns < limit;
  }

  /// 종류별 타일 비율(스태거드 배치용). 사진은 실제 비율을 알면 그걸 쓴다.
  double _tileAspect(GalleryEntry e) {
    if (e.kind == FileKind.image) {
      final double? a = _aspects[e.path];
      if (a != null && a.isFinite && a > 0.05 && a < 20) return a;
    }
    return tileAspectFor(e.kind);
  }

  /// 사진들의 실제 가로/세로 비를 백그라운드로 읽어 스태거드 배치에 반영한다.
  ///
  /// 한 폴더에서 너무 많이 읽지 않도록 상한을 두고, 조금씩(setState 배치)
  /// 반영해 스크롤이 끊기지 않게 한다.
  Future<void> _probeAspects() async {
    // 네트워크는 원격 id로 바로 잴 수 없고, 캐시 경로로 바꾸면 전부 내려받게 된다.
    if (_source?.kind == 'net') return;
    final List<GalleryEntry> images = <GalleryEntry>[
      for (final GalleryEntry e in _entries)
        if (e.kind == FileKind.image) e,
    ];
    if (images.isEmpty) return;
    const int cap = 400;
    final List<GalleryEntry> target = images.length > cap
        ? images.sublist(0, cap)
        : images;
    int done = 0;
    for (final GalleryEntry e in target) {
      if (!mounted) return;
      final ImageSize? size = await ImageSizeProbe.instance.size(
        e.path,
        sizeBytes: e.size,
        mtimeMs: e.mtimeMs,
      );
      done++;
      if (size != null && size.width > 0 && size.height > 0) {
        _aspects[e.path] = size.aspect;
      }
      if (done % 20 == 0 && mounted) setState(() {});
    }
    if (mounted) setState(() {});
  }

  /// 자세히 목록에 붙는 수정/생성 시각 줄.
  String _detailLine(GalleryEntry e) => formatTimesLine(
        modifiedMs: e.mtimeMs > 0 ? e.mtimeMs : null,
        createdMs: _createdMs[e.path],
      );

  /// 스크롤로 숨겨질 때 아래로 내려가는 하단 툴바(레이아웃은 그대로).
  Widget _chromeToolbar(BuildContext context, int count) {
    return ListenableBuilder(
      listenable: widget.chrome,
      builder: (BuildContext context, Widget? child) => ClipRect(
        child: AnimatedSlide(
          offset: widget.chrome.visible ? Offset.zero : const Offset(0, 1),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: child,
        ),
      ),
      child: _toolbar(context, count),
    );
  }

  Widget _toolbar(BuildContext context, int count) {
    // 설정(보기 방식/스크롤 방향/정렬)이 바뀌면 아이콘도 바로 따라 바뀌어야 한다.
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, Widget? _) => _toolbarContent(context, count),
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
                    hintText: '이 폴더에서 이름 검색',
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
                            tooltip: '검색',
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
                  PopupMenuButton<String>(
                    icon: Icon(_tileViewIcon(s)),
                    tooltip: '보기 방식',
                    onSelected: (String v) {
                      switch (v) {
                        case 'grid':
                          s.setTileView(staggered: false);
                        case 'staggered-h':
                          s.setTileView(
                              staggered: true, kind: StaggerKind.horizontal);
                        case 'staggered-v':
                          s.setTileView(
                              staggered: true, kind: StaggerKind.vertical);
                        case 'staggered-b':
                          s.setTileView(
                              staggered: true, kind: StaggerKind.both);
                      }
                    },
                    itemBuilder: (BuildContext context) =>
                        <PopupMenuEntry<String>>[
                      _tileViewItem(
                        value: 'grid',
                        icon: Icons.grid_view,
                        label: '그리드',
                        checked: _tileViewKey(s) == 'grid',
                      ),
                      _tileViewItem(
                        value: 'staggered-h',
                        icon: Icons.view_day,
                        label: '엇갈림 가로',
                        checked: _tileViewKey(s) == 'staggered-h',
                      ),
                      _tileViewItem(
                        value: 'staggered-v',
                        icon: Icons.view_week,
                        label: '엇갈림 세로',
                        checked: _tileViewKey(s) == 'staggered-v',
                      ),
                      _tileViewItem(
                        value: 'staggered-b',
                        icon: Icons.view_quilt,
                        label: '엇갈림 양방',
                        checked: _tileViewKey(s) == 'staggered-b',
                      ),
                    ],
                  ),
                  IconButton(
                    icon: Icon(s.galleryAxis == GalleryAxis.vertical
                        ? Icons.swap_vert
                        : Icons.swap_horiz),
                    tooltip: s.galleryAxis == GalleryAxis.vertical
                        ? '스크롤 방향: 세로 (누르면 가로)'
                        : '스크롤 방향: 가로 (누르면 세로)',
                    onPressed: () => s.setGalleryAxis(
                      s.galleryAxis == GalleryAxis.vertical
                          ? GalleryAxis.horizontal
                          : GalleryAxis.vertical,
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.sort),
                    tooltip: '정렬',
                    onSelected: (String v) {
                      setState(() {
                        if (v == 'asc' || v == 'desc') {
                          _sortAsc = v == 'asc';
                        } else if (v == 'name') {
                          _sortBy = LocalSortBy.name;
                        } else if (v == 'size') {
                          _sortBy = LocalSortBy.size;
                        } else if (v == 'type') {
                          _sortBy = LocalSortBy.type;
                        } else if (v == 'date') {
                          _sortBy = LocalSortBy.date;
                        }
                      });
                    },
                    itemBuilder: (BuildContext context) =>
                        <PopupMenuEntry<String>>[
                      CheckedPopupMenuItem<String>(
                        value: 'name',
                        checked: _sortBy == LocalSortBy.name,
                        child: const Text('이름'),
                      ),
                      CheckedPopupMenuItem<String>(
                        value: 'size',
                        checked: _sortBy == LocalSortBy.size,
                        child: const Text('크기'),
                      ),
                      CheckedPopupMenuItem<String>(
                        value: 'type',
                        checked: _sortBy == LocalSortBy.type,
                        child: const Text('종류'),
                      ),
                      CheckedPopupMenuItem<String>(
                        value: 'date',
                        checked: _sortBy == LocalSortBy.date,
                        child: const Text('날짜'),
                      ),
                      const PopupMenuDivider(),
                      CheckedPopupMenuItem<String>(
                        value: 'asc',
                        checked: _sortAsc,
                        child: const Text('오름차순'),
                      ),
                      CheckedPopupMenuItem<String>(
                        value: 'desc',
                        checked: !_sortAsc,
                        child: const Text('내림차순'),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.zoom_out),
                    tooltip: '줌 아웃',
                    onPressed: s.zoomOutEntries,
                  ),
                  IconButton(
                    icon: const Icon(Icons.zoom_in),
                    tooltip: '줌 인',
                    onPressed: s.zoomInEntries,
                  ),
                  IconButton(
                    icon: Icon(s.galleryContentLabels
                        ? Icons.label
                        : Icons.label_off_outlined),
                    tooltip: s.galleryContentLabels
                        ? '사진·동영상 라벨 끄기'
                        : '사진·동영상 라벨 켜기',
                    onPressed: () =>
                        s.setGalleryContentLabels(!s.galleryContentLabels),
                  ),
                  IconButton(
                    icon: Icon(s.gallerySplitFolders
                        ? Icons.folder_copy
                        : Icons.folder_copy_outlined),
                    tooltip: '폴더/파일 분리',
                    onPressed: () =>
                        s.setGallerySplitFolders(!s.gallerySplitFolders),
                  ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      '$count개',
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

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 사용자가 고를 수 있는 목록 보기 키(자세히/간결은 줌으로만 들어간다).
String _tileViewKey(SettingsStore s) {
  if (s.entryViewMode != EntryViewMode.staggered) return 'grid';
  return switch (s.entryStaggerKind) {
    StaggerKind.horizontal => 'staggered-h',
    StaggerKind.both => 'staggered-b',
    StaggerKind.vertical => 'staggered-v',
  };
}

/// 보기 방식 버튼 아이콘.
///
/// 엇갈림은 '어느 쪽으로 흐르는 물결인지'를 그대로 그린다.
/// - 세로 흐름(열마다 높이가 다름) → 세로 막대
/// - 가로 흐름(행마다 높이가 다름) → 가로 막대
/// - 양방(가로·세로 섞인 모자이크) → 모자이크
IconData _tileViewIcon(SettingsStore s) => switch (_tileViewKey(s)) {
      'staggered-v' => Icons.view_week,
      'staggered-h' => Icons.view_day,
      'staggered-b' => Icons.view_quilt,
      _ => Icons.grid_view,
    };

/// 보기 방식 메뉴 항목(아이콘 + 이름).
CheckedPopupMenuItem<String> _tileViewItem({
  required String value,
  required IconData icon,
  required String label,
  required bool checked,
}) {
  return CheckedPopupMenuItem<String>(
    value: value,
    checked: checked,
    child: Row(
      children: <Widget>[
        Icon(icon, size: 18, color: Colors.white70),
        const SizedBox(width: 10),
        Text(label),
      ],
    ),
  );
}

String _fmtSize(int bytes) {
  if (bytes <= 0) return '';
  const List<String> units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  double v = bytes.toDouble();
  int i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  final String num = v >= 100 || i == 0 ? v.round().toString() : v.toStringAsFixed(1);
  return '$num ${units[i]}';
}

/// 소스가 없을 때 보여주는 연결 안내.
class _Setup extends StatelessWidget {
  final bool busy;
  final VoidCallback onDirect;
  final VoidCallback onSaf;

  const _Setup({
    required this.busy,
    required this.onDirect,
    required this.onSaf,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      children: <Widget>[
        const Icon(Icons.photo_library_outlined, size: 48),
        const SizedBox(height: 12),
        const Text(
          '로컬 저장소 연결',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Android 11+ 보안 정책상 폴더 권한(SAF)을 부여하거나 전체 파일 접근을 허용해야 합니다.',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: busy ? null : onDirect,
          icon: const Icon(Icons.sd_storage),
          label: const Text('전체 파일 접근 허용'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy ? null : onSaf,
          icon: const Icon(Icons.folder_open),
          label: const Text('폴더 선택'),
          style:
              OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }
}

/// 상단 경로 바. 각 세그먼트를 누르면 그 위치로 이동한다.
class _Breadcrumb extends StatelessWidget {
  final List<GalleryEntry> stack;
  final int index;
  final ValueChanged<int> onGoTo;

  const _Breadcrumb({
    required this.stack,
    required this.index,
    required this.onGoTo,
  });

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < stack.length; i++) {
      if (i > 0) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text('▸',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        ));
      }
      final bool current = i == index;
      children.add(InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => onGoTo(i),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Text(
            stack[i].name,
            style: TextStyle(
              fontSize: 12,
              fontWeight: current ? FontWeight.w700 : FontWeight.w400,
              color: current
                  ? theme.colorScheme.primary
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

/// 폴더 타일: 내부 첫 이미지/책 표지를 배경으로, 없으면 폴더 아이콘.
class _FolderThumb extends StatelessWidget {
  final GalleryEntry entry;
  final Future<String?> cover;
  final double radius;
  final double extent;

  const _FolderThumb({
    required this.entry,
    required this.cover,
    required this.radius,
    required this.extent,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: FutureBuilder<String?>(
        future: cover,
        builder: (BuildContext context, AsyncSnapshot<String?> snap) {
          final String? path = snap.data;
          if (path == null) {
            return Container(
              color: scheme.surfaceContainerHighest,
              alignment: Alignment.center,
              child: const Icon(Icons.folder, size: 44, color: Color(0xFFFFB300)),
            );
          }
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              FileThumb(
                path: path,
                extent: extent,
                fit: BoxFit.cover,
                fallback: Container(
                  color: scheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: const Icon(Icons.folder,
                      size: 44, color: Color(0xFFFFB300)),
                ),
              ),
              const Positioned(
                left: 4,
                top: 4,
                child: Icon(Icons.folder, size: 18, color: Color(0xFFFFB300)),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 이미지/동영상 타일.
class _ImageThumb extends StatelessWidget {
  final Future<String?> path;
  final bool isVideo;
  final double radius;
  final IconData icon;
  final double extent;

  const _ImageThumb({
    required this.path,
    required this.isVideo,
    required this.radius,
    required this.icon,
    required this.extent,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: FutureBuilder<String?>(
        future: path,
        builder: (BuildContext context, AsyncSnapshot<String?> snap) {
          final String? p = snap.data;
          if (p == null) return _placeholder(scheme);
          // 일반 사진은 [FileThumb]가 버킷 크기로 디코드하고,
          // GIF/WebP는 [FileThumb]가 AnimatedThumb에 위임해 재생 정책을 그대로 쓴다.
          return FileThumb(
            path: p,
            extent: extent,
            // 잘림 없이 원본 전체가 보이게.
            fit: BoxFit.contain,
            fallback: _placeholder(scheme),
            overlay: isVideo
                ? const Center(
                    child: Icon(Icons.play_circle_outline,
                        size: 40, color: Colors.white),
                  )
                : null,
          );
        },
      ),
    );
  }

  Widget _placeholder(ColorScheme scheme) => Container(
        color: scheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Icon(icon, size: 32, color: scheme.onSurfaceVariant),
      );
}

/// 책파일 타일: 첫장 표지 + 우하단 형식 라벨.
class _CoverThumb extends StatelessWidget {
  final Future<String?> cover;
  final String label;
  final double radius;
  final double extent;
  final IconData icon;

  const _CoverThumb({
    required this.cover,
    required this.label,
    required this.radius,
    required this.extent,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          FutureBuilder<String?>(
            future: cover,
            builder: (BuildContext context, AsyncSnapshot<String?> snap) {
              final String? p = snap.data;
              if (p == null) {
                return Container(
                  color: scheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: Icon(icon, size: 36, color: scheme.onSurfaceVariant),
                );
              }
              return FileThumb(
                path: p,
                extent: extent,
                fit: BoxFit.cover,
                fallback: Container(
                  color: scheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: Icon(icon, size: 36, color: scheme.onSurfaceVariant),
                ),
              );
            },
          ),
          if (label.isNotEmpty)
            Positioned(
              right: 4,
              bottom: 24,
              child: _LabelChip(text: label),
            ),
        ],
      ),
    );
  }
}

/// 텍스트 파일 타일: 앞부분을 고정폭으로 그린다.
class _TextThumb extends StatelessWidget {
  final Future<TextPreviewData?> text;
  final String label;
  final double radius;

  const _TextThumb({
    required this.text,
    required this.label,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: scheme.surfaceContainerHighest,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(6),
              child: FutureBuilder<TextPreviewData?>(
                future: text,
                builder:
                    (BuildContext context, AsyncSnapshot<TextPreviewData?> snap) {
                  final String body = snap.data?.text ?? '';
                  if (body.trim().isEmpty) {
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Text(
                      body,
                      maxLines: 12,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 8,
                        height: 1.2,
                        fontFamily: 'monospace',
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  );
                },
              ),
            ),
            if (label.isNotEmpty)
              Positioned(right: 4, bottom: 24, child: _LabelChip(text: label)),
          ],
        ),
      ),
    );
  }
}

/// 그 밖의 파일 타일: 회색 블록 + 확장자.
class _OtherThumb extends StatelessWidget {
  final String label;

  const _OtherThumb({required this.label});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHigh,
      alignment: Alignment.center,
      child: Text(
        label.isEmpty ? 'FILE' : label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _LabelChip extends StatelessWidget {
  final String text;

  const _LabelChip({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
