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
import '../data/settings_store.dart';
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
  PageController? _controller;

  /// 스트립 한 칸의 화면 대비 폭(겹침 계산에 쓴다).
  double _fraction = 0.46;

  /// 지연(SAF/네트워크) 항목의 실제 경로 캐시.
  final Map<String, Future<String?>> _paths = <String, Future<String?>>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _controller?.dispose();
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
      final int side = SettingsStore.instance.bookPreviewCount.clamp(1, 8);
      _fraction = (1 / (2 * side + 1) + 0.2).clamp(0.34, 0.6);
      _controller = PageController(
        initialPage: index,
        // 가운데가 크게 보이되, 설정한 장수만큼 양옆이 보이도록 배율을 정한다.
        viewportFraction: _fraction,
      );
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
  void _openReading({required bool fromStart}) {
    if (_items.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => ReadingModeScreen(
          items: _items,
          start: fromStart ? 0 : _index,
          startId: fromStart ? null : _items[_index].id,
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

  /// 가운데 항목 + 양옆 이전/다음 항목(멀수록 작고 옅다).
  Widget _strip() {
    final PageController? controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return PageView.builder(
      controller: controller,
      itemCount: _items.length,
      onPageChanged: (int i) => setState(() => _index = i),
      itemBuilder: (BuildContext context, int i) => _stripItem(controller, i),
    );
  }

  Widget _stripItem(PageController controller, int i) {
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? child) {
        double page = controller.initialPage.toDouble();
        if (controller.hasClients && controller.position.haveDimensions) {
          page = controller.page ?? page;
        }
        final double delta = i - page;
        final double shrink = math.min(delta.abs(), 4);
        // 이웃을 가운데 쪽으로 당겨 서로 겹치게 한다(가운데가 가장 크게 보인다).
        final double slot = MediaQuery.sizeOf(context).width * _fraction;
        final double pull = -delta * slot * 0.5;
        // 가운데 1.0, 이웃은 그 절반 이하로 작아지고 옅어진다.
        final double scale = 1 - shrink * 0.26;
        final double opacity = (1 - shrink * 0.3).clamp(0.12, 1.0);
        return Transform.translate(
          offset: Offset(pull, 0),
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: _thumbOf(_items[i]),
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
