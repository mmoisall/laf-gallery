import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/archive_cache.dart';
import '../data/book_document.dart';
import '../data/book_page_groups.dart';
import '../data/favorites_store.dart';
import '../data/settings_store.dart';
import '../widgets.dart' show ScrollChromeController;
import '../widgets/entry_chrome.dart';
import '../widgets/entry_view.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'book_preview_screen.dart';
import 'open_file.dart';

/// 썸네일 동시 로딩 수 상한(메모리 폭주 방지).
const int _kMaxConcurrentLoads = 4;

/// 디코드된 썸네일 캐시 상한(장). 넘으면 가장 오래된 것부터 버린다.
const int _kThumbCacheCap = 24;

/// 페이지 항목 id 접두어(EntryView 타일 키로도 쓰인다).
const String _kPageIdPrefix = 'book_page_';
const String _kFolderIdPrefix = 'book_folder_';

/// 책파일의 페이지들을 갤러리모드와 같은 화면으로 보여준다.
///
/// 탐색기 기본 갤러리모드처럼 상단 제목 줄(뒤로/이름/⋮)이 스크롤에 따라
/// 숨고, 하단 툴바에서 검색·보기 방식·줌·읽기를 쓸 수 있다. 페이지를 누르면
/// 그 페이지부터 리딩모드가 열린다.
class BookGalleryScreen extends StatefulWidget {
  final String path;
  final String name;

  /// 제목 아래에 함께 보여줄 경로 줄(예: 현재 폴더 이름). null이면 숨긴다.
  final String? breadcrumb;

  /// 상위 화면이 넘겨주는 스크롤 크롬 컨트롤러(없으면 자체 생성).
  final ScrollChromeController? chrome;

  /// Optional page to reveal when opened. Supplying it also enters its group.
  final int? startPage;

  const BookGalleryScreen({
    super.key,
    required this.path,
    required this.name,
    this.breadcrumb,
    this.chrome,
    this.startPage,
  });

  @override
  BookGalleryScreenState createState() => BookGalleryScreenState();
}

class BookGalleryScreenState extends State<BookGalleryScreen> {
  BookDocument? _doc;
  int _pageCount = 0;
  List<BookPageGroup> _pageGroups = <BookPageGroup>[];
  final List<BookPageGroup> _groupStack = <BookPageGroup>[];
  final Map<String, BookPageGroup> _groupsById = <String, BookPageGroup>{};
  BookPageGroup? _singleRootGroup;
  List<int> _allPageIndices = <int>[];
  int? _scrollTargetPage;

  bool get _showRootGroups => _pageGroups.length > 1;

  BookPageGroup? get _currentGroup =>
      _groupStack.isNotEmpty ? _groupStack.last : _singleRootGroup;

  List<int> get _visiblePageIndices {
    if (_showRootGroups && _groupStack.isEmpty) return const <int>[];
    return _currentGroup?.pageIndices ?? _allPageIndices;
  }

  List<BookPageGroup> get _visibleGroups {
    if (_groupStack.isNotEmpty) return _groupStack.last.children;
    if (_showRootGroups) return _pageGroups;
    return _singleRootGroup?.children ?? const <BookPageGroup>[];
  }

  bool _loading = true;
  Object? _error;

  /// 문서 세대. 다시 시도 때마다 올려 이전 로딩 결과를 버린다.
  int _generation = 0;

  /// 삽입 순서 = 최근 사용 순(LRU). 마지막이 가장 최근.
  final LinkedHashMap<int, Uint8List> _cache = LinkedHashMap<int, Uint8List>();

  /// 큐에 있거나 로딩 중인 페이지 번호.
  final Set<int> _pending = <int>{};

  /// 로딩에 실패한 페이지 번호(무한 재시도 방지).
  final Set<int> _failed = <int>{};

  final Queue<int> _queue = Queue<int>();
  int _active = 0;

  /// 페이지 꾹누르기 선택모드 여부.
  bool _selecting = false;

  /// 선택모드에서 고른 페이지 번호(0부터).
  final Set<int> _selected = <int>{};

  /// 스크롤에 따라 상단 바를 숨기고 보여준다.
  late final ScrollChromeController _chrome;

  /// 페이지 타일로 스크롤할 때 쓰는 컨트롤러·키.
  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _tileKeys = <int, GlobalKey>{};
  int _startTries = 0;
  late final bool _ownsChrome;

  /// 현재 연 문서(테스트/연결용). dispose 후에는 null.
  @visibleForTesting
  BookDocument? get document => _doc;

  @override
  void initState() {
    super.initState();
    _ownsChrome = widget.chrome == null;
    _chrome = widget.chrome ?? ScrollChromeController();
    _scrollTargetPage = widget.startPage;
    _openDocument();
  }

  @override
  void dispose() {
    final BookDocument? doc = _doc;
    _doc = null;
    if (doc != null) unawaited(doc.dispose());
    if (_ownsChrome) _chrome.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // --- 문서 열기 ----------------------------------------------------------

  Future<void> _openDocument() async {
    _generation++;
    final BookDocument? previous = _doc;
    setState(() {
      _loading = true;
      _error = null;
      _pageCount = 0;
      _doc = null;
      _pageGroups = <BookPageGroup>[];
      _groupStack.clear();
      _groupsById.clear();
      _singleRootGroup = null;
      _allPageIndices = <int>[];
      _cache.clear();
      _pending.clear();
      _failed.clear();
      _queue.clear();
      _active = 0;
    });
    if (previous != null) {
      try {
        await previous.dispose();
      } catch (_) {
        // 이미 닫혔거나 닫기 실패: 무시.
      }
    }
    final BookDocument doc;
    try {
      doc = await openBookDocument(widget.path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
      return;
    }
    if (!mounted) {
      unawaited(doc.dispose());
      return;
    }

    final List<BookPageGroup> groups = buildBookPageGroups(
      pageCount: doc.pageCount,
      pageName: doc.pageName,
    );
    final Map<String, BookPageGroup> groupsById = <String, BookPageGroup>{};
    void registerGroup(BookPageGroup group) {
      groupsById[group.id] = group;
      for (final BookPageGroup child in group.children) {
        registerGroup(child);
      }
    }

    for (final BookPageGroup group in groups) {
      registerGroup(group);
    }
    final BookPageGroup? singleRootGroup =
        groups.length == 1 && !groups.single.isLoosePages
        ? groups.single
        : null;
    final List<BookPageGroup> initialPath = <BookPageGroup>[];
    final int? startPage = widget.startPage;
    if (startPage != null) {
      if (groups.length > 1) {
        initialPath.addAll(_pathToPage(groups, startPage) ?? <BookPageGroup>[]);
      } else if (singleRootGroup != null) {
        initialPath.addAll(
          _pathToPage(singleRootGroup.children, startPage) ?? <BookPageGroup>[],
        );
      }
    }

    setState(() {
      _doc = doc;
      _pageCount = doc.pageCount;
      _pageGroups = groups;
      _groupsById
        ..clear()
        ..addAll(groupsById);
      _singleRootGroup = singleRootGroup;
      _groupStack
        ..clear()
        ..addAll(initialPath);
      _allPageIndices = List<int>.generate(doc.pageCount, (int i) => i);
      _loading = false;
    });
    _scrollTargetPage = startPage;
    _startTries = 0;
    if (startPage != null) {
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted) _scrollToStartPage();
      });
    }
  }

  List<BookPageGroup>? _pathToPage(List<BookPageGroup> groups, int page) {
    for (final BookPageGroup group in groups) {
      if (group.pageIndices.contains(page)) return <BookPageGroup>[group];
      final List<BookPageGroup>? childPath = _pathToPage(group.children, page);
      if (childPath != null) return <BookPageGroup>[group, ...childPath];
    }
    return null;
  }

  /// [BookGalleryScreen.startPage] 타일이 보이도록 스크롤한다.
  ///
  /// 격자가 지연 생성이라 대상 타일이 없으면 대략의 위치로 먼저 점프한 뒤
  /// 다음 프레임에 정확히 맞춘다(즉시 열 때 화면 맨 위에 머무는 것 방지).
  void _scrollToStartPage() {
    final int? target = _scrollTargetPage;
    if (target == null || target <= 0 || target >= _pageCount) return;
    if (!_visiblePageIndices.contains(target)) return;
    if (_startTries > 8) return;
    final BuildContext? ctx = _tileKeys[target]?.currentContext;
    if (ctx == null) {
      _startTries++;
      _jumpNearPage(target);
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted) _scrollToStartPage();
      });
      return;
    }
    final double inset = _barInsets(context).top;
    final double height = MediaQuery.sizeOf(context).height;
    final double alignment = height > 0
        ? (inset / height).clamp(0.0, 0.4)
        : 0.2;
    Scrollable.ensureVisible(ctx, alignment: alignment);
  }

  /// 대상 페이지 타일이 만들어지도록 대략의 스크롤 위치로 점프한다.
  void _jumpNearPage(int page) {
    if (!_scroll.hasClients) return;
    final int position = _visiblePageIndices.indexOf(page);
    if (position < 0) return;
    final bool horizontal =
        SettingsStore.instance.galleryAxis == GalleryAxis.horizontal;
    final EntryViewMode mode = SettingsStore.instance.entryViewMode;
    final bool listMode =
        mode == EntryViewMode.detail || mode == EntryViewMode.compact;
    final int perRow = listMode ? 1 : SettingsStore.instance.entryColumns;
    final double rowExtent = _rowExtent(horizontal);
    final double offset = (position ~/ perRow) * rowExtent;
    final double max = _scroll.position.maxScrollExtent;
    if (offset <= 0 || max <= 0) return;
    _scroll.jumpTo(offset.clamp(0.0, max));
  }

  void _appendGroupPages(BookPageGroup group, List<int> pages) {
    pages.addAll(group.pageIndices);
    for (final BookPageGroup child in group.children) {
      _appendGroupPages(child, pages);
    }
  }

  List<int> _pagesInCurrentScope() {
    final BookPageGroup? group = _currentGroup;
    if (group == null) return _allPageIndices;
    final List<int> pages = <int>[];
    _appendGroupPages(group, pages);
    pages.sort();
    return pages;
  }

  void _enterGroup(BookPageGroup group) {
    setState(() {
      _groupStack.add(group);
      _selecting = false;
      _selected.clear();
    });
    _resetGroupScroll();
  }

  void _resetGroupScroll() {
    _scrollTargetPage = null;
    _startTries = 0;
    _chrome.show();
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  /// 만들어져 있는 타일 하나로 한 줄 크기(px)를 어림한다.
  double _rowExtent(bool horizontal) {
    for (final GlobalKey key in _tileKeys.values) {
      final BuildContext? c = key.currentContext;
      if (c == null) continue;
      final RenderObject? ro = c.findRenderObject();
      if (ro is RenderBox && ro.hasSize) {
        final double extent = horizontal ? ro.size.width : ro.size.height;
        if (extent > 1) return extent + 8;
      }
    }
    final Size vp = MediaQuery.sizeOf(context);
    return (horizontal ? vp.width : vp.height) * 0.5;
  }

  void _retry() => _openDocument();

  // --- 썸네일 -------------------------------------------------------------

  void _requestThumb(int index) {
    if (_cache.containsKey(index) ||
        _failed.contains(index) ||
        !_pending.add(index)) {
      return;
    }
    _queue.add(index);
    _pumpQueue();
  }

  void _pumpQueue() {
    final BookDocument? doc = _doc;
    if (doc == null) return;
    final int gen = _generation;
    while (_active < _kMaxConcurrentLoads && _queue.isNotEmpty) {
      final int index = _queue.removeFirst();
      _active++;
      _loadThumb(doc, index, gen).whenComplete(() {
        if (gen != _generation) return;
        _active--;
        if (mounted) setState(() {});
        _pumpQueue();
      });
    }
  }

  Future<void> _loadThumb(BookDocument doc, int index, int gen) async {
    try {
      // 디스크 캐시를 거친다(pdf는 페이지마다 렌더가 비싸다).
      final Uint8List bytes = await ArchiveCache.instance.pageBytesCached(
        widget.path,
        index,
        () => doc.pageBytes(index),
      );
      if (gen != _generation || !mounted) return;
      _putCache(index, bytes);
    } catch (_) {
      if (gen == _generation) _failed.add(index);
    } finally {
      _pending.remove(index);
    }
  }

  void _putCache(int index, Uint8List bytes) {
    _cache.remove(index);
    _cache[index] = bytes;
    while (_cache.length > _kThumbCacheCap) {
      _cache.remove(_cache.keys.first);
    }
  }

  Uint8List? _getCache(int index) {
    final Uint8List? bytes = _cache.remove(index);
    if (bytes != null) _cache[index] = bytes; // 최근 사용으로 이동.
    return bytes;
  }

  // --- 동작 ---------------------------------------------------------------

  void _openPage(int index) {
    // 그 페이지부터 연다(기록이 있어도 묻지 않는다).
    openBookReading(
      context,
      path: widget.path,
      name: widget.name,
      ask: false,
      startPage: index,
    );
  }

  /// 기록이 있으면 이어보기/처음부터를 묻는다.
  void _readWithAsk() {
    openBookReading(context, path: widget.path, name: widget.name);
  }

  /// 현재 묶음에서 페이지 번호를 받아 그 페이지부터 리딩모드를 연다.
  Future<void> _askPageNumber() async {
    final List<int> pages = _pagesInCurrentScope();
    if (pages.isEmpty) return;
    final int? localPage = await showDialog<int>(
      context: context,
      builder: (BuildContext ctx) => _PageInputDialog(pageCount: pages.length),
    );
    if (localPage == null || !mounted) return;
    openBookReading(
      context,
      path: widget.path,
      name: widget.name,
      ask: false,
      startPage: pages[localPage],
    );
  }

  /// 정보 미리보기(블러 배경 + 표지 + 다음 페이지)를 띄운다.
  Future<void> _openPreview() =>
      showBookPreview(context, path: widget.path, name: widget.name);

  // --- 꾹누르기 선택모드 --------------------------------------------------

  /// 페이지를 꾹 누르면 선택모드로 들어가고 그 페이지만 고른다.
  void _enterSelection(int index) {
    setState(() {
      _selecting = true;
      _selected
        ..clear()
        ..add(index);
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _toggleSelected(int index) {
    setState(() {
      if (!_selected.add(index)) _selected.remove(index);
      if (_selected.isEmpty) _selecting = false;
    });
  }

  /// 전체 선택/해제.
  void _selectAll() {
    final List<int> visiblePages = _visiblePageIndices;
    setState(() {
      if (_selected.length >= visiblePages.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(visiblePages);
      }
    });
  }

  /// 선택한 페이지들을 즐겨찾기(북마크)로 등록/해제한다.
  void _bookmarkSelected() {
    if (_selected.isEmpty) return;
    final FavoritesStore store = FavoritesStore.instance;
    final String location = _folderOf(widget.path);
    int added = 0;
    int removed = 0;
    for (final int index in (_selected.toList()..sort())) {
      final bool on = store.toggleBookmark(
        path: widget.path,
        name:
            '${widget.name} ${tr('{n}페이지').replaceAll('{n}', '${index + 1}')}',
        index: index,
        location: location,
      );
      if (on) {
        added++;
      } else {
        removed++;
      }
    }
    setState(() {});
    if (removed == 0) {
      _toast(tr('{n}개를 북마크했습니다').replaceAll('{n}', '$added'));
    } else if (added == 0) {
      _toast(tr('{n}개 북마크를 해제했습니다').replaceAll('{n}', '$removed'));
    } else {
      _toast(
        tr('{a}개 북마크 · {b}개 해제')
            .replaceAll('{a}', '$added')
            .replaceAll('{b}', '$removed'),
      );
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _onMenuAction(String value) {
    switch (value) {
      case 'preview':
        unawaited(_openPreview());
      case 'restart':
        final List<int> pages = _pagesInCurrentScope();
        openBookReading(
          context,
          path: widget.path,
          name: widget.name,
          ask: false,
          startPage: pages.isEmpty ? 0 : pages.first,
        );
    }
  }

  void _back() {
    if (_groupStack.isNotEmpty) {
      setState(() {
        _groupStack.removeLast();
        _selecting = false;
        _selected.clear();
      });
      _resetGroupScroll();
      return;
    }
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      stack.pop();
    } else {
      Navigator.maybePop(context);
    }
  }

  // --- 빌드 ---------------------------------------------------------------

  String get _subtitle {
    if (_error != null) return tr('열 수 없음');
    if (_loading) return tr('여는 중…');
    return tr('{n}페이지')
        .replaceAll('{n}', '${_currentGroup?.pageCount ?? _pageCount}');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, Widget? _) => Scaffold(
        // 위/아래 바를 화면 위에 겹쳐 그린다 — 바가 숨을 때 본문이 밀리지 않게.
        extendBodyBehindAppBar: true,
        extendBody: true,
        appBar: _selecting ? _selectionAppBar(context) : _chromeAppBar(context),
        body: _body(),
        bottomNavigationBar: _selecting
            ? _selectionBar(context)
            : _toolbar(context),
      ),
    );
  }

  /// 선택모드 앱바: 'N개 선택' + 전체/완료.
  PreferredSizeWidget _selectionAppBar(BuildContext context) {
    final double strip = ShellInsets.stripOf(context);
    final int visiblePageCount = _visiblePageIndices.length;
    final bool allSelected =
        visiblePageCount > 0 && _selected.length >= visiblePageCount;
    final Widget bar = AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: tr('선택 취소'),
        onPressed: _exitSelection,
      ),
      title: Text(tr('{n}개 선택').replaceAll('{n}', '${_selected.length}')),
      actions: <Widget>[
        TextButton(
          onPressed: _selectAll,
          child: Text(allSelected ? tr('전체 해제') : tr('전체')),
        ),
        TextButton(onPressed: _exitSelection, child: Text(tr('완료'))),
        const SizedBox(width: 4),
      ],
    );
    return PreferredSize(
      preferredSize: Size.fromHeight(kToolbarHeight + strip),
      child: Padding(
        padding: EdgeInsets.only(top: strip),
        child: bar,
      ),
    );
  }

  /// 선택모드 하단 바: 북마크 + (읽기 전용 안내) 삭제 자리.
  Widget _selectionBar(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: <Widget>[
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _selected.isEmpty ? null : _bookmarkSelected,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: Text(tr('북마크')),
              ),
              const SizedBox(width: 6),
              // 압축 파일은 읽기 전용이라 삭제·이동을 넣지 않는다.
              Tooltip(
                message: tr('압축 파일은 수정할 수 없습니다'),
                child: const IconButton(
                  icon: Icon(Icons.delete_outline),
                  onPressed: null,
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  tr('압축 파일은 수정할 수 없습니다'),
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 위/아래 바가 덮는 만큼의 스크롤 여백(바가 숨겨도 값은 그대로).
  EdgeInsets _barInsets(BuildContext context) {
    final double top =
        ShellInsets.stripOf(context) +
        MediaQuery.paddingOf(context).top +
        kToolbarHeight +
        (widget.breadcrumb != null ? 36 : 0);
    final double bottom = MediaQuery.paddingOf(context).bottom + 48;
    return EdgeInsets.only(top: top, bottom: bottom);
  }

  /// 스크롤로 숨겨질 때 위로 밀려 올라가는 앱바(제목 줄 + 경로 줄).
  PreferredSizeWidget _chromeAppBar(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double strip = ShellInsets.stripOf(context);
    final bool showCrumb = widget.breadcrumb != null;
    final double height = kToolbarHeight + (showCrumb ? 36 : 0);
    final Widget bar = AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: tr('뒤로'),
        onPressed: _back,
      ),
      title: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _groupStack.isNotEmpty ? _groupStack.last.name : widget.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium,
          ),
          Text(
            _subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
      actions: <Widget>[
        PopupMenuButton<String>(
          onSelected: _onMenuAction,
          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
            PopupMenuItem<String>(value: 'preview', child: Text(tr('정보 미리보기'))),
            PopupMenuItem<String>(value: 'restart', child: Text(tr('처음부터 읽기'))),
          ],
        ),
      ],
    );
    return PreferredSize(
      // 탭 바(오버레이) 아래에서 시작하도록 높이를 더한다.
      preferredSize: Size.fromHeight(height + strip),
      child: Padding(
        padding: EdgeInsets.only(top: strip),
        // 제목 줄과 경로 줄이 함께 스크롤에 따라 숨는다. 본문은 앱바 뒤로
        // 이어지므로(extendBodyBehindAppBar) 숨어도 빈 띠가 남지 않는다.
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
                if (showCrumb)
                  Material(
                    key: const Key('book_breadcrumb'),
                    color: theme.colorScheme.surface,
                    child: SizedBox(
                      height: 36,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            widget.breadcrumb!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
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

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _errorView();
    }
    if (_pageCount <= 0) {
      return Center(child: Text(tr('페이지가 없습니다')));
    }
    return NotificationListener<ScrollNotification>(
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
          controller: _scroll,
          tileKey: (EntryItem item) {
            if (!item.id.startsWith(_kPageIdPrefix)) return null;
            final int index = _indexOf(item.id);
            return _tileKeys.putIfAbsent(index, () => GlobalKey());
          },
          // 바가 덮는 만큼 스크롤 내용에 여백을 준다(스크롤과 함께 사라짐).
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
          thumbBuilder: (EntryItem item, double extent) {
            if (item.id.startsWith(_kFolderIdPrefix)) {
              final BookPageGroup? group =
                  _groupsById[item.id.substring(_kFolderIdPrefix.length)];
              return group == null
                  ? const SizedBox.shrink()
                  : _folderThumb(group, extent);
            }
            return _thumb(_indexOf(item.id), extent);
          },
          items: _entryItems(),
        ),
      ),
    );
  }

  /// 현재 폴더의 페이지와 바로 아래 하위 폴더를 원본 순서로 보여준다.
  List<EntryItem> _entryItems() {
    final List<_BookGalleryItem> visible =
        <_BookGalleryItem>[
          for (final int page in _visiblePageIndices)
            _BookGalleryItem.page(page),
          for (final BookPageGroup group in _visibleGroups)
            _BookGalleryItem.folder(group),
        ]..sort(
          (_BookGalleryItem a, _BookGalleryItem b) =>
              a.firstPageIndex.compareTo(b.firstPageIndex),
        );
    return <EntryItem>[
      for (final _BookGalleryItem item in visible)
        if (item.pageIndex case final int page)
          EntryItem(
            id: '$_kPageIdPrefix$page',
            title: tr('{n}페이지').replaceAll('{n}', '${page + 1}'),
            selected: _selected.contains(page),
            onTap: () => _selecting ? _toggleSelected(page) : _openPage(page),
            onLongPress: () => _enterSelection(page),
          )
        else if (item.group case final BookPageGroup group)
          EntryItem(
            id: '$_kFolderIdPrefix${group.id}',
            title: group.name,
            subtitle: tr('{n}페이지').replaceAll('{n}', '${group.pageCount}'),
            onTap: () => _enterGroup(group),
          ),
    ];
  }

  int _indexOf(String id) =>
      int.tryParse(id.substring(_kPageIdPrefix.length)) ?? 0;

  Widget _thumb(int index, double extent) {
    final Widget base = _thumbImage(index, extent);
    // 이미 북마크된 페이지는 아이콘으로 구분한다.
    if (!FavoritesStore.instance.hasBookmark(widget.path, index)) return base;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        base,
        Positioned(
          top: 4,
          left: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(Icons.bookmark, size: 16, color: Colors.amber),
            ),
          ),
        ),
      ],
    );
  }

  Widget _folderThumb(BookPageGroup group, double extent) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _thumbImage(group.firstPageIndex, extent),
        Positioned(
          top: 4,
          left: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(Icons.folder, size: 18, color: Color(0xFFFFB300)),
            ),
          ),
        ),
        Positioned(
          right: 4,
          bottom: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              child: Text(
                '${group.pageCount}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _thumbImage(int index, double extent) {
    final Uint8List? bytes = _getCache(index);
    if (bytes == null) _requestThumb(index);
    if (bytes != null) {
      final double dpr = MediaQuery.of(context).devicePixelRatio;
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: (extent * dpr).round().clamp(1, 4096),
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
            _placeholder(index, failed: true),
      );
    }
    return _placeholder(index, failed: _failed.contains(index));
  }

  Widget _placeholder(int index, {required bool failed}) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '${index + 1}',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (failed) ...<Widget>[
            const SizedBox(height: 2),
            Icon(Icons.broken_image_outlined, size: 16, color: scheme.error),
          ],
        ],
      ),
    );
  }

  // --- 하단 툴바 ----------------------------------------------------------

  Widget _toolbar(BuildContext context) {
    // 설정(보기 방식)이 바뀌면 아이콘도 바로 따라 바뀌어야 한다.
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, Widget? _) => _toolbarContent(context),
    );
  }

  Widget _toolbarContent(BuildContext context) {
    final SettingsStore s = SettingsStore.instance;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: SizedBox(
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
                        icon: const Icon(Icons.search),
                        tooltip: tr('검색'),
                        onPressed: _askPageNumber,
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
                      IconButton(
                        icon: const Icon(Icons.menu_book_outlined),
                        tooltip: tr('읽기'),
                        onPressed: _readWithAsk,
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  '${_currentGroup?.pageCount ?? _pageCount}${tr('개')}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorView() {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(tr('책을 열 수 없습니다'), style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 4),
            Text(
              widget.name,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _retry, child: Text(tr('다시 시도'))),
          ],
        ),
      ),
    );
  }
}

class _BookGalleryItem {
  final int firstPageIndex;
  final int? pageIndex;
  final BookPageGroup? group;

  const _BookGalleryItem.page(int index)
    : firstPageIndex = index,
      pageIndex = index,
      group = null;

  _BookGalleryItem.folder(BookPageGroup value)
    : firstPageIndex = value.firstPageIndex,
      pageIndex = null,
      group = value;
}

/// 페이지 번호 입력 다이얼로그(컨트롤러 수명을 스스로 관리한다).
class _PageInputDialog extends StatefulWidget {
  final int pageCount;

  const _PageInputDialog({required this.pageCount});

  @override
  State<_PageInputDialog> createState() => _PageInputDialogState();
}

class _PageInputDialogState extends State<_PageInputDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// 1부터 세는 입력을 0부터 세는 페이지로 바꾼다(범위를 넘으면 잘라낸다).
  int? _parse(String value) {
    final int? n = int.tryParse(value.trim());
    if (n == null) return null;
    final int idx = n - 1;
    if (idx < 0) return 0;
    if (idx >= widget.pageCount) return widget.pageCount - 1;
    return idx;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('페이지 번호로 열기')),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          hintText: tr('페이지 (1~{n})').replaceAll('{n}', '${widget.pageCount}'),
        ),
        onSubmitted: (String v) => Navigator.of(context).pop(_parse(v)),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('취소')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_parse(_ctrl.text)),
          child: Text(tr('열기')),
        ),
      ],
    );
  }
}

/// 파일이 든 폴더 경로(구분자를 못 찾으면 빈 문자열).
String _folderOf(String path) {
  for (int i = path.length - 1; i > 0; i--) {
    final String ch = path[i];
    if (ch == '/' || ch == '\\') return path.substring(0, i);
  }
  return '';
}
