import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../data/archive_utils.dart';
import '../data/external_open.dart';
import '../data/favorites_store.dart';
import '../data/file_kinds.dart';
import '../data/local_fs.dart';
import '../data/thumb_cache.dart';
import '../widgets.dart';
import '../widgets/tab_stack.dart';
import 'gallery_mode_screen.dart';
import 'reading_mode_screen.dart';

/// 폴더 미리보기를 띄운다(갤모드·책 클릭과 같은 흐름).
Future<void> showFolderPreview(
  BuildContext context, {
  required String path,
  required String name,
  String? focusPath,
}) {
  final Widget screen =
      FolderPreviewScreen(path: path, name: name, focusPath: focusPath);
  final TabStack? stack = TabStackScope.maybeOf(context);
  if (stack != null) {
    stack.push(screen);
  } else {
    // opaque:false라야 뒤 화면이 남아 BackdropFilter가 그 화면을 흐리게 만든다.
    Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (BuildContext context, Animation<double> a,
                Animation<double> b) =>
            screen,
        transitionsBuilder: (BuildContext context, Animation<double> a,
                Animation<double> b, Widget child) =>
            FadeTransition(opacity: a, child: child),
      ),
    );
  }
  return Future<void>.value();
}

/// 폴더 미리보기: 보던 항목을 가운데 크게, 양옆으로 이전/다음 항목이
/// (설정)장씩 늘어서고 멀수록 작아지고 옅어진다.
class FolderPreviewScreen extends StatefulWidget {
  /// 폴더 경로.
  final String path;

  /// 표시 이름(폴더 이름).
  final String name;

  /// 가운데에 놓을 파일 경로(보던 항목). 없으면 처음 항목.
  final String? focusPath;

  const FolderPreviewScreen({
    super.key,
    required this.path,
    required this.name,
    this.focusPath,
  });

  @override
  State<FolderPreviewScreen> createState() => _FolderPreviewScreenState();
}

class _FolderPreviewScreenState extends State<FolderPreviewScreen> {
  bool _loading = true;
  List<ReadingItem> _items = <ReadingItem>[];
  int _index = 0;
  double _dragDistance = 0;

  /// 지연(SAF/네트워크) 항목의 실제 경로 캐시.
  final Map<String, Future<String?>> _paths = <String, Future<String?>>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _load() async {
    final List<ReadingItem> items = await _mediaItemsInFolder(widget.path);
    if (!mounted) return;
    int index = 0;
    final String? focus = widget.focusPath;
    if (focus != null && focus.isNotEmpty) {
      final int at = items.indexWhere(
          (ReadingItem it) => it.path == focus || it.id == focus);
      if (at >= 0) index = at;
    }
    setState(() {
      _items = items;
      _index = index;
      _loading = false;
    });
  }

  /// 폴더 안의 미디어(사진·영상)를 이름 자연 정렬로 돌려준다.
  Future<List<ReadingItem>> _mediaItemsInFolder(String folderPath) async {
    final LocalFsSource? src = localSourceFromSettings();
    if (src == null) return const <ReadingItem>[];
    final bool direct = src.kind == 'direct';
    List<LocalEntry> entries;
    try {
      entries = await src.list(folderPath);
    } catch (_) {
      return const <ReadingItem>[];
    }
    final List<LocalEntry> media = <LocalEntry>[
      for (final LocalEntry e in entries)
        if (!e.isDir && (isImageName(e.name) || isVideoName(e.name))) e,
    ]..sort((LocalEntry a, LocalEntry b) => naturalCompare(a.name, b.name));

    Future<String?> resolve(LocalEntry e) => _paths.putIfAbsent(e.id, () async {
          if (direct) return e.id;
          try {
            return await src.readToCache(e.id, e.name);
          } catch (_) {
            return null;
          }
        });

    return <ReadingItem>[
      for (final LocalEntry e in media)
        direct
            ? (isVideoName(e.name)
                ? ReadingItem.video(e.name, e.id, id: e.id)
                : ReadingItem.image(e.name, e.id, id: e.id))
            : ReadingItem.lazy(
                e.name,
                isVideoName(e.name)
                    ? ReadingItemKind.video
                    : ReadingItemKind.image,
                () => resolve(e),
                id: e.id,
              ),
    ];
  }

  void _close() => Navigator.of(context).maybePop();

  /// 리딩모드로 연다(폴더 세션이라 기록도 그대로 이어진다).
  void _openReading({required bool fromStart, int? index}) {
    if (_items.isEmpty) return;
    final int start = fromStart ? 0 : (index ?? _index);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => ReadingModeScreen(
          items: _items,
          start: start,
          startId: fromStart ? null : _items[start].id,
          title: widget.name,
        ),
      ),
    );
  }

  void _openGallery() {
    final TabStack? stack = TabStackScope.maybeOf(context);
    final Widget screen = GalleryModeScreen(
      chrome: ScrollChromeController(),
      startPath: widget.path,
      highlightPath: _items.isEmpty ? null : _items[_index].path,
    );
    if (stack != null) {
      stack.push(screen);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (BuildContext _) => screen),
      );
    }
  }

  Future<void> _toggleFavorite() async {
    final bool on = FavoritesStore.instance.toggleShortcut(
      path: widget.path,
      name: widget.name,
      isFolder: true,
      location: parentOf(widget.path),
    );
    setState(() {});
    _say(on ? '즐겨찾기에 추가했습니다.' : '즐겨찾기에서 제거했습니다.');
  }

  Future<void> _pinHomeShortcut() async {
    bool supported = false;
    try {
      supported = await ExternalOpen.canPinShortcut();
    } catch (_) {
      supported = false;
    }
    if (!mounted) return;
    if (!supported) {
      _say('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다');
      return;
    }
    bool ok = false;
    try {
      ok = await ExternalOpen.pinShortcut(
        filePath: widget.path,
        label: widget.name,
        target: 'laf',
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    _say(ok ? '홈 화면에 바로가기를 추가했습니다' : '바로가기를 추가하지 못했습니다');
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // --- 빌드 ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final bool hasHistory = _items.isNotEmpty;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: <Widget>[
          // 뒤 화면을 흐리게 가리고, 빈 곳을 누르면 닫는다.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: ColoredBox(
                  // 뒤 화면이 비쳐 보이도록 반투명하게(너무 짙으면 검은 바탕처럼 보인다).
                    color: Colors.black.withValues(alpha: 0.42),
                ),
              ),
            ),
          ),
          SafeArea(
            // 스크롤 위젯(PageView)이 탭을 삼키므로 내용을 감싸 여기서 닫기를 받는다.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: Column(
              children: <Widget>[
                _topBar(),
                Expanded(
                  child: _loading
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : _items.isEmpty
                          ? const Center(
                              child: Text(
                                '이 폴더에 사진·동영상이 없습니다',
                                style: TextStyle(color: Colors.white70),
                              ),
                            )
                          : _strip(),
                ),
                if (hasHistory) _actions(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar() {
    return Row(
      children: <Widget>[
        IconButton(
          icon: const Icon(Icons.close),
          color: Colors.white,
          tooltip: '닫기',
          onPressed: _close,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                widget.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (_items.isNotEmpty)
                Text(
                  '${_index + 1} / ${_items.length}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// 책 미리보기와 같은 카드형 겹침 스트립. 가운데를 마지막에 그려 항상 위에 둔다.
  Widget _strip() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final double height = constraints.maxHeight;
        final double cardWidth = math.min(width * 0.58, 420);
        final double cardHeight = math.min(height * 0.72, cardWidth * 1.5);
        final double step = cardWidth * 0.48;
        final double top = (height - cardHeight - 34) / 2;
        final List<Widget> cards = <Widget>[];

        // 이웃은 먼저 그리고, 가운데 카드는 마지막에 그려 항상 위에 둔다.
        for (final int distance in <int>[2, 1]) {
          for (final int direction in <int>[-1, 1]) {
            final int index = _index + distance * direction;
            if (index < 0 || index >= _items.length) continue;
            final double scale = distance == 1 ? 0.46 : 0.30;
            cards.add(_folderCardAt(
              index: index,
              left: width / 2 + direction * distance * step - cardWidth / 2,
              top: top,
              width: cardWidth,
              height: cardHeight,
              scale: scale,
              opacity: distance == 1 ? 0.72 : 0.40,
              center: false,
            ));
          }
        }
        if (_index >= 0 && _index < _items.length) {
          cards.add(_folderCardAt(
            index: _index,
            left: width / 2 - cardWidth / 2,
            top: top,
            width: cardWidth,
            height: cardHeight,
            scale: 1.12,
            opacity: 1,
            center: true,
          ));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _dragDistance = 0,
          onHorizontalDragUpdate: (DragUpdateDetails d) =>
              _dragDistance += d.delta.dx,
          onHorizontalDragEnd: (DragEndDetails d) {
            final double delta = _dragDistance.abs() > cardWidth * 0.15
                ? _dragDistance
                : (d.primaryVelocity ?? 0);
            if (delta.abs() < 120 || _items.isEmpty) return;
            final int steps = math.max(
              1,
              (delta.abs() / (cardWidth * 0.45)).round(),
            );
            setState(() => _index = (_index + (delta < 0 ? steps : -steps))
                .clamp(0, _items.length - 1));
          },
          child: Stack(
            key: const Key('folder_preview_stack'),
            clipBehavior: Clip.none,
            children: cards,
          ),
        );
      },
    );
  }

  Widget _folderCardAt({
    required int index,
    required double left,
    required double top,
    required double width,
    required double height,
    required double scale,
    required double opacity,
    required bool center,
  }) {
    final ReadingItem item = _items[index];
    return Positioned(
      key: ValueKey<String>(center ? 'folder_preview_center' : 'folder_preview_$index'),
      left: left,
      top: top,
      width: width,
      height: height + 34,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          alignment: Alignment.topCenter,
          scale: scale,
          child: GestureDetector(
            onTap: () => _openReading(fromStart: false, index: index),
            child: Column(
              children: <Widget>[
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 24,
                          spreadRadius: -8,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          _thumbOf(item),
                          if (center)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                                color: Colors.black.withValues(alpha: 0.55),
                                child: Text(
                                  item.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${index + 1}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: center ? 0.95 : 0.7),
                    fontSize: center ? 13 : 11,
                    fontWeight: center ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumbOf(ReadingItem item) {
    final Widget fallback = const ColoredBox(
      color: Color(0x22FFFFFF),
      child: Center(
        child: Icon(Icons.image_outlined, color: Colors.white38, size: 40),
      ),
    );
    if (item.kind == ReadingItemKind.video) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _fileThumb(item, fallback),
          const Center(
            child: Icon(
              Icons.play_circle_outline,
              color: Colors.white70,
              size: 48,
            ),
          ),
        ],
      );
    }
    return _fileThumb(item, fallback);
  }

  Widget _fileThumb(ReadingItem item, Widget fallback) {
    final Future<String?> Function()? resolver = item.resolvePath;
    if (resolver == null) {
      return FileThumb(path: item.path, fit: BoxFit.contain, fallback: fallback);
    }
    return FutureBuilder<String?>(
      future: _paths.putIfAbsent(
        item.path,
        () async {
          try {
            return await resolver();
          } catch (_) {
            return null;
          }
        },
      ),
      builder: (BuildContext context, AsyncSnapshot<String?> snap) {
        final String? path = snap.data;
        if (path == null || path.isEmpty) {
          return snap.connectionState == ConnectionState.done
              ? fallback
              : const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white54,
                    ),
                  ),
                );
        }
        return FileThumb(path: path, fit: BoxFit.contain, fallback: fallback);
      },
    );
  }

  Widget _actions() {
    final bool favorite = FavoritesStore.instance.hasShortcut(widget.path);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openReading(fromStart: true),
                  icon: const Icon(Icons.restart_alt, size: 18),
                  label: const Text('처음부터'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _openReading(fromStart: false),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text('이어보기'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _openGallery,
            icon: const Icon(Icons.grid_view_rounded, size: 18),
            label: const Text('갤러리모드로 열기'),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _toggleFavorite,
                  icon: Icon(
                    favorite ? Icons.star : Icons.star_border,
                    size: 18,
                    color: favorite ? Colors.amber : null,
                  ),
                  label: const Text('즐겨찾기'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pinHomeShortcut,
                  icon: const Icon(Icons.add_to_home_screen, size: 18),
                  label: const Text('바로가기'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 경로가 있는 폴더(없으면 빈 문자열).
String parentOf(String path) {
  for (int i = path.length - 1; i > 0; i--) {
    final String ch = path[i];
    if (ch == '/' || ch == '\\') return path.substring(0, i);
  }
  return '';
}

/// 폴더 경로인가(존재하는 디렉터리).
bool isFolderPath(String path) {
  try {
    return Directory(path).existsSync();
  } catch (_) {
    return false;
  }
}
