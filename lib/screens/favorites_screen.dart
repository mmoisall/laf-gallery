import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/book_document.dart';
import '../data/favorites_store.dart';
import '../data/settings_store.dart';
import '../data/thumb_cache.dart';
import '../widgets.dart';
import '../widgets/entry_view.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'book_preview_screen.dart';
import 'gallery_mode_screen.dart';
import 'open_file.dart';

/// 즐겨찾기한 바로가기(폴더/책 파일)와 북마크(책 페이지/폴더 안 미디어) 목록.
///
/// 바로가기는 누르면 그 위치를 열고, 북마크는 선택 화면을 띄워
/// '리딩모드로 열기 / 갤모드로 그 위치 열기 / 북마크 해제' 중 고르게 한다.
class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final double strip = ShellInsets.stripOf(context);
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(kToolbarHeight + strip),
        child: Padding(
          padding: EdgeInsets.only(top: strip),
          child: AppBar(title: const Text('즐겨찾기')),
        ),
      ),
      body: ListenableBuilder(
        listenable: FavoritesStore.instance,
        builder: (BuildContext context, _) {
          final List<FavoriteEntry> entries = FavoritesStore.instance.entries;
          final List<FavoriteEntry> shortcuts = <FavoriteEntry>[
            for (final FavoriteEntry e in entries)
              if (e.kind == FavoriteKind.shortcut) e,
          ];
          final List<FavoriteEntry> bookmarks = <FavoriteEntry>[
            for (final FavoriteEntry e in entries)
              if (e.kind == FavoriteKind.bookmark) e,
          ];
          return EntryView(
            mode: SettingsStore.instance.entryViewMode,
            columns: SettingsStore.instance.entryColumns,
            scrollPadding: EdgeInsets.only(top: strip),
            onZoomIn: SettingsStore.instance.zoomInEntries,
            onZoomOut: SettingsStore.instance.zoomOutEntries,
            empty: const Center(child: Text('즐겨찾기가 비어 있습니다')),
            items: <EntryItem>[
              for (final FavoriteEntry e in shortcuts)
                _item(context, e, '바로가기'),
              for (final FavoriteEntry e in bookmarks)
                _item(context, e, '북마크'),
            ],
          );
        },
      ),
    );
  }

  EntryItem _item(BuildContext context, FavoriteEntry e, String section) {
    final bool bookmark = e.kind == FavoriteKind.bookmark;
    final bool book = _isBook(e);
    // 북마크는 'n페이지' / 'n번째'처럼 위치를 부제로, 바로가기는 담은 폴더를 보여 준다.
    final String? subtitle = bookmark
        ? (book ? '북마크 · ${e.index + 1}페이지' : '북마크 · ${e.index + 1}번째')
        : (e.location.isEmpty ? null : e.location);
    return EntryItem(
      id: e.id,
      title: e.name,
      subtitle: subtitle,
      detail: e.location.isEmpty ? null : e.location,
      group: section,
      thumb: Icon(
        bookmark
            ? (book ? Icons.bookmark_outlined : Icons.image_outlined)
            : (e.isFolder ? Icons.folder_outlined : Icons.menu_book_outlined),
        size: 40,
      ),
      trailing: IconButton(
        tooltip: '즐겨찾기 해제',
        icon: const Icon(Icons.star, size: 20),
        onPressed: () => FavoritesStore.instance.remove(e.id),
      ),
      onTap: () {
        if (bookmark) {
          unawaited(_openBookmark(context, e));
        } else {
          _openShortcut(context, e);
        }
      },
    );
  }

  /// 바로가기: 폴더면 갤러리모드, 책 파일이면 미리보기, 그 밖의 파일은 그냥 연다.
  void _openShortcut(BuildContext context, FavoriteEntry e) {
    final String path = e.path.isEmpty ? e.id : e.path;
    if (e.isFolder) {
      _pushGallery(context, startPath: path, highlightPath: null, mediaOnly: true);
      return;
    }
    if (_isBook(e)) {
      showBookPreview(context, path: path, name: e.name);
      return;
    }
    openLocalFile(context, path);
  }

  /// 북마크: 선택 화면(모달 시트)을 띄운다.
  Future<void> _openBookmark(BuildContext context, FavoriteEntry e) async {
    final bool book = _isBook(e);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => _BookmarkSheet(
        entry: e,
        isBook: book,
        onOpenReading: () {
          Navigator.of(sheet).pop();
          if (book) {
            openBookReading(
              context,
              path: e.path,
              name: e.name,
              ask: false,
              startPage: e.index,
            );
          } else {
            openLocalFile(context, e.path);
          }
        },
        onOpenGallery: () {
          Navigator.of(sheet).pop();
          final String folder =
              e.location.isNotEmpty ? e.location : _parentDir(e.path);
          _pushGallery(
            context,
            startPath: folder,
            highlightPath: e.path,
            mediaOnly: false,
          );
        },
        onRemove: () {
          Navigator.of(sheet).pop();
          FavoritesStore.instance.remove(e.id);
        },
      ),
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

  static bool _isBook(FavoriteEntry e) => isBookPath(e.path.isEmpty ? e.id : e.path);

  static String _parentDir(String path) {
    final int slash = path.lastIndexOf('/');
    final int back = path.lastIndexOf('\\');
    final int sep = slash > back ? slash : back;
    return sep > 0 ? path.substring(0, sep) : '';
  }
}

/// 북마크 선택 화면(모달 시트 본문).
///
/// 큰 썸네일과 함께 '리딩모드로 열기 / 갤모드로 그 위치 열기 / 북마크 해제'를
/// 제공한다. 각 버튼은 시트를 먼저 닫고 동작을 실행한다.
class _BookmarkSheet extends StatelessWidget {
  final FavoriteEntry entry;
  final bool isBook;
  final VoidCallback onOpenReading;
  final VoidCallback onOpenGallery;
  final VoidCallback onRemove;

  const _BookmarkSheet({
    required this.entry,
    required this.isBook,
    required this.onOpenReading,
    required this.onOpenGallery,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(child: _BookmarkThumb(entry: entry, size: 180)),
            const SizedBox(height: 12),
            Text(
              entry.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              isBook
                  ? '${entry.index + 1}페이지'
                  : '${entry.location.isEmpty ? entry.name : entry.location} · ${entry.index + 1}번째',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onOpenReading,
              icon: const Icon(Icons.menu_book_rounded, size: 18),
              label: const Text('리딩모드로 열기'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onOpenGallery,
              icon: const Icon(Icons.grid_view_rounded, size: 18),
              label: const Text('갤모드로 그 위치 열기'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onRemove,
              icon: const Icon(Icons.star_border, size: 18),
              label: const Text('북마크 해제'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 북마크 대상의 큰 썸네일.
///
/// 책 페이지면 그 페이지를, 폴더 안 미디어(이미지)면 그 파일을 보여 준다.
/// 못 그리면 아이콘으로 대체한다.
class _BookmarkThumb extends StatefulWidget {
  final FavoriteEntry entry;
  final double size;

  const _BookmarkThumb({required this.entry, required this.size});

  @override
  State<_BookmarkThumb> createState() => _BookmarkThumbState();
}

class _BookmarkThumbState extends State<_BookmarkThumb> {
  Uint8List? _bytes;
  bool _failed = false;
  BookDocument? _doc;

  bool get _isBook => isBookPath(_path);
  String get _path => widget.entry.path.isEmpty ? widget.entry.id : widget.entry.path;

  @override
  void initState() {
    super.initState();
    if (_isBook) unawaited(_loadPage());
  }

  Future<void> _loadPage() async {
    try {
      final BookDocument doc = await openBookDocument(_path);
      if (!mounted) {
        unawaited(doc.dispose());
        return;
      }
      _doc = doc;
      final int count = doc.pageCount;
      final int index =
          widget.entry.index < 0 ? 0 : (widget.entry.index >= count ? count - 1 : widget.entry.index);
      final Uint8List bytes = await doc.pageBytes(index);
      if (!mounted) return;
      setState(() => _bytes = bytes);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    final BookDocument? doc = _doc;
    _doc = null;
    if (doc != null) unawaited(doc.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget child;
    if (!_isBook) {
      child = FileThumb(
        path: widget.entry.path,
        extent: widget.size,
        fit: BoxFit.cover,
        fallback: Icon(
          Icons.image_outlined,
          size: 48,
          color: scheme.onSurfaceVariant,
        ),
      );
    } else if (_bytes != null) {
      child = Image.memory(_bytes!, fit: BoxFit.contain, gaplessPlayback: true);
    } else if (_failed) {
      child = Icon(
        Icons.menu_book_outlined,
        size: 48,
        color: scheme.onSurfaceVariant,
      );
    } else {
      child = const SizedBox(
        width: 32,
        height: 32,
        child: CircularProgressIndicator(strokeWidth: 3),
      );
    }
    return Container(
      width: widget.size,
      height: widget.size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }
}
