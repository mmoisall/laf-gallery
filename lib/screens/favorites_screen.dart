import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/archive_utils.dart';
import '../data/book_document.dart';
import '../data/cover_cache.dart';
import '../data/external_open.dart';
import '../data/favorites_store.dart';
import '../data/file_kinds.dart';
import '../data/history_store.dart';
import '../data/image_size_probe.dart';
import '../data/local_fs.dart';
import '../data/path_utils.dart';
import '../data/settings_store.dart';
import '../data/thumb_cache.dart';
import '../widgets.dart';
import '../widgets/entry_chrome.dart';
import '../widgets/entry_view.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'book_preview_screen.dart';
import 'folder_preview_screen.dart';
import 'gallery_mode_screen.dart';
import 'open_file.dart';
import 'reading_mode_screen.dart';

/// 즐겨찾기한 바로가기(폴더/책 파일)와 북마크(책 페이지/폴더 안 미디어) 목록.
///
/// 항목을 누르면 그 대상의 **미리보기**(책=페이지 스트립, 폴더=가운데 크게)가
/// 뜬다. ⋮ 버튼(목록 모드)이나 길게 누르기(모든 모드)로 뜨는 메뉴에서
/// 리딩모드로 열기 / 갤모드로 그 위치 열기 / 홈 화면에 바로가기 /
/// 즐겨찾기에서 제거를 고를 수 있다.
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

/// 툴바에서 고르는 목록 필터.
enum _FavFilter { all, shortcuts, bookmarks }

/// 툴바에서 고르는 정렬 기준.
enum _FavSort { added, container, name, progressAsc, progressDesc }

class _FavoritesScreenState extends State<FavoritesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _searching = false;
  String _query = '';
  _FavFilter _filter = _FavFilter.all;
  _FavSort _sort = _FavSort.added;

  /// 그룹을 고르면 그 그룹의 북마크만 보여 준다(다시 누르면 해제).
  String? _groupFilter;
  final Set<String> _selected = <String>{};

  bool get _selecting => _selected.isNotEmpty;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 필터·검색·정렬을 적용한 목록(저장 순서 = 추가한 순서).
  List<FavoriteEntry> get _entries {
    final String q = _query.trim().toLowerCase();
    final List<FavoriteEntry> out = <FavoriteEntry>[
      for (final FavoriteEntry e in FavoritesStore.instance.entries)
        if (_matchFilter(e) &&
            (_groupFilter == null ||
                (e.kind == FavoriteKind.bookmark &&
                    e.groupId == _groupFilter)) &&
            (q.isEmpty ||
                e.name.toLowerCase().contains(q) ||
                e.path.toLowerCase().contains(q)))
          e,
    ];
    switch (_sort) {
      case _FavSort.added:
        break;
      case _FavSort.container:
        out.sort((FavoriteEntry a, FavoriteEntry b) {
          final int byOwner = naturalCompare(_containerName(a), _containerName(b));
          return byOwner != 0 ? byOwner : a.index.compareTo(b.index);
        });
      case _FavSort.name:
        out.sort((FavoriteEntry a, FavoriteEntry b) => naturalCompare(a.name, b.name));
      case _FavSort.progressAsc:
        out.sort((FavoriteEntry a, FavoriteEntry b) =>
            _progressOf(a).compareTo(_progressOf(b)));
      case _FavSort.progressDesc:
        out.sort((FavoriteEntry a, FavoriteEntry b) =>
            _progressOf(b).compareTo(_progressOf(a)));
    }
    return out;
  }

  /// 북마크 진행도(0~1). 전체 페이지를 모르면 순번으로 비교한다.
  double _progressOf(FavoriteEntry e) {
    final int total = HistoryStore.instance.byId(_pathOf(e))?.pageCount ?? 0;
    return total > 1 ? (e.index + 1) / total : (e.index + 1).toDouble();
  }

  bool _matchFilter(FavoriteEntry e) => switch (_filter) {
    _FavFilter.all => true,
    _FavFilter.shortcuts => e.kind == FavoriteKind.shortcut,
    _FavFilter.bookmarks => e.kind == FavoriteKind.bookmark,
  };

  String _filterLabel(_FavFilter f) => switch (f) {
    _FavFilter.all => tr('전체'),
    _FavFilter.shortcuts => tr('바로가기'),
    _FavFilter.bookmarks => tr('북마크'),
  };

  String _sortLabel(_FavSort s) => switch (s) {
    _FavSort.added => tr('추가된 순'),
    _FavSort.container => tr('소속 순'),
    _FavSort.name => tr('이름 순'),
    _FavSort.progressAsc => tr('진행도 ↑'),
    _FavSort.progressDesc => tr('진행도 ↓'),
  };

  @override
  Widget build(BuildContext context) {
    final double strip = ShellInsets.stripOf(context);
    return Scaffold(
      appBar: _selecting ? _selectionBar(strip) : _normalBar(strip),
      body: ListenableBuilder(
        // 줌(열 수)·라벨 반전 설정이 바뀌면 곧바로 다시 그린다.
        listenable: Listenable.merge(<Listenable>[
          FavoritesStore.instance,
          SettingsStore.instance,
        ]),
        builder: (BuildContext context, _) {
          if (FavoritesStore.instance.entries.isEmpty) {
            return _emptyState(context, strip);
          }
          final List<FavoriteEntry> all = _entries;
          final List<FavoriteEntry> shortcuts = <FavoriteEntry>[
            for (final FavoriteEntry e in all)
              if (e.kind == FavoriteKind.shortcut) e,
          ];
          final List<FavoriteEntry> bookmarks = <FavoriteEntry>[
            for (final FavoriteEntry e in all)
              if (e.kind == FavoriteKind.bookmark) e,
          ];
          final bool showEmptyHints = _filter == _FavFilter.all &&
              _query.trim().isEmpty &&
              _groupFilter == null;
          final bool showShortcuts = _filter != _FavFilter.bookmarks &&
              (shortcuts.isNotEmpty || showEmptyHints);
          final bool showBookmarks = _filter != _FavFilter.shortcuts &&
              (bookmarks.isNotEmpty || showEmptyHints);
          return ListView(
            padding: EdgeInsets.only(top: strip + 4, bottom: 12),
            children: <Widget>[
              if (showShortcuts)
                SectionHeader(
                  title: tr('바로가기'),
                  trailing: '${shortcuts.length}${tr('개')}',
                ),
              if (showShortcuts)
                _section(
                  context,
                  shortcuts,
                  emptyTitle: tr('즐겨찾기한 폴더·책 파일이 없습니다'),
                  emptyHint: tr('탐색기나 미리보기에서 ★를 누르면 여기에 추가됩니다.'),
                ),
              if (showShortcuts && showBookmarks) const SizedBox(height: 4),
              // 그룹은 바로가기와 북마크 사이에 둔다.
              if (_filter != _FavFilter.bookmarks) _groupSection(context),
              if (showBookmarks)
                SectionHeader(
                  title: tr('북마크'),
                  trailing: '${bookmarks.length}${tr('개')}',
                ),
              if (showBookmarks)
                _section(
                  context,
                  bookmarks,
                  emptyTitle: tr('북마크한 페이지가 없습니다'),
                  emptyHint: tr('책 갤러리에서 \'북마크\'를 누르면 페이지가 여기에 추가됩니다.'),
                ),
              if (all.isEmpty) _noMatchHint(context),
            ],
          );
        },
      ),
      bottomNavigationBar: _toolbar(context),
    );
  }

  /// 검색·필터로 아무것도 남지 않았을 때의 안내.
  Widget _noMatchHint(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: Text(
        _query.isEmpty ? tr('이 종류의 즐겨찾기가 없습니다') : tr('검색 결과가 없습니다'),
        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
      ),
    );
  }

  PreferredSizeWidget _normalBar(double strip) {
    return PreferredSize(
      preferredSize: Size.fromHeight(kToolbarHeight + strip),
      child: Padding(
        padding: EdgeInsets.only(top: strip),
        child: AppBar(
          title: Text(tr('즐겨찾기')),
          actions: <Widget>[
            ListenableBuilder(
              listenable: FavoritesStore.instance,
              builder: (BuildContext context, _) => IconButton(
                tooltip: tr('즐겨찾기 전체 비우기'),
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: FavoritesStore.instance.entries.isEmpty
                    ? null
                    : () => _clearAll(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 선택모드 상단 바: 개수 · 해제 · 일괄 열기 · 전체 선택.
  PreferredSizeWidget _selectionBar(double strip) {
    final List<FavoriteEntry> visible = _entries;
    final bool all = visible.isNotEmpty &&
        visible.every((FavoriteEntry e) => _selected.contains(e.id));
    return PreferredSize(
      preferredSize: Size.fromHeight(kToolbarHeight + strip),
      child: Padding(
        padding: EdgeInsets.only(top: strip),
        child: AppBar(
          leading: IconButton(
            key: const Key('fav_select_close'),
            tooltip: tr('선택 해제'),
            icon: const Icon(Icons.close),
            onPressed: _clearSelection,
          ),
          title: Text('${_selected.length}${tr('개 선택')}'),
          actions: <Widget>[
            if (_onlySelected() case final FavoriteEntry only)
              PopupMenuButton<String>(
                key: const Key('fav_actions'),
                tooltip: tr('더보기'),
                onSelected: (String v) => _onMenuAction(context, only, v),
                itemBuilder: (BuildContext c) => <PopupMenuEntry<String>>[
                  for (final ({String value, String label}) a in _actions(only))
                    PopupMenuItem<String>(
                      value: a.value,
                      child: Text(a.label),
                    ),
                ],
              ),
            IconButton(
              key: const Key('fav_open_selected'),
              tooltip: tr('선택한 항목 열기'),
              icon: const Icon(Icons.play_arrow_rounded),
              onPressed: _selected.isEmpty ? null : _openSelected,
            ),
            IconButton(
              key: const Key('fav_remove_selected'),
              tooltip: tr('즐겨찾기에서 제거'),
              icon: const Icon(Icons.delete_outline),
              onPressed: _selected.isEmpty ? null : _removeSelected,
            ),
            IconButton(
              key: const Key('fav_select_all'),
              tooltip: all ? tr('전체 해제') : tr('전체 선택'),
              icon: Icon(all ? Icons.deselect : Icons.select_all),
              onPressed: visible.isEmpty
                  ? null
                  : () => _toggleSelectAll(visible, all),
            ),
          ],
        ),
      ),
    );
  }

  void _clearSelection() => setState(_selected.clear);

  /// 선택이 하나뿐일 때 그 항목(여러 개면 null).
  FavoriteEntry? _onlySelected() {
    if (_selected.length != 1) return null;
    for (final FavoriteEntry e in FavoritesStore.instance.entries) {
      if (_selected.contains(e.id)) return e;
    }
    return null;
  }

  void _toggleSelectAll(List<FavoriteEntry> visible, bool all) {
    setState(() {
      _selected.clear();
      if (!all) {
        for (final FavoriteEntry e in visible) {
          _selected.add(e.id);
        }
      }
    });
  }

  /// 선택한 항목들을 즐겨찾기에서 지운다.
  void _removeSelected() {
    final int count = _selected.length;
    for (final String id in _selected.toList()) {
      FavoritesStore.instance.remove(id);
    }
    setState(_selected.clear);
    _toast(context, '${tr('즐겨찾기에서 ')}${count}${tr('개를 제거했습니다')}');
  }

  /// 선택한 항목들을 리딩모드로 한 번에 연다(폴더 바로가기는 첫 항목부터).
  void _openSelected() {
    final List<FavoriteEntry> list = <FavoriteEntry>[
      for (final FavoriteEntry e in _entries)
        if (_selected.contains(e.id)) e,
    ];
    if (list.isEmpty) return;
    _openInReading(context, list);
  }

  /// 하단 툴바(갤모드처럼): 검색 · 보기 방식 · 정렬 · 필터 · 선택 · 개수.
  Widget _toolbar(BuildContext context) {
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
                  key: const Key('fav_search'),
                  controller: _searchCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (String v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: tr('이름·경로 검색'),
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            SizedBox(
              height: 52,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          _toolIcon(
                            key: const Key('fav_search_toggle'),
                            label: tr('검색'),
                            icon: _searching ? Icons.close : Icons.search,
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
                          _toolIcon(
                            key: const Key('fav_zoom_out'),
                            label: tr('줌 아웃'),
                            icon: Icons.zoom_out,
                            onPressed: s.zoomOutEntries,
                          ),
                          _toolIcon(
                            key: const Key('fav_zoom_in'),
                            label: tr('줌 인'),
                            icon: Icons.zoom_in,
                            onPressed: s.zoomInEntries,
                          ),
                          PopupMenuButton<_FavSort>(
                            key: const Key('fav_sort'),
                            tooltip: '${tr('정렬: ')}${_sortLabel(_sort)}',
                            icon: const Icon(Icons.sort),
                            onSelected: (_FavSort v) =>
                                setState(() => _sort = v),
                            itemBuilder: (BuildContext c) =>
                                <PopupMenuEntry<_FavSort>>[
                                  for (final _FavSort v in _FavSort.values)
                                    CheckedPopupMenuItem<_FavSort>(
                                      value: v,
                                      checked: _sort == v,
                                      child: Text(_sortLabel(v)),
                                    ),
                                ],
                          ),
                          PopupMenuButton<_FavFilter>(
                            key: const Key('fav_filter'),
                            tooltip: '${tr('보기: ')}${_filterLabel(_filter)}',
                            icon: Icon(
                              _filter == _FavFilter.all
                                  ? Icons.filter_alt_outlined
                                  : Icons.filter_alt,
                            ),
                            onSelected: (_FavFilter v) =>
                                setState(() => _filter = v),
                            itemBuilder: (BuildContext c) =>
                                <PopupMenuEntry<_FavFilter>>[
                                  for (final _FavFilter v in _FavFilter.values)
                                    CheckedPopupMenuItem<_FavFilter>(
                                      value: v,
                                      checked: _filter == v,
                                      child: Text(_filterLabel(v)),
                                    ),
                                ],
                          ),
                          _toolIcon(
                            key: const Key('fav_group_add'),
                            label: tr('그룹 추가'),
                            icon: Icons.folder_special_outlined,
                            onPressed: () => _createGroup(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      '${tr('총 ')}${_entries.length}${tr('개')}',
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

  /// 선택 버튼: 목록 전체를 고르거나(선택모드 진입) 선택을 비운다.
  void _toggleSelectMode() {
    final List<FavoriteEntry> visible = _entries;
    if (_selecting) {
      _clearSelection();
      return;
    }
    if (visible.isEmpty) return;
    setState(() => _selected.add(visible.first.id));
  }

  Widget _toolIcon({
    required Key key,
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      key: key,
      tooltip: label,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 38, minHeight: 40),
      icon: Icon(icon, size: 22),
    );
  }

  /// 한 섹션의 목록. 비어 있으면 무엇을 하면 채워지는지 안내한다.
  ///
  /// 부모 [ListView] 안에 들어가므로 [EntryView.shrinkWrap]으로 그린다.
  Widget _section(
    BuildContext context,
    List<FavoriteEntry> items, {
    required String emptyTitle,
    required String emptyHint,
  }) {
    final bool invert = SettingsStore.instance.invertLabelOnBright;
    final Map<String, FavoriteEntry> byId = <String, FavoriteEntry>{
      for (final FavoriteEntry e in items) e.id: e,
    };
    return EntryView(
      mode: SettingsStore.instance.entryViewMode,
      columns: SettingsStore.instance.entryColumns,
      staggerKind: SettingsStore.instance.entryStaggerKind,
      labelFontScale: SettingsStore.instance.favoritesLabelFontScale,
      shrinkWrap: true,
      // 갤모드 일반 미디어와 같은 타일: 모서리 라운딩 없음.
      tileRadius: 0,
      invertLabelOnBright: invert,
      onZoomIn: SettingsStore.instance.zoomInEntries,
      onZoomOut: SettingsStore.instance.zoomOutEntries,
      thumbBuilder: (EntryItem item, double extent) {
        final FavoriteEntry? e = byId[item.id];
        return e == null
            ? const SizedBox.shrink()
            : _FavoriteThumb(entry: e, extent: extent);
      },
      empty: _sectionHint(context, emptyTitle, emptyHint),
      items: <EntryItem>[
        for (final FavoriteEntry e in items) _item(context, e),
      ],
    );
  }

  Widget _sectionHint(BuildContext context, String title, String hint) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 2),
          Text(
            hint,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// 둘 다 비었을 때의 첫 화면 안내.
  Widget _emptyState(BuildContext context, double strip) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(top: strip),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.star_border_rounded,
                size: 56,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                tr('즐겨찾기가 비어 있습니다'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                tr('탐색기나 미리보기에서 ★를 누르면 폴더·책 바로가기가,\n'
                    '책 갤러리에서 북마크를 누르면 페이지가 여기에 모입니다.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  EntryItem _item(BuildContext context, FavoriteEntry e) {
    final bool bookmark = e.kind == FavoriteKind.bookmark;
    return EntryItem(
      id: e.id,
      // 북마크는 담긴 책/폴더 이름을 제목으로, '3/300'처럼 페이지를 부제로.
      title: bookmark ? _containerName(e) : e.name,
      subtitle: bookmark ? _bookmarkProgress(e) : _subtitleOf(e),
      // 자세히 목록에서는 담고 있는 폴더 경로까지 보여 준다.
      detail: e.location.isEmpty ? null : e.location,
      // 갤모드 타일과 같은 규칙: 책은 표지 비율, 그림은 실제 그림 비율.
      aspect: _tileAspectOf(e),
      selected: _selected.contains(e.id),
      trailing: _selecting ? null : _menuButton(context, e),
      onTap: () => _selecting
          ? _toggleSelected(e)
          : (bookmark ? _openBookmark(context, e) : _openPreview(context, e)),
      onLongPress: () => _toggleSelected(e, force: true),
    );
  }

  /// 즐겨찾기가 가리키는 담긴 대상 이름(책 파일 이름 또는 폴더 이름).
  String _containerName(FavoriteEntry e) {
    final String path = _pathOf(e);
    final int i = path.lastIndexOf(RegExp(r'[/\\]'));
    final String base = i >= 0 ? path.substring(i + 1) : path;
    return base.isEmpty ? e.name : base;
  }

  /// 그림 북마크의 실제 비율(갤모드처럼) — 알아낸 것만 담는다.
  final Map<String, double> _aspects = <String, double>{};
  final Set<String> _probing = <String>{};

  /// 타일 세로/가로 비. 책은 표지 비율, 그림은 실제 그림 비율, 그 밖은 종류별 비율.
  double _tileAspectOf(FavoriteEntry e) {
    if (_isBook(e)) return tileAspectFor(FileKind.book);
    if (e.kind != FavoriteKind.bookmark) return 1;
    final double? known = _aspects[e.id];
    if (known != null) return known;
    _probeAspect(e);
    return tileAspectFor(fileKindOf(e.name));
  }

  /// 그려질 그림의 실제 비율을 한 번만 알아내 타일 모양을 맞춘다.
  void _probeAspect(FavoriteEntry e) {
    if (!_probing.add(e.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) async {
      final String? p = await _bookmarkMediaPath(e);
      if (p == null || p.isEmpty) return;
      final ImageSize? size = await ImageSizeProbe.instance.size(p);
      if (!mounted || size == null || size.width <= 0 || size.height <= 0) return;
      setState(() => _aspects[e.id] = size.aspect);
    });
  }

  /// 폴더 안 미디어 북마크의 전체 개수(폴더를 읽어 채운다).
  final Map<String, int> _totals = <String, int>{};
  final Set<String> _probingTotals = <String>{};

  /// 북마크 부제: '12/81 - 15%'(현재/전체 - 진행률). 전체를 모르면 현재 페이지만.
  String _bookmarkProgress(FavoriteEntry e) {
    final int page = e.index + 1;
    final int total = _bookmarkTotal(e);
    if (total <= 1) return '$page';
    final int pct = (page / total * 100).round();
    return '$page/$total - $pct%';
  }

  /// 전체 장수: 책은 읽기 기록의 페이지 수, 폴더 안 미디어는 그 폴더의 개수.
  int _bookmarkTotal(FavoriteEntry e) {
    if (_isBook(e)) {
      return HistoryStore.instance.byId(_pathOf(e))?.pageCount ?? 0;
    }
    final int? known = _totals[e.path];
    if (known != null) return known;
    _probeTotal(e);
    return 0;
  }

  /// 폴더 안 미디어 개수를 한 번만 세어 부제에 반영한다.
  void _probeTotal(FavoriteEntry e) {
    if (!_probingTotals.add(e.path)) return;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) async {
      final List<LocalEntry> media = await _mediaIn(e.path);
      if (!mounted || media.isEmpty) return;
      setState(() => _totals[e.path] = media.length);
    });
  }

  /// 북마크를 누르면 미리보기 없이 리딩모드로 그 페이지/항목을 바로 연다.
  Future<void> _openBookmark(BuildContext context, FavoriteEntry e) async {
    final String path = _pathOf(e);
    if (_isBook(e)) {
      await openBookReading(
        context,
        path: path,
        name: _containerName(e),
        ask: false,
        startPage: e.index,
      );
      return;
    }
    // 폴더 안 미디어: 그 폴더를 리딩모드로 열고 '담아 둔 그 항목'에서 시작한다.
    // 순번은 담은 뒤 폴더 내용이 바뀌었을 수 있으니 이름으로 다시 찾는다.
    final List<LocalEntry> media = await _mediaIn(path);
    if (media.isEmpty) {
      if (context.mounted) _toast(context, tr('이 항목을 열 수 없습니다'));
      return;
    }
    if (!context.mounted) return;
    int start = e.index.clamp(0, media.length - 1);
    final int byName = media.indexWhere((LocalEntry m) => m.name == e.name);
    if (byName >= 0) start = byName;
    final List<ReadingItem> items = <ReadingItem>[
      for (final LocalEntry m in media)
        ReadingItem.lazy(
          m.name,
          _kindOfName(m.name),
          () => _localPathOf(m.id, m.name),
          id: m.id,
        ),
    ];
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => ReadingModeScreen(
          items: items,
          start: start,
          title: _containerName(e),
        ),
      ),
    );
  }

  /// 선택 상태를 켜고 끈다. 길게 누르기는 항상 켠다(선택모드 진입).
  void _toggleSelected(FavoriteEntry e, {bool force = false}) {
    setState(() {
      if (force) {
        _selected.add(e.id);
      } else if (_selected.contains(e.id)) {
        _selected.remove(e.id);
      } else {
        _selected.add(e.id);
      }
    });
  }

  /// 북마크는 위치를, 바로가기는 종류(폴더/형식)를 한 줄로 보여 준다.
  String _subtitleOf(FavoriteEntry e) {
    if (e.kind == FavoriteKind.bookmark) {
      return _isBook(e)
          ? '${e.index + 1}${tr('페이지')}'
          : '${e.index + 1}${tr('번째')}';
    }
    if (e.isFolder) return tr('폴더');
    final String label = fileExtLabel(e.name);
    return label.isEmpty ? tr('파일') : label;
  }

  // --- 열기 ---------------------------------------------------------------

  /// 항목을 눌렀을 때: 그 대상의 미리보기 모드로 연다.
  ///
  /// - 바로가기(폴더) / 북마크(폴더 안 미디어) → 폴더 미리보기(가운데 크게)
  /// - 바로가기(책) / 북마크(책 페이지) → 책 미리보기(페이지 스트립)
  void _openPreview(BuildContext context, FavoriteEntry e) {
    if (e.kind == FavoriteKind.bookmark) {
      if (_isBook(e)) {
        showBookPreview(
          context,
          path: e.path,
          name: e.name,
          startPage: e.index,
        );
      } else {
        _previewContainingFolder(context, e, e.path);
      }
      return;
    }
    final String path = _pathOf(e);
    if (e.isFolder) {
      showFolderPreview(context, path: path, name: e.name);
      return;
    }
    if (_isBook(e)) {
      showBookPreview(context, path: path, name: e.name);
      return;
    }
    // 그 밖의 파일은 담긴 폴더를 열고 그 파일을 가운데에 둔다.
    _previewContainingFolder(context, e, path);
  }

  /// [file]이 담긴 폴더를 미리보기로 열고 [file]을 가운데에 강조한다.
  void _previewContainingFolder(
    BuildContext context,
    FavoriteEntry e,
    String file,
  ) {
    final String folder = e.location.isNotEmpty ? e.location : parentOf(file);
    if (folder.isEmpty) {
      // 담긴 폴더를 알 수 없으면(예외적인 저장값) 그 파일 자체를 연다.
      unawaited(openLocalFile(context, file));
      return;
    }
    final String name = baseName(folder);
    showFolderPreview(
      context,
      path: folder,
      name: name.isEmpty ? e.name : name,
      focusPath: file,
    );
  }

  /// 리딩모드로 연다(책은 그 페이지부터, 그 밖의 파일은 리딩모드/연결프로그램).
  void _openReading(BuildContext context, FavoriteEntry e) {
    final String path = _pathOf(e);
    if (_isBook(e)) {
      final bool bookmark = e.kind == FavoriteKind.bookmark;
      openBookReading(
        context,
        path: path,
        name: e.name,
        ask: false,
        startPage: bookmark ? e.index : null,
      );
      return;
    }
    unawaited(openLocalFile(context, path));
  }

  /// 선택한 항목들을 리딩모드로 한 번에 연다.
  ///
  /// 폴더 바로가기는 그 폴더의 첫 미디어부터, 나머지는 파일 자체를 연다.
  /// (책 페이지 북마크의 페이지 위치는 미리보기에서 바로 열 때만 적용된다.)
  void _openInReading(BuildContext context, List<FavoriteEntry> list) {
    final List<ReadingItem> items = <ReadingItem>[];
    for (final FavoriteEntry e in list) {
      final String path = _pathOf(e);
      if (e.kind == FavoriteKind.bookmark && !_isBook(e)) {
        items.add(
          ReadingItem.lazy(e.name, _kindOfName(e.name), () =>
              _bookmarkMediaPath(e)),
        );
        continue;
      }
      if (_isBook(e)) {
        items.add(ReadingItem.book(e.name, path, id: e.id));
        continue;
      }
      if (e.kind == FavoriteKind.shortcut && e.isFolder) {
        items.add(
          ReadingItem.lazy(e.name, ReadingItemKind.image, () async {
            final List<LocalEntry> media = await _mediaIn(path);
            if (media.isEmpty) return null;
            return _localPathOf(media.first.id, media.first.name);
          }),
        );
        continue;
      }
      final ReadingItemKind kind = _kindOfName(e.name);
      items.add(
        ReadingItem.lazy(e.name, kind, () => _localPathOf(path, e.name)),
      );
    }
    if (items.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => ReadingModeScreen(
          items: items,
          title: '${tr('즐겨찾기')} ${items.length}${tr('개')}',
        ),
      ),
    );
  }

  /// 갤모드로 연다(북마크는 그 위치를 강조).
  void _openGallery(BuildContext context, FavoriteEntry e) {
    if (e.kind == FavoriteKind.bookmark) {
      final String folder =
          e.location.isNotEmpty ? e.location : parentOf(e.path);
      _pushGallery(
        context,
        startPath: folder,
        highlightPath: e.path,
        mediaOnly: false,
      );
      return;
    }
    _pushGallery(
      context,
      startPath: _pathOf(e),
      highlightPath: null,
      mediaOnly: true,
    );
  }

  void _pushGallery(
    BuildContext context, {
    required String startPath,
    required String? highlightPath,
    required bool mediaOnly,
  }) {
    pushIntoTab(
      context,
      GalleryModeScreen(
        chrome: ScrollChromeController(),
        startPath: startPath.isEmpty ? null : startPath,
        highlightPath: highlightPath,
        mediaOnly: mediaOnly,
      ),
    );
  }

  // --- 메뉴 ---------------------------------------------------------------

  /// 항목의 ⋮ 메뉴(자세히/간결 목록의 트레일링).
  PopupMenuButton<String> _menuButton(BuildContext context, FavoriteEntry e) {
    return PopupMenuButton<String>(
      tooltip: tr('더보기'),
      onSelected: (String v) => _onMenuAction(context, e, v),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        for (final ({String value, String label}) a in _actions(e))
          PopupMenuItem<String>(value: a.value, child: Text(a.label)),
      ],
    );
  }

  /// 길게 누르면 뜨는 항목 메뉴(하단 시트).
  ///
  /// 그리드/엇갈림 타일에는 ⋮ 버튼을 붙일 자리가 없어 길게 누르기를 쓴다.
  void _showMenu(BuildContext context, FavoriteEntry e) {
    final String subtitle = _subtitleOf(e);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: SizedBox(
                width: 48,
                height: 48,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: _FavoriteThumb(entry: e, extent: 48),
                ),
              ),
              title: Text(
                e.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(subtitle),
            ),
            const Divider(height: 1),
            for (final ({String value, String label}) a in _actions(e))
              ListTile(
                title: Text(a.label),
                onTap: () {
                  Navigator.of(sheet).pop();
                  _onMenuAction(context, e, a.value);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// 항목 종류에 맞는 메뉴 항목들.
  List<({String value, String label})> _actions(FavoriteEntry e) {
    final bool bookmark = e.kind == FavoriteKind.bookmark;
    return <({String value, String label})>[
      (value: 'preview', label: tr('미리보기로 열기')),
      if (!e.isFolder) (value: 'reading', label: tr('리딩모드로 열기')),
      if (bookmark || e.isFolder)
        (
          value: 'gallery',
          label: bookmark ? tr('갤모드로 그 위치 열기') : tr('갤모드로 열기'),
        ),
      // 북마크는 그룹으로 묶어 둘 수 있다.
      if (bookmark) (value: 'group', label: tr('그룹에 넣기…')),
      // 홈 화면 바로가기는 파일/폴더 자체를 가리키는 바로가기에만 넣는다.
      if (!bookmark) (value: 'pin', label: tr('홈 화면에 바로가기')),
      (value: 'remove', label: tr('즐겨찾기에서 제거')),
    ];
  }

  void _onMenuAction(BuildContext context, FavoriteEntry e, String value) {
    switch (value) {
      case 'preview':
        _openPreview(context, e);
      case 'reading':
        _openReading(context, e);
      case 'gallery':
        _openGallery(context, e);
      case 'group':
        unawaited(_pickGroup(context, e));
      case 'pin':
        unawaited(_pinShortcut(context, e));
      case 'remove':
        FavoritesStore.instance.remove(e.id);
        _toast(context, tr('즐겨찾기에서 제거했습니다'));
    }
  }

  /// 북마크를 넣을 그룹을 고른다(기본 그룹 = 묶지 않음).
  Future<void> _pickGroup(BuildContext context, FavoriteEntry e) async {
    final List<FavoriteGroup> groups = FavoritesStore.instance.groups;
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => SimpleDialog(
        title: Text(tr('그룹에 넣기…')),
        children: <Widget>[
          for (final FavoriteGroup g in groups)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(g.id),
              child: Text(g.name),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(''),
            child: Text(tr('그룹 없음(기본)')),
          ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;
    FavoritesStore.instance.setEntryGroup(e.id, picked.isEmpty ? null : picked);
    if (mounted) setState(() {});
  }

  /// 새 그룹을 만든다(툴바 ＋).
  Future<void> _createGroup(BuildContext context) async {
    final String? name = await _askText(tr('그룹 만들기'), tr('그룹 이름'));
    if (name == null || name.trim().isEmpty) return;
    FavoritesStore.instance.addGroup(name);
    if (mounted) setState(() {});
  }

  /// 그룹 길게 누르기: 이름 변경 / 삭제.
  Future<void> _groupMenu(BuildContext context, FavoriteGroup g) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            leading: const Icon(Icons.drive_file_rename_outline),
            title: Text(tr('이름 변경')),
            onTap: () => Navigator.of(ctx).pop('rename'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: Text(tr('삭제')),
            onTap: () => Navigator.of(ctx).pop('delete'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (action == 'rename') {
      final String? name = await _askText(tr('이름 변경'), tr('그룹 이름'), initial: g.name);
      if (name != null && name.trim().isNotEmpty) {
        FavoritesStore.instance.renameGroup(g.id, name);
      }
    } else if (action == 'delete') {
      FavoritesStore.instance.removeGroup(g.id);
      if (_groupFilter == g.id) _groupFilter = null;
    }
    if (mounted) setState(() {});
  }

  /// 짧은 글자 입력 대화상자.
  Future<String?> _askText(String title, String hint, {String initial = ''}) {
    final TextEditingController ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (String v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(tr('저장')),
          ),
        ],
      ),
    );
  }

  /// 그룹 섹션: 그룹 목록(누르면 그 그룹 북마크만 보기, 길게 누르면 이름 변경/삭제).
  Widget _groupSection(BuildContext context) {
    final List<FavoriteGroup> groups = FavoritesStore.instance.groups;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionHeader(title: tr('그룹'), trailing: '${groups.length}개'),
        if (groups.isEmpty)
          _sectionHint(
            context,
            tr('아직 그룹이 없습니다'),
            tr('툴바의 그룹 추가(＋)로 북마크를 묶어 둘 수 있습니다.'),
          )
        else
          for (final FavoriteGroup g in groups)
            ListTile(
              key: ValueKey<String>('fav_group_${g.id}'),
              leading: const Icon(Icons.folder_special_outlined),
              title: Text(g.name),
              subtitle: Text('${_groupCount(g.id)}개'),
              selected: _groupFilter == g.id,
              trailing: _groupFilter == g.id ? const Icon(Icons.check) : null,
              onTap: () => setState(
                () => _groupFilter = _groupFilter == g.id ? null : g.id,
              ),
              onLongPress: () => unawaited(_groupMenu(context, g)),
            ),
        const SizedBox(height: 4),
      ],
    );
  }

  /// 그룹 하나에 담긴 북마크 수.
  int _groupCount(String groupId) => FavoritesStore.instance.entries
      .where((FavoriteEntry e) =>
          e.kind == FavoriteKind.bookmark && e.groupId == groupId)
      .length;

  /// 홈 화면에 바로가기를 추가한다(런처 아이콘).
  ///
  /// 지원하지 않는 기기면 안내만 하고 끝낸다.
  Future<void> _pinShortcut(BuildContext context, FavoriteEntry e) async {
    bool supported = false;
    try {
      supported = await ExternalOpen.canPinShortcut();
    } catch (_) {
      supported = false;
    }
    if (!context.mounted) return;
    if (!supported) {
      _toast(context, tr('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다'));
      return;
    }
    bool ok = false;
    try {
      ok = await ExternalOpen.pinShortcut(
        filePath: _pathOf(e),
        label: e.name,
        target: 'laf',
        mimeType: e.isFolder ? null : mimeTypeForName(e.name),
      );
    } catch (_) {
      ok = false;
    }
    if (!context.mounted) return;
    _toast(
      context,
      ok ? tr('홈 화면에 바로가기를 추가했습니다') : tr('바로가기를 추가하지 못했습니다'),
    );
  }

  /// 전체 비우기(확인 대화상자).
  Future<void> _clearAll(BuildContext context) async {
    final int count = FavoritesStore.instance.entries.length;
    if (count == 0) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(tr('즐겨찾기 비우기')),
        content: Text(
          '${tr('즐겨찾기 ')}${count}${tr('개를 모두 지울까요?\n폴더·파일 자체는 지워지지 않습니다.')}',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('비우기')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    for (final FavoriteEntry e in FavoritesStore.instance.entries) {
      FavoritesStore.instance.remove(e.id);
    }
    if (!context.mounted) return;
    _toast(context, tr('즐겨찾기를 비웠습니다'));
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 즐겨찾기 항목의 타일 썸네일.
///
/// 바로가기(폴더)는 폴더 안 첫 이미지(없으면 첫 책 파일의 표지), 책은 표지
/// ([CoverCache]), 그 밖의 파일은 그 파일 자체를 그린다. 그릴 수 없으면
/// 조용히 아이콘으로 대체한다.
class _FavoriteThumb extends StatefulWidget {
  final FavoriteEntry entry;

  /// 타일 한 변(논리 px). 썸네일 디코드 크기 힌트로도 쓴다.
  final double extent;

  const _FavoriteThumb({required this.entry, required this.extent});

  @override
  State<_FavoriteThumb> createState() => _FavoriteThumbState();
}

class _FavoriteThumbState extends State<_FavoriteThumb> {
  Future<String?>? _path;

  @override
  void initState() {
    super.initState();
    _path = _resolve();
  }

  @override
  void didUpdateWidget(covariant _FavoriteThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id) _path = _resolve();
  }

  /// 그릴 이미지의 로컬 경로(표지는 캐시 경로). 없으면 null.
  Future<String?> _resolve() {
    final FavoriteEntry e = widget.entry;
    if (_isBook(e)) return _coverOf(e.path, e.name);
    if (e.kind == FavoriteKind.shortcut && e.isFolder) {
      return _folderCoverOf(e.path);
    }
    // 폴더 안 미디어 북마크는 그 순번 항목의 그림을 쓴다.
    if (e.kind == FavoriteKind.bookmark) return _bookmarkMediaPath(e);
    return _localPathOf(e.path, e.name);
  }

  @override
  Widget build(BuildContext context) {
    final Widget fallback = _fallback(context);
    return FutureBuilder<String?>(
      future: _path,
      builder: (BuildContext context, AsyncSnapshot<String?> snap) {
        final String? path = snap.data;
        return path == null || path.isEmpty
            ? fallback
            : FileThumb(
                path: path,
                extent: widget.extent,
                fit: BoxFit.cover,
                fallback: fallback,
                overlay: _overlayOf(path),
              );
      },
    );
  }

  /// 썸네일 위에 얹는 표시(갤모드와 같은 규칙).
  Widget? _overlayOf(String path) {
    final FavoriteEntry e = widget.entry;
    // 바로가기(폴더): 갤모드처럼 왼쪽 위에 폴더 아이콘.
    if (e.kind == FavoriteKind.shortcut && e.isFolder) {
      return const Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: EdgeInsets.all(4),
          child: Icon(Icons.folder, size: 18, color: Color(0xFFFFB300)),
        ),
      );
    }
    // 바로가기(파일·책): 갤모드처럼 확장자 표시.
    if (e.kind == FavoriteKind.shortcut) {
      final String label = fileExtLabel(e.name);
      if (label.isEmpty) return null;
      return Align(
        alignment: Alignment.bottomLeft,
        child: Container(
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ),
      );
    }
    // 북마크(미디어): 동영상이면 재생 아이콘.
    return isVideoName(path)
        ? const Center(
            child: Icon(
              Icons.play_circle_outline,
              size: 32,
              color: Colors.white,
            ),
          )
        : null;
  }

  /// 썸네일을 못 그릴 때의 아이콘.
  Widget _fallback(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final FavoriteEntry e = widget.entry;
    final IconData icon;
    Color color = scheme.onSurfaceVariant;
    if (_isBook(e)) {
      icon = Icons.menu_book_outlined;
    } else if (e.kind == FavoriteKind.shortcut && e.isFolder) {
      icon = Icons.folder;
      color = const Color(0xFFFFB300);
    } else {
      icon = switch (fileKindOf(e.name)) {
        FileKind.video => Icons.movie_outlined,
        FileKind.text => Icons.description_outlined,
        FileKind.image => Icons.image_outlined,
        _ => Icons.insert_drive_file_outlined,
      };
    }
    return Container(
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      // 간결 목록처럼 아주 작은 썸네일 자리에서는 아이콘도 줄인다.
      child: Icon(
        icon,
        size: widget.extent < 40 ? 16 : 32,
        color: color,
      ),
    );
  }
}

/// 항목이 가리키는 경로(예전 저장값은 id에 들어 있다).
String _pathOf(FavoriteEntry e) => e.path.isEmpty ? e.id : e.path;

/// 책 파일을 가리키는 항목인가.
bool _isBook(FavoriteEntry e) => isBookPath(_pathOf(e));

/// 폴더 안 미디어 항목(이름 자연 정렬). 폴더 미리보기·썸네일과 같은 순서다.
Future<List<LocalEntry>> _mediaIn(String folder) async {
  final LocalFsSource? src = localSourceFromSettings();
  if (src == null || folder.isEmpty) return const <LocalEntry>[];
  List<LocalEntry> entries;
  try {
    entries = await src.list(folder);
  } catch (_) {
    return const <LocalEntry>[];
  }
  return <LocalEntry>[
    for (final LocalEntry x in entries)
      if (!x.isDir && (isImageName(x.name) || isVideoName(x.name))) x,
  ]..sort((LocalEntry a, LocalEntry b) => naturalCompare(a.name, b.name));
}

/// 북마크가 가리키는 폴더 안 미디어의 경로. 없으면 null(아이콘으로 대체).
Future<String?> _bookmarkMediaPath(FavoriteEntry e) async {
  if (e.path.isEmpty || e.index < 0) return null;
  final List<LocalEntry> media = await _mediaIn(e.path);
  if (e.index >= media.length) return null;
  final LocalEntry item = media[e.index];
  return _localPathOf(item.id, item.name);
}

/// 이름으로 리딩 항목 종류를 고른다(동영상·텍스트·그 밖은 사진).
ReadingItemKind _kindOfName(String name) => switch (fileKindOf(name)) {
  FileKind.video => ReadingItemKind.video,
  FileKind.text => ReadingItemKind.text,
  _ => ReadingItemKind.image,
};

/// 즐겨찾기 항목의 로컬 경로(SAF면 캐시로 내려받는다). 실패하면 null.
Future<String?> _localPathOf(String path, String name) async {
  if (path.isEmpty) return null;
  final LocalFsSource? src = localSourceFromSettings();
  if (src == null || src.kind == 'direct') return path;
  try {
    return await src.readToCache(path, name);
  } catch (_) {
    return null;
  }
}

/// 책 파일의 표지 캐시 경로. 실패하면 null.
Future<String?> _coverOf(String path, String name) async {
  final String? local = await _localPathOf(path, name);
  if (local == null) return null;
  try {
    final FileStat st = await File(local).stat();
    return await CoverCache.instance.coverFor(
      local,
      mtimeMs: st.modified.millisecondsSinceEpoch,
      sizeBytes: st.size,
    );
  } catch (_) {
    return null;
  }
}

/// 폴더 타일용 이미지 경로: 안의 첫 이미지, 없으면 첫 책 파일의 표지.
Future<String?> _folderCoverOf(String folder) async {
  final LocalFsSource? src = localSourceFromSettings();
  if (src == null || folder.isEmpty) return null;
  try {
    final List<LocalEntry> children = await src.list(folder);
    children.sort(
      (LocalEntry a, LocalEntry b) => naturalCompare(a.name, b.name),
    );
    for (final LocalEntry f in children) {
      if (f.isDir) continue;
      if (fileKindOf(f.name) == FileKind.image) {
        final String? local = await _localPathOf(f.id, f.name);
        if (local != null) return local;
        continue;
      }
      if (isBookName(f.name)) {
        final String? cover = await _coverOf(f.id, f.name);
        if (cover != null) return cover;
      }
    }
  } catch (_) {}
  return null;
}
