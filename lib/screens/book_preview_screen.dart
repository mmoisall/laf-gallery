import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/archive_cache.dart';
import '../data/book_document.dart';
import '../data/external_open.dart';
import '../data/favorites_store.dart';
import '../data/history_store.dart';
import '../data/settings_store.dart';
import '../widgets.dart';
import '../widgets/shortcut_settings_dialog.dart';
import 'book_gallery_screen.dart';
import 'open_file.dart';

/// 썸네일 동시 로딩 수 상한(메모리 폭주 방지).
const int _kMaxConcurrentLoads = 3;

/// 디코드된 썸네일 캐시 상한(장).
const int _kThumbCacheCap = 16;

/// 책 파일을 눌렀을 때 띄우는 미리보기 화면.
///
/// 뒤 화면을 블러 + 어둡게 가리고, 가운데에 표지(1페이지)를 크게, 그 아래에
/// 다음 페이지 몇 장을 미리 보여준다. 하단 버튼으로 리딩모드/갤러리모드로
/// 열거나 연결프로그램·즐겨찾기·바로가기를 쓸 수 있다.
Future<void> showBookPreview(
  BuildContext context, {
  required String path,
  required String name,
  int? startPage,
}) async {
  // opaque:false라야 뒤 화면이 남아 있어 BackdropFilter가 그 화면을 문질러
  // 흐리게 만들 수 있다.
  //
  // 라우트가 닫힐 때까지 기다리지 않는다 — 여러 파일을 연달아 여는
  // 호출부(공유 등)가 미리보기에 막히지 않도록.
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
        ) => BookPreviewScreen(path: path, name: name, startPage: startPage),
        transitionsBuilder: (
          BuildContext context,
          Animation<double> a,
          Animation<double> b,
          Widget child,
        ) => FadeTransition(opacity: a, child: child),
      ),
    ),
  );
}

/// 책 파일 미리보기 화면.
class BookPreviewScreen extends StatefulWidget {
  /// 로컬 파일 경로(캐시 복사본 가능).
  final String path;

  /// 표시 이름.
  final String name;

  /// 스트립 가운데에 놓을 페이지(0부터). null이면 기록(보던 페이지)을 쓴다.
  final int? startPage;

  const BookPreviewScreen({
    super.key,
    required this.path,
    required this.name,
    this.startPage,
  });

  @override
  State<BookPreviewScreen> createState() => BookPreviewScreenState();
}

class BookPreviewScreenState extends State<BookPreviewScreen>
    with SingleTickerProviderStateMixin {
  BookDocument? _doc;
  int _pageCount = 0;
  bool _loading = true;
  Object? _error;

  /// 문서 세대. 다시 시도 때마다 올려 이전 로딩 결과를 버린다.
  int _generation = 0;

  /// 삽입 순서 = 최근 사용 순(LRU).
  final LinkedHashMap<int, Uint8List> _cache = LinkedHashMap<int, Uint8List>();

  /// 큐에 있거나 로딩 중인 페이지 번호.
  final Set<int> _pending = <int>{};

  /// 로딩에 실패한 페이지 번호(무한 재시도 방지).
  final Set<int> _failed = <int>{};

  final Queue<int> _queue = Queue<int>();
  int _active = 0;

  /// 스트립 가운데에 놓인 페이지(0부터).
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

  /// 지금 그릴 스트립 위치(페이지 단위, 소수 허용).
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

  @override
  void initState() {
    super.initState();
    _stripAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() => setState(() {}));
    _openDocument();
  }

  /// 현재 연 문서(테스트/연결용). dispose 후에는 null.
  @visibleForTesting
  BookDocument? get document => _doc;

  @override
  void dispose() {
    final BookDocument? doc = _doc;
    _doc = null;
    if (doc != null) unawaited(doc.dispose());
    _stripAnim.dispose();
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
    setState(() {
      _doc = doc;
      _pageCount = doc.pageCount;
      _loading = false;
      // 보던 페이지(기록)를 가운데에 놓는다.
      final int want =
          widget.startPage ??
          ((HistoryStore.instance.byId(widget.path)?.lastPage ?? 0) > 0
              ? HistoryStore.instance.byId(widget.path)!.lastPage - 1
              : 0);
      _index = want.clamp(0, doc.pageCount - 1);
      _stripTarget = _index.toDouble();
    });
  }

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

  /// 지금 눌러야 할 즐겨찾기(바로가기) 상태.
  bool get _isShortcut => FavoritesStore.instance.hasShortcut(widget.path);

  /// 책이 든 폴더 경로(즐겨찾기 위치 표시에 쓴다).
  String get _folder {
    final String path = widget.path;
    for (int i = path.length - 1; i > 0; i--) {
      final String ch = path[i];
      if (ch == '/' || ch == '\\') return path.substring(0, i);
    }
    return '';
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _close() => Navigator.of(context).maybePop();

  /// 리딩모드로 연다([startPage]는 0부터).
  void _openReading(int startPage) {
    openBookReading(
      context,
      path: widget.path,
      name: widget.name,
      ask: false,
      startPage: startPage,
    );
  }

  /// 갤러리모드(책 페이지 그리드)로 연다. 보던 페이지가 있으면 그 위치로.
  void _openGallery() {
    final int start = _lastPage > 0 ? _lastPage - 1 : 0;
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => BookGalleryScreen(
            path: widget.path,
            name: widget.name,
            startPage: start,
          ),
        ),
      ),
    );
  }

  /// 기록에 남은 마지막 페이지(1부터, 0 = 모름).
  int get _lastPage => HistoryStore.instance.byId(widget.path)?.lastPage ?? 0;

  /// 즐겨찾기(바로가기) 등록을 켜고 끈다.
  void _toggleFavorite() {
    final bool on = FavoritesStore.instance.toggleShortcut(
      path: widget.path,
      name: widget.name,
      isFolder: false,
      location: _folder,
    );
    setState(() {});
    _say(on ? tr('즐겨찾기에 추가했습니다.') : tr('즐겨찾기에서 제거했습니다.'));
  }

  /// 홈 화면에 바로가기를 추가한다(런처 아이콘).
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
      isFolder: false,
    );
    if (!mounted || ok == null) return;
    _say(ok ? tr('홈 화면에 바로가기를 추가했습니다') : tr('바로가기를 추가하지 못했습니다'));
  }

  // --- 빌드 ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, Widget? _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: <Widget>[
            // 뒤 화면을 흐리게 + 어둡게 가린다. 빈 곳을 누르면 닫는다(뒤로가기).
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
              // 스크롤 위젯이 탭을 삼키므로 내용을 감싸 여기서 닫기를 받는다.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                child: Column(
                  children: <Widget>[
                    _topBar(),
                    Expanded(child: _strip()),
                    _actions(),
                  ],
                ),
              ),
            ),
          ],
        ),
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
              if (_pageCount > 0)
                Text(
                  '${_index + 1} / $_pageCount',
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
        const SizedBox(width: 12),
      ],
    );
  }

  /// 페이지 차이에 따라 카드 크기·불투명도를 이어지게 잇는다(0=가운데).
  double _cardScale(double distance) => distance <= 1
      ? _lerp(1.12, 0.46, distance)
      : _lerp(0.46, 0.30, distance - 1);

  double _cardOpacity(double distance) => distance <= 1
      ? _lerp(1.0, 0.72, distance)
      : _lerp(0.72, 0.40, distance - 1);

  double _lerp(double a, double b, double t) => a + (b - a) * t.clamp(0.0, 1.0);

  /// 손을 뗀 뒤: 뗀 속도를 그대로 이어받아 관성으로 굴러가고, 가까운 장에 붙는다.
  void _endStripDrag(double velocity, double step) {
    _animFrom = _dragPos ?? _stripPos;
    _dragPos = null;
    _dragPx = 0;
    // 손가락을 뗀 속도(왼쪽으로 밀면 앞으로 = +). px/s 를 장/초로 바꾼다.
    final double speed = -velocity / step;
    final int max = math.max(0, _pageCount - 1);
    // 설정에 따라: 자유롭게 흐르거나(기본) 가까운 항목에 붙는다.
    final double flow = SettingsStore.instance.previewStripFlow
        ? _animFrom + speed * kStripCoastSeconds
        : (_animFrom + speed * kStripCoastSeconds).roundToDouble();
    final double target = flow.clamp(0.0, max.toDouble());
    _stripTarget = target;
    _index = target.round().clamp(0, max);
    _requestThumb(_index);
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

  /// 페이지 스트립: 가운데 페이지가 크게, 양옆은 작아지고 옅어지며 늘어선다.
  Widget _strip() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.menu_book_rounded,
              size: 64,
              color: Colors.white54,
            ),
            const SizedBox(height: 10),
            Text(
              tr('책을 열 수 없습니다.'),
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
      );
    }
    if (_pageCount <= 0) {
      return Center(
        child: Text(
          tr('페이지가 없습니다'),
          style: const TextStyle(color: Colors.white70),
        ),
      );
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final double height = constraints.maxHeight;
        final int side = SettingsStore.instance.bookPreviewCount.clamp(1, 8);
        final double cardWidth = math.min(width * 0.58, 420);
        final double cardHeight = math.min(height * 0.72, cardWidth * 1.5);
        final double step = cardWidth * 0.48;
        // 모든 카드의 기준 상단을 고정해 우측 카드가 위아래로 어긋나지 않게 한다.
        final double top = (height - cardHeight - 34) / 2;
        final double pos = _stripPos;

        // 책은 모든 페이지를 계속 탐색 가능. 먼 이웃을 뒤에 그려 중앙을 보존한다.
        final List<int> order =
            <int>[
              for (int i = pos.round() - side; i <= pos.round() + side; i++)
                if (i >= 0 && i < _pageCount && (i - pos).abs() <= side + 0.5)
                  i,
            ]..sort((int a, int b) {
              final int gap = (b - pos).abs().compareTo((a - pos).abs());
              return gap != 0 ? gap : a.compareTo(b);
            });
        final List<Widget> cards = <Widget>[
          for (final int index in order)
            _pageCardAt(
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
            key: const Key('book_preview_stack'),
            clipBehavior: Clip.none,
            children: cards,
          ),
        );
      },
    );
  }

  Widget _pageCardAt({
    required int index,
    required double left,
    required double top,
    required double width,
    required double height,
    required double scale,
    required double opacity,
    required bool center,
  }) => Positioned(
    key: ValueKey<String>(
      center ? 'book_preview_center' : 'book_preview_$index',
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
          onTap: () => _openReading(index),
          child: Column(
            children: <Widget>[
              Expanded(child: _pageBox(index)),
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

  /// 페이지 한 장(둥근 모서리 + 그림자).
  Widget _pageBox(int index) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: Colors.white.withValues(alpha: 0.06),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 24,
            spreadRadius: -8,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: _pageThumb(index),
      ),
    );
  }

  Widget _pageThumb(int index) {
    final Uint8List? bytes = _getCache(index);
    if (bytes == null) {
      _requestThumb(index);
      return Center(
        child: _failed.contains(index)
            ? const Icon(
                Icons.broken_image_outlined,
                size: 28,
                color: Colors.white54,
              )
            : const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white54,
                ),
              ),
      );
    }
    return Image.memory(
      bytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          const Center(
            child: Icon(
              Icons.broken_image_outlined,
              size: 28,
              color: Colors.white54,
            ),
          ),
    );
  }

  Widget _actions() {
    final HistoryEntry? entry = HistoryStore.instance.byId(widget.path);
    final int last = entry?.lastPage ?? 0;
    final bool hasHistory = last > 0;
    final int total = (entry?.pageCount ?? 0) > 0
        ? entry!.pageCount
        : _pageCount;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.30),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (hasHistory) ...<Widget>[
            Text(
              total > 0
                  ? '${_index + 1} / $total · '
                        '${((_index + 1) / total * 100).round()}%'
                  : '${_index + 1}${tr('페이지')}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: _button(
                    tr('처음부터'),
                    Icons.replay,
                    outlined: true,
                    onPressed: () => _openReading(0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _button(
                    tr('이어보기'),
                    Icons.play_arrow_rounded,
                    onPressed: () => _openReading(_index),
                  ),
                ),
              ],
            ),
          ] else
            _button(
              tr('처음부터'),
              Icons.play_arrow_rounded,
              onPressed: () => _openReading(0),
            ),
          const SizedBox(height: 8),
          _button(
            tr('갤러리모드로 열기'),
            Icons.grid_view_rounded,
            outlined: true,
            onPressed: _openGallery,
          ),
          const SizedBox(height: 8),
          _button(
            tr('다른앱에서 열기'),
            Icons.open_in_new_rounded,
            outlined: true,
            onPressed: () =>
                openWithExternal(context, widget.path, widget.name),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _toggleFavorite,
                  icon: Icon(
                    _isShortcut ? Icons.star : Icons.star_border,
                    size: 18,
                    color: _isShortcut ? Colors.amber : null,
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

  Widget _button(
    String label,
    IconData icon, {
    required VoidCallback onPressed,
    bool outlined = false,
  }) {
    final Widget child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Icon(icon, size: 18),
        const SizedBox(width: 8),
        Text(label),
      ],
    );
    if (outlined) {
      return SizedBox(
        height: 46,
        child: OutlinedButton(onPressed: onPressed, child: child),
      );
    }
    return SizedBox(
      height: 46,
      child: FilledButton(onPressed: onPressed, child: child),
    );
  }
}
