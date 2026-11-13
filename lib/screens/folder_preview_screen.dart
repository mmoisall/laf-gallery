import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/archive_utils.dart';
import '../data/external_open.dart';
import '../data/favorites_store.dart';
import '../data/file_kinds.dart';
import '../data/gallery_request.dart';
import '../data/local_fs.dart';
import '../data/path_utils.dart';
import '../data/settings_store.dart';
import '../data/thumb_cache.dart';
import '../widgets.dart';
import '../widgets/shell_insets.dart';
import '../widgets/shortcut_settings_dialog.dart';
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
  // 띄우는 쪽(셸 안 화면)에서 탐색기 이동 도구를 찾아 넘긴다.
  final void Function(GalleryRequest request)? openInExplorer =
      ShellNavigator.maybeOf(context)?.openInExplorer;
  final Widget screen = FolderPreviewScreen(
    path: path,
    name: name,
    focusPath: focusPath,
    openInExplorer: openInExplorer,
  );
  // opaque:false라야 뒤 화면이 남아 BackdropFilter가 그 화면을 흐리게 만든다.
  // (탭 스택에 쌓으면 뒤 화면이 트리에서 빠져 흐릴 대상이 없다.)
  unawaited(
    Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (
          BuildContext context,
          Animation<double> a,
          Animation<double> b,
        ) => screen,
        transitionsBuilder: (
          BuildContext context,
          Animation<double> a,
          Animation<double> b,
          Widget child,
        ) => FadeTransition(opacity: a, child: child),
      ),
    ),
  );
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

  /// 탐색기 탭으로 전환하며 이 폴더를 열어 주는 도구(셸이 있을 때만).
  ///
  /// 미리보기는 셸 밖(루트 라우트)에 뜨므로 셸의 탭을 직접 움직일 수 없다.
  final void Function(GalleryRequest request)? openInExplorer;

  const FolderPreviewScreen({
    super.key,
    required this.path,
    required this.name,
    this.focusPath,
    this.openInExplorer,
  });

  @override
  State<FolderPreviewScreen> createState() => _FolderPreviewScreenState();
}

class _FolderPreviewScreenState extends State<FolderPreviewScreen>
    with SingleTickerProviderStateMixin {
  bool _loading = true;
  List<ReadingItem> _items = <ReadingItem>[];
  int _index = 0;

  /// 스트립이 미끄러지는 애니메이션(0=시작, 1=도착).
  ///
  /// 끌고 있는 동안에는 [_dragPos]가 위치를 직접 정한다.
  late final AnimationController _stripAnim;
  double _animFrom = 0;
  double _dragBase = 0;
  double _dragPx = 0;
  double? _dragPos;

  /// 애니메이션이 향하는 스트립 위치(소수 허용 — 자유 스크롤).
  double _stripTarget = 0;

  /// 지금 그릴 스트립 위치(인덱스 단위, 소수 허용). 카드 좌표가 여기서 나온다.
  double get _stripPos {
    final double? drag = _dragPos;
    if (drag != null) return drag;
    if (_stripAnim.isAnimating) {
      return _animFrom +
          (_stripTarget - _animFrom) *
              Curves.easeOutCubic.transform(_stripAnim.value);
    }
    return _stripTarget;
  }

  /// 지연(SAF/네트워크) 항목의 실제 경로 캐시.
  final Map<String, Future<String?>> _paths = <String, Future<String?>>{};

  @override
  void initState() {
    super.initState();
    _stripAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    _stripAnim.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final List<ReadingItem> items = await _mediaItemsInFolder(widget.path);
    if (!mounted) return;
    int index = 0;
    final String? focus = widget.focusPath;
    if (focus != null && focus.isNotEmpty) {
      final int at = items.indexWhere(
        (ReadingItem it) => it.path == focus || it.id == focus,
      );
      if (at >= 0) index = at;
    }
    setState(() {
      _items = items;
      _index = index;
      _stripTarget = index.toDouble();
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

  /// 화면을 탭 스택(있으면) 또는 라우트로 밀어 넣는다.
  void _push(Widget screen) {
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      stack.push(screen);
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (BuildContext _) => screen));
  }

  void _openGallery() {
    _push(
      GalleryModeScreen(
        chrome: ScrollChromeController(),
        startPath: widget.path,
        // 미리보기는 미디어만 늘어놓으므로 갤모드도 탐색기 기본 규칙(미디어만)으로
        // 열어, 보던 목록과 갤모드 목록이 갈리지 않게 한다.
        mediaOnly: true,
        highlightPath: _items.isEmpty ? null : _items[_index].path,
      ),
    );
  }

  /// 탐색기로 연다.
  ///
  /// 셸이 있으면 탐색기 탭으로 전환하며 그 폴더를 보여 주고(미리보기는 닫는다),
  /// 없으면(단독 실행·테스트) 파일 목록 화면을 그대로 밀어 넣는다.
  void _openExplorer() {
    final void Function(GalleryRequest request)? open = widget.openInExplorer;
    if (open != null) {
      Navigator.of(context).pop();
      open(GalleryRequest.folder(widget.path));
      return;
    }
    _push(
      GalleryModeScreen(
        chrome: ScrollChromeController(),
        startPath: widget.path,
        highlightPath: _items.isEmpty ? null : _items[_index].path,
      ),
    );
  }

  Future<void> _toggleFavorite() async {
    final bool on = FavoritesStore.instance.toggleShortcut(
      path: widget.path,
      name: widget.name,
      isFolder: true,
      location: parentOf(widget.path),
    );
    setState(() {});
    _say(on ? tr('즐겨찾기에 추가했습니다.') : tr('즐겨찾기에서 제거했습니다.'));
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
      _say(tr('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다'));
      return;
    }
    final bool? ok = await pinShortcutWithSettings(
      context,
      path: widget.path,
      name: widget.name,
      isFolder: true,
    );
    if (!mounted || ok == null) return;
    _say(ok ? tr('홈 화면에 바로가기를 추가했습니다') : tr('바로가기를 추가하지 못했습니다'));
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
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          )
                        : _items.isEmpty
                        ? Center(
                            child: Text(
                              tr('이 폴더에 사진·동영상이 없습니다'),
                              style: const TextStyle(color: Colors.white70),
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
          tooltip: tr('닫기'),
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
        PopupMenuButton<bool>(
          tooltip: tr('더보기'),
          icon: const Icon(Icons.more_vert, color: Colors.white),
          onSelected: (_) => SettingsStore.instance.setPreviewStripFlow(
            !SettingsStore.instance.previewStripFlow,
          ),
          itemBuilder: (BuildContext context) => <PopupMenuEntry<bool>>[
            CheckedPopupMenuItem<bool>(
              value: true,
              checked: SettingsStore.instance.previewStripFlow,
              child: Text(tr('미리보기를 자유롭게 흐르기')),
            ),
          ],
        ),
      ],
    );
  }

  /// 칸 차이에 따라 카드 크기·불투명도를 이어지게 잇는다(0=가운데, 2=가장 작음).
  double _cardScale(double distance) => distance <= 1
      ? _lerp(1.12, 0.46, distance)
      : _lerp(0.46, 0.30, distance - 1);

  double _cardOpacity(double distance) => distance <= 1
      ? _lerp(1.0, 0.72, distance)
      : _lerp(0.72, 0.40, distance - 1);

  double _lerp(double a, double b, double t) => a + (b - a) * t.clamp(0.0, 1.0);

  /// 손을 뗀 뒤: 뗀 속도를 그대로 이어받아 관성으로 굴러가고, 가까운 항목에 붙는다.
  void _endStripDrag(double velocity, double step) {
    _animFrom = _dragPos ?? _stripPos;
    _dragPos = null;
    _dragPx = 0;
    // 손가락을 뗀 속도(왼쪽으로 밀면 앞으로 = +). px/s 를 칸/초로 바꾼다.
    final double speed = -velocity / step;
    final int max = math.max(0, _items.length - 1);
    // 설정에 따라: 자유롭게 흐르거나(기본) 가까운 항목에 붙는다.
    final double flow = SettingsStore.instance.previewStripFlow
        ? _animFrom + speed * kStripCoastSeconds
        : (_animFrom + speed * kStripCoastSeconds).roundToDouble();
    final double target = flow.clamp(0.0, max.toDouble());
    _stripTarget = target;
    _index = target.round().clamp(0, max);
    _slideStrip(speed);
  }

  /// 지금 위치에서 [_index]까지 미끄러뜨린다.
  ///
  /// 감속 곡선의 처음 기울기가 뗀 속도와 같아지게 길이를 잡아 관성처럼 이어진다.
  void _slideStrip(double speed) {
    final double distance = (_stripTarget - _animFrom).abs();
    if (distance < 0.002) {
      setState(() {});
      return;
    }
    // Curves.easeOutCubic 의 처음 기울기 = 3 * 거리 / 시간.
    final double ms = speed.abs() > 0.05
        ? 3 * distance / speed.abs() * 1000
        : 260;
    _stripAnim.duration = Duration(milliseconds: ms.clamp(200, 900).round());
    _stripAnim.forward(from: 0);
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
        final double pos = _stripPos;

        // 가까운 이웃은 나중에 그려 위로 오게 하고, 카드 좌표는 소수 위치에서 나온다.
        final List<int> order =
            <int>[
              for (int i = pos.round() - 2; i <= pos.round() + 2; i++)
                if (i >= 0 && i < _items.length && (i - pos).abs() <= 2.5) i,
            ]..sort((int a, int b) {
              final int gap = (b - pos).abs().compareTo((a - pos).abs());
              return gap != 0 ? gap : a.compareTo(b);
            });
        final List<Widget> cards = <Widget>[
          for (final int index in order)
            _folderCardAt(
              index: index,
              left: width / 2 + (index - pos) * step - cardWidth / 2,
              top: top,
              width: cardWidth,
              height: cardHeight,
              scale: _cardScale((index - pos).abs()),
              opacity: _cardOpacity((index - pos).abs()),
              center: order.isNotEmpty && index == order.last,
            ),
        ];

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            // 미끄러지는 중이면 멈추고, 지금 보이는 위치에서 손가락을 따라간다.
            _stripAnim.stop();
            _dragBase = _stripPos;
            _dragPx = 0;
            setState(() => _dragPos = _dragBase);
          },
          onHorizontalDragUpdate: (DragUpdateDetails d) {
            _dragPx += d.delta.dx;
            setState(() => _dragPos = _dragBase - _dragPx / step);
          },
          onHorizontalDragEnd: (DragEndDetails d) =>
              _endStripDrag(d.primaryVelocity ?? 0, step),
          onHorizontalDragCancel: () => _endStripDrag(0, step),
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
      key: ValueKey<String>(
        center ? 'folder_preview_center' : 'folder_preview_$index',
      ),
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
                                  horizontal: 8,
                                  vertical: 6,
                                ),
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
      return FileThumb(
        path: item.path,
        fit: BoxFit.contain,
        fallback: fallback,
      );
    }
    return FutureBuilder<String?>(
      future: _paths.putIfAbsent(item.path, () async {
        try {
          return await resolver();
        } catch (_) {
          return null;
        }
      }),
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
                  label: Text(tr('처음부터')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _openReading(fromStart: false),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(tr('이어보기')),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Tooltip(
                  message: tr('갤러리모드로 열기(사진·동영상만)'),
                  child: OutlinedButton.icon(
                    onPressed: _openGallery,
                    icon: const Icon(Icons.grid_view_rounded, size: 18),
                    label: Text(tr('갤러리모드')),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Tooltip(
                  message: tr('탐색기로 열기(폴더·모든 파일)'),
                  child: OutlinedButton.icon(
                    onPressed: _openExplorer,
                    icon: const Icon(Icons.folder_open, size: 18),
                    label: Text(tr('탐색기')),
                  ),
                ),
              ),
            ],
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
                  label: Text(tr('즐겨찾기')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pinHomeShortcut,
                  icon: const Icon(Icons.add_to_home_screen, size: 18),
                  label: Text(tr('바로가기')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 폴더 경로인가(존재하는 디렉터리).
bool isFolderPath(String path) {
  try {
    return Directory(path).existsSync();
  } catch (_) {
    return false;
  }
}
