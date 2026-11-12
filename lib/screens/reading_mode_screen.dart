import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show
        OverflowBoxFit,
        ScrollCacheExtent,
        ScrollDirection,
        SliverLayoutDimensions;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../data/app_text.dart';
import '../data/aspect_store.dart';
import '../data/archive_cache.dart';
import '../data/book_document.dart';
import '../data/cover_cache.dart';
import '../data/external_open.dart';
import '../data/favorites_store.dart';
import '../data/history_store.dart';
import '../data/image_size_probe.dart';
import '../data/path_utils.dart';
import '../data/rar_comic_source.dart';
import '../data/reading_settings.dart';
import '../data/settings_store.dart';
import '../data/text_preview.dart';
import '../data/video_position_store.dart';
import '../widgets/shortcut_settings_dialog.dart';
import '../widgets/tab_stack.dart';

/// 리딩모드가 다루는 항목 종류.
enum ReadingItemKind { image, video, book, text }

/// 리딩모드에서 볼 항목 하나.
class ReadingItem {
  final String name;
  final String path;
  final ReadingItemKind kind;

  /// 항목 고유 id(예: 기기 사진 asset id). 시작 항목을 정확히 찾는 데 쓴다.
  final String? id;

  /// 콘텐츠별 설정 키(없으면 [path]를 쓴다).
  final String? settingKey;

  /// 지연 경로 해석기(기기 사진/동영상). 있으면 [path] 대신 이걸 쓴다.
  final Future<String?> Function()? resolvePath;

  const ReadingItem.image(this.name, this.path, {this.id})
    : kind = ReadingItemKind.image,
      settingKey = null,
      resolvePath = null;

  const ReadingItem.video(this.name, this.path, {this.id})
    : kind = ReadingItemKind.video,
      settingKey = null,
      resolvePath = null;

  const ReadingItem.book(this.name, this.path, {this.id})
    : kind = ReadingItemKind.book,
      settingKey = null,
      resolvePath = null;

  const ReadingItem.text(this.name, this.path, {this.id})
    : kind = ReadingItemKind.text,
      settingKey = null,
      resolvePath = null;

  /// 경로를 나중에 얻는 항목(기기 사진/동영상).
  const ReadingItem.lazy(
    this.name,
    this.kind,
    Future<String?> Function() this.resolvePath, {
    this.id,
  }) : path = '',
       settingKey = null;

  /// 설정 저장에 쓰는 키.
  String get key => settingKey ?? path;

  /// 실제 경로를 얻는다(없으면 null).
  Future<String?> resolvedPath() async =>
      resolvePath != null ? await resolvePath!() : path;
}

/// 2페이지 보기에서 한 화면에 묶이는 페이지 묶음(표지·마지막 보정 포함).
@immutable
class BookSpread {
  /// 왼쪽(또는 단독) 페이지. 없으면 null.
  final int? left;

  /// 오른쪽 페이지. 없으면 null.
  final int? right;

  const BookSpread(this.left, this.right);

  int get count => (left == null ? 0 : 1) + (right == null ? 0 : 1);
}

/// 페이지 묶음을 계산한다(순수 함수).
///
/// 첫 페이지(표지)는 단독, 이후는 두 장씩, 마지막에 한 장만 남으면 단독으로
/// 두어 페이지가 밀리지 않게 한다.
List<BookSpread> bookSpreads(int pageCount) {
  if (pageCount <= 0) return const <BookSpread>[];
  final List<BookSpread> out = <BookSpread>[const BookSpread(0, null)];
  int i = 1;
  while (i < pageCount) {
    final int? right = (i + 1 < pageCount) ? i + 1 : null;
    out.add(BookSpread(i, right));
    i += 2;
  }
  return out;
}

/// 화면 비율로 실제 1p/2p를 정한다(순수 함수).
int effectivePageCount(
  ReadingPages pages, {
  required double viewportWidth,
  required double viewportHeight,
}) {
  switch (pages) {
    case ReadingPages.two:
      return 2;
    case ReadingPages.one:
    case ReadingPages.off:
      return 1;
    case ReadingPages.auto:
      return viewportWidth > viewportHeight ? 2 : 1;
  }
}

/// 재생이 끝난 뒤 자동으로 넘어갈 다음 동영상 인덱스(없으면 null).
///
/// [loop]가 켜져 있으면 한 영상 반복이 우선이므로 자동 다음 재생을 하지 않는다.
int? nextVideoIndex({
  required int index,
  required int count,
  required bool autoplayNext,
  required bool loop,
}) {
  if (!autoplayNext || loop) return null;
  final int next = index + 1;
  return next >= 0 && next < count ? next : null;
}

/// 한 항목씩 보는 리딩모드 화면.
class ReadingModeScreen extends StatefulWidget {
  final List<ReadingItem> items;
  final int start;
  final String title;

  /// 시작할 항목의 고유 id(있으면 [start]보다 우선해 이 항목으로 연다).
  final String? startId;

  /// 책을 열 때 시작할 페이지(0-based). null/0이면 처음부터.
  final int? startPage;

  const ReadingModeScreen({
    super.key,
    required this.items,
    this.start = 0,
    required this.title,
    this.startId,
    this.startPage,
  });

  @override
  State<ReadingModeScreen> createState() => ReadingModeScreenState();
}

class ReadingModeScreenState extends State<ReadingModeScreen> {
  late int _itemIndex;
  late String _contentKey;
  late ReadingSettings _settings;

  bool _showChrome = false;

  // 경로 해석(지연 경로) 상태
  String? _resolvedPath;
  String? _resolveError;
  bool _resolving = false;
  final Map<ReadingItem, Future<String?>> _pathCache =
      <ReadingItem, Future<String?>>{};

  TabStack? _stack;
  bool _interceptAttached = false;
  bool Function()? _prevIntercept;

  // image
  late List<ReadingItem> _imageItems;
  late final PageController _imageController;
  final ScrollController _imageScroll = ScrollController();
  int _imageIndex = 0;
  String? _imageError;

  /// 툴바를 만진 직후 아이콘 이름을 보여줄지.
  bool _toolbarLabels = false;
  Timer? _labelTimer;

  // book
  BookDocument? _book;
  Object? _bookError;
  bool _bookLoading = false;
  bool _bookNeedsPassword = false;
  int _bookPage = 0;
  final Map<int, Future<Uint8List>> _bookPageCache = <int, Future<Uint8List>>{};
  final PageController _bookController = PageController();
  final ScrollController _bookScroll = ScrollController();

  // text
  String? _text;
  bool _textLoading = false;
  bool _textError = false;
  final ScrollController _textScroll = ScrollController();

  // 진행도/미리보기
  bool _scrubbing = false;
  double _scrubValue = 0;

  /// 스크러버 미리보기가 떠 있는가.
  ///
  /// 손을 떼도 남아 있고(바로 이동하지 않는다), 미리보기 한 장을 누르거나
  /// 미리보기 바깥(뒷배경)을 누르면 닫힌다.
  bool _previewOpen = false;

  /// 미리보기 가로 스크롤. 하단바(슬라이더)와 서로 맞물린다.
  final ScrollController _previewScroll = ScrollController();

  /// 스크롤↔슬라이더 되먹임 방지.
  bool _previewSyncing = false;

  /// 미리보기 스트립 기하(빌드에서 계산) — 스크롤 위치와 항목 번호를 맞바꾼다.
  int _previewFirst = 0;
  int _previewLast = 0;
  double _previewExtent = 0;

  /// 미리보기를 열 때 한 번만 현재 위치로 맞췄는가.
  bool _previewAligned = false;

  /// 방금 담은 북마크(그룹으로 옮기기 버튼을 잠깐 보여 준다).
  String? _pendingGroupBookmark;
  Timer? _groupHintTimer;

  /// 스트립 높이(빌드에서 계산) — 큰 미리보기와 겹치지 않게 쓴다.
  double _previewStripH = 150;
  final LinkedHashMap<String, Uint8List?> _thumbCache =
      LinkedHashMap<String, Uint8List?>();
  static const int _thumbCap = 8;

  // video
  VideoPlayerController? _video;
  bool _videoReady = false;
  bool _videoError = false;
  late List<ReadingItem> _videoItems;
  int _videoIndex = 0;
  int _videoToken = 0;
  late final PageController _videoController;

  /// 동영상 컨트롤 상태(다음 동영상에도 유지).
  double _videoSpeed = 1.0;
  bool _videoLoop = false;
  bool _videoMuted = false;
  bool _videoFill = false;
  bool _videoControlsVisible = true;
  Timer? _videoHideTimer;
  double? _videoDoubleTapX;
  double _videoHoldSpeed = 1.0;

  /// 지금 컨트롤러가 재생 중인 파일 경로(위치 저장 키).
  String? _videoPath;

  /// 5초 간격 위치 저장 타이머.
  Timer? _videoSaveTimer;

  /// 잠자기 타이머(끄면 null).
  Timer? _videoSleepTimer;

  /// 잠자기 타이머 분(0 = 끔). 메뉴 표시에 쓴다.
  int _videoSleepMinutes = 0;

  /// 이 영상의 완료 처리를 이미 했는가(리스너가 반복 호출해도 한 번만).
  bool _videoCompleted = false;

  /// 직전 프레임의 재생 여부(일시정지 순간을 잡아 위치를 저장한다).
  bool _videoWasPlaying = false;

  /// 자동 다음 재생으로 넘어갈 페이지(넘김 애니메이션이 부르는
  /// `onPageChanged`에서 재생까지 이어지게 한다).
  int? _videoAutoplayAt;

  /// 저장된 기본값을 이번 세션에 한 번만 읽었는가.
  ///
  /// 이후 영상 전환에는 세션에서 바꾼 값을 그대로 쓴다.
  bool _videoDefaultsApplied = false;

  // 히스토리 기록(위치 변경 시 디바운스, dispose 시 즉시 반영)
  Timer? _historyTimer;

  /// 처음 열린 항목 인덱스([startPage]를 적용할 대상 판단용).
  int _startItemIndex = 0;

  ReadingItem get _current => widget.items[_itemIndex];

  /// 지금 화면에 보이는 항목(정보 표시용).
  ///
  /// [_current]는 이 읽기 화면을 연 항목이라 스크롤해도 이름이 바뀌지 않는다.
  /// 목록을 넘겨 보는 중에는 지금 항목 이름을 보여 줘야 표시와 화면이 맞는다.
  ReadingItem get _visibleItem {
    switch (_current.kind) {
      case ReadingItemKind.image:
        if (_imageIndex >= 0 && _imageIndex < _imageItems.length) {
          return _imageItems[_imageIndex];
        }
      case ReadingItemKind.video:
        if (_videoIndex >= 0 && _videoIndex < _videoItems.length) {
          return _videoItems[_videoIndex];
        }
      case ReadingItemKind.book:
      case ReadingItemKind.text:
        break;
    }
    return _current;
  }

  /// 현재 적용 중인 설정(테스트/연결용).
  ReadingSettings get settings => _settings;

  /// 상단 툴바 표시 여부.
  bool get showChrome => _showChrome;

  /// 현재 재생 중인 동영상 항목 인덱스(테스트/연결용).
  int get videoIndex => _videoIndex;

  /// 이번 세션에 적용 중인 동영상 값(테스트/연결용).
  double get videoSpeed => _videoSpeed;
  bool get videoLoop => _videoLoop;
  bool get videoMuted => _videoMuted;
  bool get videoFill => _videoFill;

  /// 현재 이미지 항목 인덱스(테스트/연결용).
  int get imageIndex => _imageIndex;

  /// 현재 책 페이지(0-based, 테스트/연결용).
  int get bookPage => _bookPage;

  /// 스크러버 드래그 중 여부(테스트/연결용).
  bool get scrubbing => _scrubbing;

  @override
  void initState() {
    super.initState();
    _zoomTc.addListener(_syncZoomed);
    _previewScroll.addListener(_onPreviewScroll);
    _itemIndex = _resolveStartIndex();
    _startItemIndex = _itemIndex;
    _contentKey = widget.items.isEmpty
        ? widget.title
        : (_current.key.isNotEmpty ? _current.key : _current.name);
    _settings = _withReaderDefaults(
      _contentKey,
      ReadingSettingsStore.instance.forContent(_contentKey),
    );
    _imageItems = widget.items
        .where((ReadingItem it) => it.kind == ReadingItemKind.image)
        .toList(growable: false);
    _imageIndex = _indexIn(_imageItems);
    if (_imageIndex < 0) _imageIndex = 0;
    _imageController = PageController(initialPage: _imageIndex);
    _videoItems = widget.items
        .where((ReadingItem it) => it.kind == ReadingItemKind.video)
        .toList(growable: false);
    _videoIndex = _indexIn(_videoItems);
    if (_videoIndex < 0) _videoIndex = 0;
    _videoController = PageController(initialPage: _videoIndex);
    _imageScroll.addListener(_onImageScroll);
    _bookScroll.addListener(_onBookScroll);
    _textScroll.addListener(_onTextScroll);
    _load();
    // 스크롤 모드에서도 시작 항목 자리로 이동한다.
    _scheduleStartJump();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_interceptAttached) return;
    _interceptAttached = true;
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      _stack = stack;
      _prevIntercept = stack.interceptBack;
      stack.interceptBack = _onInterceptBack;
    }
  }

  @override
  void dispose() {
    final TabStack? stack = _stack;
    if (stack != null && stack.interceptBack == _onInterceptBack) {
      stack.interceptBack = _prevIntercept;
    }
    _labelTimer?.cancel();
    _scrollCooldown?.cancel();
    _historyTimer?.cancel();
    _groupHintTimer?.cancel();
    _revealTimer?.cancel();
    // 화면을 닫을 때 마지막 위치를 즉시 반영한다.
    _commitHistory();
    _imageController.dispose();
    _imageScroll.dispose();
    _previewScroll.dispose();
    _bookController.dispose();
    _bookScroll.dispose();
    _textScroll.dispose();
    _videoController.dispose();
    _videoHideTimer?.cancel();
    _videoSaveTimer?.cancel();
    _videoSleepTimer?.cancel();
    _saveVideoPosition();
    _video?.dispose();
    _book?.dispose();
    _zoomTc.removeListener(_syncZoomed);
    _zoomTc.dispose();
    super.dispose();
  }

  /// 뒤로가기는 바를 닫지 않고 곧바로 리딩모드를 나간다.
  bool _onInterceptBack() => false;

  void _toggleChrome() => setState(() => _showChrome = !_showChrome);

  // --- 화면 전체 확대(더블탭 · 두 손가락) --------------------------------

  /// 리딩 화면 본문 전체에 하나만 거는 확대 컨트롤러.
  final TransformationController _zoomTc = TransformationController();

  /// 마지막으로 '탭'으로 끝난 손가락을 뗀 시각(끌기는 탭으로 치지 않는다).
  Duration? _zoomLastTapUp;
  Offset _zoomLastPoint = Offset.zero;
  Offset _zoomDownPoint = Offset.zero;
  bool _zoomMoved = false;
  Offset _zoomTapPoint = Offset.zero;
  bool _zoomed = false;

  /// 화면에 닿아 있는 손가락 수(두 손가락 확대를 넘김보다 먼저 잡기 위해).
  int _pointers = 0;

  /// 두 손가락 이상이 닿아 있는가(확대/축소 중에는 넘김/스크롤을 잠근다).
  bool _pinching = false;

  /// 확대 상태에서 경계에 닿은 뒤 넘김으로 넘어가기 위해 모은 이동량.
  double _edgePull = 0;
  double _lastZoomTx = 0;

  /// 넘김/스크롤을 잠글지(핀치 중이거나 확대 중에는 끌기로 페이지가 넘어가지 않는다).
  bool get _pagerLocked => _pinching || _zoomed;

  /// 손가락 수를 세어 핀치 여부를 갱신한다.
  void _countPointer(int delta) {
    _pointers = (_pointers + delta).clamp(0, 10);
    final bool pinch = _pointers >= 2;
    if (pinch != _pinching && mounted) setState(() => _pinching = pinch);
  }

  /// 확대 상태에서 경계에 닿은 뒤 더 끌면 페이지를 넘긴다(삼성 갤러리식).
  void _onZoomInteractionUpdate(ScaleUpdateDetails d) {
    final double tx = _zoomTc.value.getTranslation().x;
    final double moved = tx - _lastZoomTx;
    _lastZoomTx = tx;
    if (!_zoomed || d.pointerCount > 1) {
      _edgePull = 0;
      return;
    }
    final double want = d.focalPointDelta.dx;
    final double stuck = want - moved; // 경계에 막혀 실제로 못 움직인 양
    if (want.abs() < 0.5 || stuck.abs() < 0.5) {
      _edgePull = 0;
      return;
    }
    _edgePull += stuck;
    if (_edgePull.abs() >= 80) {
      final int dir = _edgePull < 0 ? 1 : -1; // 왼쪽으로 밀면 다음 페이지
      _edgePull = 0;
      _turnPage(dir);
    }
  }

  /// 지금 붙어 있는 페이저로 한 쪽 넘긴다.
  void _turnPage(int dir) {
    final PageController? pager = _activePager();
    if (pager == null || !pager.hasClients) return;
    final int target = (pager.page ?? 0).round() + dir;
    if (target < 0) return;
    pager.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  /// 두 번 누름으로 볼 시간/거리(Flutter 기본 더블탭 기준과 비슷하게).
  static const Duration _zoomWindow = Duration(milliseconds: 400);
  static const double _zoomSlop = 80;

  /// 핀치로도 배율이 바뀌므로 확대 여부를 따라간다(바뀔 때만 다시 그린다).
  void _syncZoomed() {
    final bool z = _zoomTc.value.getMaxScaleOnAxis() > 1.01;
    if (z != _zoomed && mounted) setState(() => _zoomed = z);
  }

  /// 방금 스크롤했는가(두 번 탭 확대를 잠시 막는다).
  bool _recentlyScrolled = false;
  Timer? _scrollCooldown;

  /// 스크롤 활동을 표시하고 잠깐(300ms) 확대를 막는다.
  void _markScroll() {
    _recentlyScrolled = true;
    _scrollCooldown?.cancel();
    _scrollCooldown = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _recentlyScrolled = false;
    });
  }

  /// 지금 스크롤(넘김 포함)이 움직이는 중인가.
  bool get _scrollActive {
    if (_dragging) return true;
    for (final ScrollController c in <ScrollController>[
      _imageScroll,
      _bookScroll,
      _textScroll,
    ]) {
      if (c.hasClients && c.position.isScrollingNotifier.value) return true;
    }
    for (final PageController? p in <PageController?>[
      _imageController,
      _bookController,
      _videoController,
    ]) {
      if (p != null && p.hasClients && p.position.isScrollingNotifier.value) {
        return true;
      }
    }
    return false;
  }

  /// 두 번 탭하면 그 자리를 중심으로 화면 전체를 확대/축소한다.
  ///
  /// 스크롤/넘김이 움직이는 중이면 무시한다(스크롤하다 실수로 확대되는 것 방지).
  void _onZoomPointerDown(PointerDownEvent e) {
    _zoomDownPoint = e.localPosition;
    _zoomMoved = false;
    if (_pointers >= 2 || _scrollActive || _recentlyScrolled) {
      _zoomLastTapUp = null;
      return;
    }
    final Duration? last = _zoomLastTapUp;
    final Duration t = e.timeStamp;
    final Duration gap = last == null ? Duration.zero : t - last;
    final bool isDouble =
        last != null &&
        gap >= Duration.zero &&
        gap <= _zoomWindow &&
        (e.localPosition - _zoomLastPoint).distance <= _zoomSlop;
    if (isDouble) {
      _zoomLastTapUp = null;
      // 이번 손가락으로 이미 확대/축소했으니 다시 두 번 탭으로 이어지지 않게 한다.
      _zoomMoved = true;
      _zoomTapPoint = e.localPosition;
      _toggleZoom();
      return;
    }
    _zoomLastPoint = e.localPosition;
  }

  /// 손가락이 움직였으면 '탭' 후보에서 뺀다(끌고 난 뒤 확대가 풀리지 않게).
  void _onZoomPointerMove(PointerMoveEvent e) {
    if (!_zoomMoved && (e.localPosition - _zoomDownPoint).distance > 24) {
      _zoomMoved = true;
    }
  }

  /// 손을 뗄 때 움직이지 않았으면 탭으로 기록한다.
  void _onZoomPointerUp(PointerEvent e) {
    if (!_zoomMoved) _zoomLastTapUp = e.timeStamp;
  }

  void _toggleZoom() {
    if (_zoomed) {
      _zoomTc.value = Matrix4.identity();
      return;
    }
    const double s = 2.5;
    _zoomTc.value = Matrix4.identity()
      ..translateByDouble(
        -_zoomTapPoint.dx * (s - 1),
        -_zoomTapPoint.dy * (s - 1),
        0,
        1,
      )
      ..scaleByDouble(s, s, s, 1);
  }

  void _back() {
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack == null || !stack.pop()) {
      Navigator.maybePop(context);
    }
  }

  // ---------------------------------------------------------------- loading

  void _load() {
    if (widget.items.isEmpty) {
      setState(() => _imageError = tr('표시할 항목이 없습니다'));
      return;
    }
    final ReadingItem item = _current;
    final Future<String?> Function()? resolver = item.resolvePath;
    if (resolver == null) {
      _resolvedPath = item.path;
      _beginKindLoad();
      _scheduleNearbyPrefetch();
      return;
    }
    setState(() {
      _resolving = true;
      _resolveError = null;
      _resolvedPath = null;
    });
    resolver()
        .then((String? path) {
          if (!mounted) return;
          _resolving = false;
          if (path == null || path.isEmpty) {
            setState(() => _resolveError = tr('파일 경로를 확인할 수 없습니다'));
            return;
          }
          _resolvedPath = path;
          if (item.settingKey == null) {
            // 경로가 풀린 뒤 콘텐츠별 설정 키를 확정한다.
            _contentKey = path;
            _settings = _withReaderDefaults(
              path,
              ReadingSettingsStore.instance.forContent(path),
            );
          }
          _beginKindLoad();
          _scheduleNearbyPrefetch();
        })
        .catchError((Object _) {
          if (!mounted) return;
          setState(() {
            _resolving = false;
            _resolveError = tr('파일 경로를 확인할 수 없습니다');
          });
        });
  }

  void _beginKindLoad() {
    switch (_current.kind) {
      case ReadingItemKind.image:
        _loadImage();
      case ReadingItemKind.book:
        _openBook();
      case ReadingItemKind.text:
        _loadText();
      case ReadingItemKind.video:
        _loadVideo();
    }
  }

  // ---------------------------------------------------------------- history

  /// 처음 열린 항목이 책일 때 [ReadingModeScreen.startPage]를 적용한다.
  int _initialBookPage(int pageCount) {
    if (_itemIndex != _startItemIndex) return 0;
    final int? sp = widget.startPage;
    if (sp == null || sp <= 0) return 0;
    return sp.clamp(0, pageCount <= 0 ? 0 : pageCount - 1);
  }

  /// [startPage]로 연 책을 그 페이지 자리로 맞춘다(페이지/스크롤 모드).
  void _jumpToInitialBookPage() {
    if (_bookPage <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      if (_settings.pages == ReadingPages.off) {
        _scheduleStartJump();
      } else if (_bookController.hasClients) {
        _bookController.jumpToPage(_bookViewIndexForPage(_bookPage));
      }
    });
  }

  /// 위치가 바뀔 때마다 호출. 마지막 변경 후 1.5초 뒤에 기록한다.
  void _scheduleHistory() {
    _historyTimer?.cancel();
    _historyTimer = Timer(const Duration(milliseconds: 1500), _commitHistory);
  }

  /// 로드 직후처럼 곧바로 남겨야 할 때.
  void _recordHistoryNow() {
    _historyTimer?.cancel();
    _historyTimer = null;
    _commitHistory();
  }

  /// 현재 상태를 히스토리에 반영한다(대상이 아니면 조용히 넘어간다).
  Future<void> _commitHistory() async {
    try {
      final HistoryStore store = HistoryStore.instance;
      // 폴더 세션: 항목이 여럿인 이미지/영상 묶음.
      if (widget.items.length > 1 && _current.kind != ReadingItemKind.book) {
        final int pageCount = _imageItems.length + _videoItems.length;
        if (pageCount == 0) return;
        store.record(
          id: await _folderHistoryId(),
          name: widget.title,
          kind: HistoryKind.folder,
          pageCount: pageCount,
          lastPage: _activeIndex + 1,
          thumb: await _resolvedHistoryPath(_visibleItem),
        );
        return;
      }
      switch (_current.kind) {
        case ReadingItemKind.book:
          final BookDocument? doc = _book;
          if (doc == null) return;
          final String path = _bookPath ?? _path;
          store.record(
            id: path,
            name: doc.title,
            kind: HistoryKind.book,
            location: _parentOf(path),
            pageCount: doc.pageCount,
            lastPage: _bookPage + 1,
            thumb: await _bookHistoryThumb(path),
          );
        case ReadingItemKind.image:
        case ReadingItemKind.video:
        case ReadingItemKind.text:
          if (!SettingsStore.instance.recordOtherFiles) return;
          final String? path = await _resolvedHistoryPath(_current);
          if (path == null || path.isEmpty) return;
          store.record(
            id: path,
            name: _current.name,
            kind: switch (_current.kind) {
              ReadingItemKind.video => HistoryKind.video,
              ReadingItemKind.text => HistoryKind.text,
              _ => HistoryKind.image,
            },
            location: _parentOf(path),
            thumb: _current.kind == ReadingItemKind.image ? path : null,
          );
      }
    } catch (_) {
      // 기록 실패는 화면 동작을 막지 않는다.
    }
  }

  /// 폴더 세션의 기록 id. 항목들이 모두 로컬이면 공통 부모로, 아니면 제목으로.
  /// 폴더 히스토리 id. 갤러리에서 연 것과 북마크로 연 것이 같은 항목이 되도록
  /// 항목들의 실제 경로에서 공통 부모를 구한다(지연 경로도 해석한다).
  Future<String> _folderHistoryId() async {
    final String? dir = await _commonLocalParentResolved();
    return dir == null || dir.isEmpty
        ? 'folder:${widget.title}'
        : 'folder:$dir';
  }

  /// 임시 캐시 폴더로 풀린 경로인가(경로가 매번 달라져 히스토리 id로 못 쓴다).
  bool _isCachePath(String path) {
    final String parent = _parentOf(path);
    if (parent.isEmpty) return false;
    final String base = parent.split(RegExp(r'[/\\]')).last;
    return base.startsWith('laf_fs_') ||
        base.startsWith('laf_rar_') ||
        base.startsWith('laf_remote_') ||
        base.startsWith('laf_zip') ||
        base.startsWith('laf_book');
  }

  /// 항목들의 공통 부모 폴더(지연 경로도 해석). 임시 캐시로 풀린 항목은
  /// 경로가 매번 달라지므로 제목 기준으로 되돌린다.
  Future<String?> _commonLocalParentResolved({int limit = 3}) async {
    String? dir;
    int seen = 0;
    for (final ReadingItem it in widget.items) {
      if (it.kind == ReadingItemKind.book) continue;
      if (seen >= limit) break;
      seen++;
      String path = it.path;
      final Future<String?> Function()? res = it.resolvePath;
      if (path.isEmpty && res != null) {
        try {
          path = await res() ?? '';
        } catch (_) {
          path = '';
        }
      }
      if (path.isEmpty || _isCachePath(path)) return null;
      final String parent = _parentOf(path);
      if (parent.isEmpty) return null;
      if (dir == null) {
        dir = parent;
      } else if (dir != parent) {
        return null;
      }
    }
    return dir;
  }

  String? _commonLocalParent() {
    String? dir;
    for (final ReadingItem it in widget.items) {
      if (it.resolvePath != null) return null; // 원격/SAF는 경로를 모른다
      final String parent = _parentOf(it.path);
      if (parent.isEmpty) return null;
      if (dir == null) {
        dir = parent;
      } else if (dir != parent) {
        return null;
      }
    }
    return dir;
  }

  /// 이미 해석된 경로만 돌려준다(원격/SAF를 새로 내려받지 않는다).
  Future<String?> _resolvedHistoryPath(ReadingItem item) async {
    if (item.resolvePath == null) return item.path;
    final Future<String?>? cached = _pathCache[item];
    if (cached != null) return cached;
    if (identical(item, _current)) return _resolvedPath;
    return null;
  }

  /// 책 커버 캐시에서 첫 장 썸네일 경로를 얻는다(실패하면 null).
  Future<String?> _bookHistoryThumb(String path) async {
    if (path.isEmpty) return null;
    try {
      final File f = File(path);
      if (!f.existsSync()) return null;
      final FileStat st = f.statSync();
      return await CoverCache.instance.coverFor(
        path,
        mtimeMs: st.modified.millisecondsSinceEpoch,
        sizeBytes: st.size,
      );
    } catch (_) {
      return null;
    }
  }

  static String _parentOf(String path) {
    final String p = path.replaceAll('\\', '/');
    final int i = p.lastIndexOf('/');
    if (i <= 0) return '';
    return p.substring(0, i);
  }

  /// 항목별 경로(지연 경로는 한 번만 해석해 캐시).
  Future<String?> _pathFor(ReadingItem item) =>
      _pathCache.putIfAbsent(item, () => item.resolvedPath());

  /// 현재 항목의 해석된 경로(해석 완료 후 호출).
  String get _path => _resolvedPath ?? '';

  void _loadImage() {
    if (_imageItems.isEmpty) {
      setState(() => _imageError = tr('표시할 이미지가 없습니다'));
      return;
    }
    for (final ReadingItem it in _imageItems) {
      if (it.resolvePath != null) continue; // 지연 경로는 페이지에서 해석
      if (!File(it.path).existsSync()) {
        setState(
          () =>
              _imageError = tr('파일을 찾을 수 없습니다\n{path}')
                  .replaceAll('{path}', it.path),
        );
        return;
      }
    }
    setState(() => _imageError = null);
    _recordHistoryNow();
  }

  Future<void> _openBook() async {
    setState(() {
      _bookLoading = true;
      _bookError = null;
      _bookNeedsPassword = false;
    });
    _bookPageCache.clear();
    late BookDocument doc;
    try {
      doc = await openBookDocument(_path);
    } on PasswordRequiredException catch (e) {
      if (!mounted) return;
      setState(() {
        _bookLoading = false;
        _bookError = e;
        _bookNeedsPassword = true;
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _bookLoading = false;
        _bookError = e;
      });
      return;
    }
    if (!mounted) {
      await doc.dispose();
      return;
    }
    final BookDocument? old = _book;
    setState(() {
      _book = doc;
      _bookPath = _path;
      _bookLoading = false;
      _bookPage = _initialBookPage(doc.pageCount);
    });
    await old?.dispose();
    _jumpToInitialBookPage();
    _recordHistoryNow();
    _prefetchNearby();
  }

  Future<void> _promptBookPassword() async {
    final TextEditingController controller = TextEditingController();
    final String? password = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(tr('비밀번호 필요')),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('압축 비밀번호')),
          onSubmitted: (String v) => Navigator.of(ctx).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(tr('열기')),
          ),
        ],
      ),
    );
    if (password == null || password.isEmpty) return;
    await _openBookWith(password);
  }

  Future<void> _openBookWith(String password) async {
    setState(() {
      _bookLoading = true;
      _bookError = null;
      _bookNeedsPassword = false;
    });
    _bookPageCache.clear();
    try {
      final BookDocument doc = await openBookDocument(
        _path,
        password: password,
      );
      if (!mounted) {
        await doc.dispose();
        return;
      }
      final BookDocument? old = _book;
      setState(() {
        _book = doc;
        _bookPath = _path;
        _bookLoading = false;
        _bookPage = _initialBookPage(doc.pageCount);
      });
      await old?.dispose();
      _jumpToInitialBookPage();
      _recordHistoryNow();
    } on PasswordRequiredException catch (e) {
      if (!mounted) return;
      setState(() {
        _bookLoading = false;
        _bookError = e;
        _bookNeedsPassword = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _bookLoading = false;
        _bookError = e;
      });
    }
  }

  Future<void> _loadText() async {
    setState(() {
      _textLoading = true;
      _textError = false;
    });
    if (!File(_path).existsSync()) {
      setState(() {
        _textLoading = false;
        _textError = true;
      });
      return;
    }
    final String text = await TextPreview.readAll(_path);
    if (!mounted) return;
    setState(() {
      _text = text;
      _textLoading = false;
      _textError = false;
    });
    _recordHistoryNow();
  }

  Future<void> _loadVideo() async {
    if (_videoItems.isEmpty) {
      setState(() => _videoError = true);
      return;
    }
    await _startVideo(_videoIndex);
  }

  /// [index] 동영상을 재생 대기 상태로 만든다.
  ///
  /// [autoplay]는 자동 다음 재생으로 넘어왔을 때만 true다. 화면 전환 시 이전
  /// 컨트롤러는 위치를 저장한 뒤 해제된다.
  Future<void> _startVideo(int index, {bool autoplay = false}) async {
    final int token = ++_videoToken;
    _videoAutoplayAt = null;
    // 저장된 동영상 기본값은 이 세션에서 한 번만 읽는다. 이후 전환에는
    // 재생 중 사용자가 바꾼 값이 유지된다.
    if (!_videoDefaultsApplied) {
      _videoDefaultsApplied = true;
      final SettingsStore g = SettingsStore.instance;
      _videoSpeed = g.videoDefaultSpeed;
      _videoHoldSpeed = _videoSpeed;
      _videoLoop = g.videoLoop;
      _videoMuted = g.videoMuted;
      _videoFill = g.videoFill;
    }
    // 이전 영상 위치를 남기고 5초 저장/잠자기 타이머를 정리한다.
    _saveVideoPosition();
    _videoSaveTimer?.cancel();
    _videoSaveTimer = null;
    _videoSleepTimer?.cancel();
    _videoSleepTimer = null;
    _videoSleepMinutes = 0;
    _videoCompleted = false;
    _videoWasPlaying = false;
    _videoPath = null;
    setState(() {
      _videoReady = false;
      _videoError = false;
    });
    final ReadingItem item = _videoItems[index];
    String? path;
    try {
      path = await _pathFor(item);
    } catch (_) {
      path = null;
    }
    if (!mounted || token != _videoToken) return;
    if (path == null || path.isEmpty || !File(path).existsSync()) {
      setState(() => _videoError = true);
      return;
    }
    final VideoPlayerController? old = _video;
    final VideoPlayerController controller = VideoPlayerController.file(
      File(path),
    );
    try {
      await controller.initialize();
      if (!mounted || token != _videoToken) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(_videoLoop);
      await controller.setVolume(_videoMuted ? 0 : 1);
      await controller.setPlaybackSpeed(_videoSpeed);
      // 이어보기: 설정이 켜져 있고 5초~95% 구간일 때만 복원한다.
      if (SettingsStore.instance.videoResume) {
        final Duration? saved = await VideoPositionStore.instance.load(path);
        final Duration? resume = VideoPositionStore.resumePosition(
          saved,
          controller.value.duration,
        );
        if (resume != null) await controller.seekTo(resume);
      }
      if (!mounted || token != _videoToken) {
        await controller.dispose();
        return;
      }
      controller.addListener(() => _onVideoValue(controller));
      _videoPath = path;
      setState(() {
        _video = controller;
        _videoReady = true;
        _videoError = false;
      });
      await old?.dispose();
      _videoWasPlaying = controller.value.isPlaying;
      _videoSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted &&
            identical(_video, controller) &&
            controller.value.isPlaying) {
          _saveVideoPosition();
        }
      });
      if (autoplay) {
        await controller.play();
        _scheduleVideoHide();
      }
      _recordHistoryNow();
    } catch (_) {
      await controller.dispose();
      if (!mounted || token != _videoToken) return;
      setState(() => _videoError = true);
    }
  }

  /// 현재 영상 위치를 저장한다(멈춤/화면 전환/5초 간격).
  ///
  /// 끝까지 본 위치(95% 이상)는 저장하지 않는다. 다음에 열면 처음부터다.
  void _saveVideoPosition() {
    final VideoPlayerController? controller = _video;
    final String? path = _videoPath;
    if (controller == null || path == null) return;
    if (!controller.value.isInitialized) return;
    final VideoPlayerValue value = controller.value;
    final Duration duration = value.duration;
    if (duration.inMilliseconds > 0 &&
        value.position.inMilliseconds >=
            duration.inMilliseconds * VideoPositionStore.endFraction) {
      return;
    }
    unawaited(VideoPositionStore.instance.save(path, value.position));
  }

  /// 재생 값 변화: 완료 감지(자동 다음)와 일시정지 시 위치 저장.
  void _onVideoValue(VideoPlayerController controller) {
    if (!mounted || !identical(controller, _video)) return;
    final VideoPlayerValue value = controller.value;
    if (value.isCompleted) {
      if (!_videoCompleted) {
        _videoCompleted = true;
        _onVideoCompleted();
      }
    } else {
      _videoCompleted = false;
    }
    if (_videoWasPlaying && !value.isPlaying && !value.isCompleted) {
      _saveVideoPosition();
    }
    _videoWasPlaying = value.isPlaying;
  }

  /// 끝까지 본 영상은 위치를 지우고, 설정에 따라 다음 영상으로 넘어간다.
  ///
  /// 한 영상 반복이 켜져 있으면 자동 다음 재생을 하지 않는다.
  void _onVideoCompleted() {
    final String? path = _videoPath;
    if (path != null) unawaited(VideoPositionStore.instance.clear(path));
    final int? next = nextVideoIndex(
      index: _videoIndex,
      count: _videoItems.length,
      autoplayNext: SettingsStore.instance.videoAutoplayNext,
      loop: _videoLoop,
    );
    if (next == null) return;
    _playVideoAt(next);
  }

  /// [index] 영상으로 넘어가고, 넘김 애니메이션의 페이지 변경에서 재생한다.
  void _playVideoAt(int index) {
    if (index < 0 || index >= _videoItems.length) return;
    _videoAutoplayAt = index;
    if (_videoController.hasClients) {
      unawaited(
        _videoController.animateToPage(
          index,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      _videoAutoplayAt = null;
      setState(() => _videoIndex = index);
      unawaited(_startVideo(index, autoplay: true));
    }
  }

  void _retry() {
    final BookDocument? old = _book;
    final VideoPlayerController? oldVideo = _video;
    _saveVideoPosition();
    _videoSaveTimer?.cancel();
    _videoSaveTimer = null;
    _videoSleepTimer?.cancel();
    _videoSleepTimer = null;
    _videoSleepMinutes = 0;
    _videoPath = null;
    _videoCompleted = false;
    _videoWasPlaying = false;
    _videoAutoplayAt = null;
    setState(() {
      _resolvedPath = null;
      _resolveError = null;
      _resolving = false;
      _pathCache.clear();
      _imageError = null;
      _book = null;
      _bookError = null;
      _bookLoading = false;
      _bookNeedsPassword = false;
      _bookPageCache.clear();
      _text = null;
      _textLoading = false;
      _textError = false;
      _video = null;
      _videoReady = false;
      _videoError = false;
      _videoIndex = 0;
      _videoToken++;
      _imageIndex = 0;
      _bookPage = 0;
      _scrubbing = false;
      _scrubValue = 0;
      _thumbCache.clear();
    });
    old?.dispose();
    oldVideo?.dispose();
    _load();
  }

  // -------------------------------------------------------------- settings

  /// Custom 탭의 리더 기본값을 아직 사용자 설정이 없는 콘텐츠에 적용한다.
  /// 한 번이라도 리더에서 저장한 콘텐츠는 그 값을 그대로 존중한다.
  ReadingSettings _withReaderDefaults(String key, ReadingSettings s) {
    if (ReadingSettingsStore.instance.hasContent(key)) return s;
    final SettingsStore? g = SettingsStore.instanceOrNull;
    if (g == null) return s;
    ReadingSettings out = s;
    if (g.readerTwoPage && out.pages == ReadingPages.one) {
      out = out.copyWith(pages: ReadingPages.two);
    }
    if (g.readerCrop && out.fit == ReadingFit.contain) {
      out = out.copyWith(fit: ReadingFit.fitWidth);
    }
    return out;
  }

  /// 설정을 바꿔도 보던 위치(페이지/스크롤 비율)에 그대로 남는다.
  void _apply(ReadingSettings s) {
    final _ReadingPos before = _capturePosition();
    // 맞춤/방향이 바뀌면 항목 크기가 달라지므로 시작 위치 계산을 새로 한다.
    _prefetchTarget = null;
    _startJumpPending = false;
    setState(() => _settings = s);
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      _restorePosition(before);
      // 스크롤 모드에서는 보던 '항목' 자리로 다시 맞춘다(목록이 새로 붙으므로
      // 몇 프레임 미뤄 재시도한다). 기준 항목은 바꾸기 전에 잡아 둔다.
      if (_scrollFlowActive) _scheduleStartJump(before.index);
    });
  }

  ScrollController _activeScroll() => switch (_current.kind) {
    ReadingItemKind.book => _bookScroll,
    ReadingItemKind.text => _textScroll,
    _ => _imageScroll,
  };

  /// 지금 흐름의 항목 수(스크롤 보정에 쓴다).
  int _activeItemCount() => switch (_current.kind) {
    ReadingItemKind.book => _book?.pageCount ?? 0,
    ReadingItemKind.image => _imageItems.length,
    ReadingItemKind.video => _videoItems.length,
    ReadingItemKind.text => 1,
  };

  PageController? _activePager() => switch (_current.kind) {
    ReadingItemKind.book => _bookController,
    ReadingItemKind.image => _imageController,
    ReadingItemKind.video => _videoController,
    ReadingItemKind.text => null,
  };

  /// 지금 본문을 페이지 넘김(PageView)으로 그리는가.
  ///
  /// 종류마다 기준이 달라(책=페이지 설정, 이미지=넘김/스크롤, 동영상=항상 넘김)
  /// 위치 캡처·복원이 본문과 어긋나지 않게 한 곳에서 판단한다.
  bool get _pagerActive => switch (_current.kind) {
    ReadingItemKind.book => _settings.pages != ReadingPages.off,
    ReadingItemKind.image => _settings.flow == ReadingFlow.paged,
    ReadingItemKind.video => true,
    ReadingItemKind.text => false,
  };

  int get _activeIndex => switch (_current.kind) {
    ReadingItemKind.book => _bookPage,
    ReadingItemKind.image => _imageIndex,
    ReadingItemKind.video => _videoIndex,
    ReadingItemKind.text => 0,
  };

  _ReadingPos _capturePosition() {
    // 넘김 모드: 페이지 번호(책은 페이지, 그 외는 항목)를 그대로 기억한다.
    if (_pagerActive) return _ReadingPos(index: _activeIndex, fraction: 0);
    final ScrollController c = _activeScroll();
    if (!c.hasClients) {
      return _ReadingPos(index: _activeIndex, fraction: 0);
    }
    final double max = c.position.maxScrollExtent;
    return _ReadingPos(
      index: _activeIndex,
      fraction: max > 0 ? (c.offset / max).clamp(0.0, 1.0) : 0,
    );
  }

  void _restorePosition(_ReadingPos pos) {
    if (_pagerActive) {
      _restorePager(pos.index);
      return;
    }
    final ScrollController c = _activeScroll();
    if (!c.hasClients) return;
    final double max = c.position.maxScrollExtent;
    final double target = (pos.fraction * max).clamp(0.0, max);
    if ((c.offset - target).abs() > 1) c.jumpTo(target);
  }

  /// 넘김 모드로 바꾼 뒤 보던 자리로 되돌린다.
  ///
  /// PageView는 새로 붙을 때 컨트롤러의 initialPage(0)로 시작하므로,
  /// 컨트롤러가 붙을 때까지 몇 프레임 미뤄 다시 시도한다.
  void _restorePager(int page, {int attempt = 0}) {
    if (!mounted) return;
    final PageController? pager = _activePager();
    if (pager == null) return;
    if (!pager.hasClients) {
      if (attempt < 8) {
        WidgetsBinding.instance.addPostFrameCallback(
          (Duration _) => _restorePager(page, attempt: attempt + 1),
        );
      }
      return;
    }
    // 화면과 상태값을 맞춘다(0페이지로 시작해 배지/스크러버가 어긋나는 것 방지).
    switch (_current.kind) {
      case ReadingItemKind.book:
        if (_bookPage != page) setState(() => _bookPage = page);
      case ReadingItemKind.image:
        if (_imageIndex != page) setState(() => _imageIndex = page);
      case ReadingItemKind.video:
      case ReadingItemKind.text:
        break;
    }
    // 책은 페이지 번호를 뷰(스프레드) 인덱스로 바꿔야 한다.
    final int target = _current.kind == ReadingItemKind.book
        ? _bookViewIndexForPage(page)
        : page;
    final int? current = pager.page?.round();
    if (current != target) pager.jumpToPage(target);
    if (_pageCountOfCurrentKind() > 0) _scheduleHistory();
  }

  int _pageCountOfCurrentKind() => switch (_current.kind) {
    ReadingItemKind.book => _book?.pageCount ?? 0,
    ReadingItemKind.image => _imageItems.length,
    ReadingItemKind.video => _videoItems.length,
    ReadingItemKind.text => 0,
  };

  /// 맞춤 방식을 돌아가며 바꾼다(담기 → 좌우 → 상하 → 커스텀).
  void _cycleFit() {
    final ReadingFit next = switch (_settings.fit) {
      ReadingFit.contain => ReadingFit.fitWidth,
      ReadingFit.fitWidth => ReadingFit.fitHeight,
      ReadingFit.fitHeight => ReadingFit.custom,
      ReadingFit.custom => ReadingFit.contain,
    };
    _apply(_settings.copyWith(fit: next));
  }

  /// 커스텀 여백 비율을 고른다.
  ///
  /// 값은 '남길 여백'이다. 100%면 담기(자르지 않음) 그대로, 0%면 스크롤
  /// 방향과 직각인 쪽을 꽉 채우고 남는 부분을 잘라 낸다. 스크롤 방향(주
  /// 방향)은 어떤 값에서도 자르지 않는다.
  Future<void> _editCustomScale() async {
    double value = _settings.customScale.clamp(
      ReadingSettings.minCustomScale,
      ReadingSettings.maxCustomScale,
    );
    final double? result = await showDialog<double>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
          title: Text(tr('커스텀 여백')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${(value * 100).round()}%',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                _settings.axis == ReadingAxis.horizontal
                    ? tr('위아래 여백을 얼마나 없앨지 (100% = 담기 그대로)')
                    : tr('좌우 여백을 얼마나 없앨지 (100% = 담기 그대로)'),
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              Slider(
                value: value,
                min: ReadingSettings.minCustomScale,
                max: ReadingSettings.maxCustomScale,
                divisions: 20,
                label: '${(value * 100).round()}%',
                onChanged: (double v) => setLocal(() => value = v),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(tr('취소')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(value),
              child: Text(tr('적용')),
            ),
          ],
        ),
      ),
    );
    if (result != null) {
      _apply(_settings.copyWith(fit: ReadingFit.custom, customScale: result));
    }
  }

  Future<void> _editGap() async {
    double value = _settings.gap;
    final double? result = await showDialog<double>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
          title: Text(tr('페이지 간격')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('${value.round()} px'),
              Slider(
                value: value.clamp(
                  ReadingSettings.minGap,
                  ReadingSettings.maxGap,
                ),
                min: ReadingSettings.minGap,
                max: ReadingSettings.maxGap,
                divisions: 48,
                label: '${value.round()}',
                onChanged: (double v) => setLocal(() => value = v),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(tr('취소')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(value),
              child: Text(tr('적용')),
            ),
          ],
        ),
      ),
    );
    if (result != null) _apply(_settings.copyWith(gap: result));
  }

  Future<void> _saveTo(bool global) async {
    final ReadingSettingsStore store = ReadingSettingsStore.instance;
    if (global) {
      await store.saveGlobal(_settings);
    } else {
      await store.saveForContent(_contentKey, _settings);
    }
    if (!mounted) return;
    _snack(global ? tr('전역 설정으로 저장했습니다') : tr('이 콘텐츠에 저장했습니다'));
  }

  Future<void> _savePresetDialog() async {
    final TextEditingController controller = TextEditingController();
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(tr('프리셋 이름')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('예: 야간 만화')),
          onSubmitted: (String v) => Navigator.of(ctx).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(tr('저장')),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await ReadingSettingsStore.instance.savePreset(name, _settings);
    if (!mounted) return;
    setState(() {});
    _snack(tr('프리셋 "{name}"을(를) 저장했습니다').replaceAll('{name}', name.trim()));
  }

  Future<void> _deletePresetDialog() async {
    final List<ReadingPreset> user = ReadingSettingsStore.instance.presets
        .where((ReadingPreset p) => !p.builtIn)
        .toList(growable: false);
    if (user.isEmpty) {
      _snack(tr('삭제할 프리셋이 없습니다'));
      return;
    }
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => SimpleDialog(
        title: Text(tr('프리셋 삭제')),
        children: <Widget>[
          for (final ReadingPreset p in user)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(p.name),
              child: Text(p.name),
            ),
        ],
      ),
    );
    if (name == null) return;
    await ReadingSettingsStore.instance.deletePreset(name);
    if (!mounted) return;
    setState(() {});
    _snack(tr('프리셋 "{name}"을(를) 삭제했습니다').replaceAll('{name}', name));
  }

  // ------------------------------------------------------------ open with

  String _mimeFor(String path) {
    final String lower = path.toLowerCase();
    final int dot = lower.lastIndexOf('.');
    final String ext = dot < 0 ? '' : lower.substring(dot);
    switch (ext) {
      case '.png':
        return 'image/png';
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.gif':
        return 'image/gif';
      case '.webp':
        return 'image/webp';
      case '.bmp':
        return 'image/bmp';
      case '.mp4':
      case '.m4v':
        return 'video/mp4';
      case '.mkv':
        return 'video/x-matroska';
      case '.webm':
        return 'video/webm';
      case '.avi':
        return 'video/x-msvideo';
      case '.mov':
      case '.qt':
        return 'video/quicktime';
      case '.3gp':
        return 'video/3gpp';
      case '.3g2':
        return 'video/3gpp2';
      case '.ts':
      case '.m2ts':
      case '.mts':
      case '.m2t':
        return 'video/mp2t';
      case '.flv':
        return 'video/x-flv';
      case '.f4v':
        return 'video/x-f4v';
      case '.wmv':
        return 'video/x-ms-wmv';
      case '.asf':
        return 'video/x-ms-asf';
      case '.mpg':
      case '.mpeg':
      case '.mpe':
      case '.m1v':
      case '.m2v':
      case '.mpv':
        return 'video/mpeg';
      case '.vob':
        return 'video/dvd';
      case '.ogv':
      case '.ogg':
        return 'video/ogg';
      case '.rm':
        return 'application/vnd.rn-realmedia';
      case '.rmvb':
        return 'application/vnd.rn-realmedia-vbr';
      case '.divx':
        return 'video/divx';
      case '.mxf':
        return 'application/mxf';
      case '.dv':
        return 'video/x-dv';
      case '.amv':
        return 'video/x-amv';
      case '.wtv':
        return 'video/x-ms-wtv';
      case '.pdf':
        return 'application/pdf';
      case '.zip':
      case '.cbz':
        return 'application/zip';
      case '.rar':
      case '.cbr':
        return 'application/vnd.rar';
      case '.7z':
      case '.cb7':
        return 'application/x-7z-compressed';
      case '.txt':
      case '.log':
      case '.md':
        return 'text/plain';
      default:
        return 'application/octet-stream';
    }
  }

  Future<void> _openWithSheet() async {
    final ReadingItem item = _current;
    final String path = _path.isNotEmpty ? _path : item.path;
    // 시스템 기본 '연결 프로그램' 선택창을 띄운다(앱 목록을 따로 그리지 않는다).
    await _launchOpen(_mimeFor(path), null);
  }

  Future<void> _launchOpen(String mime, String? packageName) async {
    final String path = _path.isNotEmpty ? _path : _current.path;
    bool ok;
    try {
      ok = await ExternalOpen.openWith(
        path,
        mimeType: mime,
        packageName: packageName,
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (!ok) _snack(tr('연결 프로그램을 실행하지 못했습니다'));
  }

  Future<void> _shortcutDialog() async {
    bool supported;
    try {
      supported = await ExternalOpen.canPinShortcut();
    } catch (_) {
      supported = false;
    }
    if (!mounted) return;
    if (!supported) {
      await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: Text(tr('바로가기')),
          content: Text(tr('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다.')),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(tr('확인')),
            ),
          ],
        ),
      );
      return;
    }
    final String path = _path.isNotEmpty ? _path : _current.path;
    final bool? ok = await pinShortcutWithSettings(
      context,
      path: path,
      name: _current.name,
      isFolder: false,
    );
    if (!mounted || ok == null) return;
    _snack(ok ? tr('바로가기를 추가했습니다') : tr('바로가기를 추가하지 못했습니다'));
  }

  void _snack(String message) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ------------------------------------------------------- 진행도/스크러버

  /// [i]번째 항목이 차지하는 주 방향 크기(간격 포함).
  double _extentAt(int i, Size vp) {
    final Size box = readingContentSize(_settings, vp, _aspectAt(i));
    return (_settings.axis == ReadingAxis.vertical ? box.height : box.width) +
        _settings.gap;
  }

  /// [index]번째 항목이 시작하는 스크롤 위치(px).
  double _offsetForIndex(int index, Size vp) {
    double acc = 0;
    for (int i = 0; i < index; i++) {
      acc += _extentAt(i, vp);
    }
    return acc;
  }

  /// 스크롤 위치(px)에 놓인 항목 번호와 그 항목의 시작 위치를 찾는다.
  ///
  /// 항목 크기가 제각각이라(웹툰) 화면 높이로 나눠서는 알 수 없다.
  /// 스크롤 중에는 보통 한 칸씩만 움직이므로 지금 위치에서 걸어가며 찾는다.
  (int, double) _indexAt(double pixels, int count, Size vp, int hint) {
    if (count <= 0) return (0, 0);
    int i = hint.clamp(0, count - 1);
    double start = _offsetForIndex(i, vp);
    while (i > 0 && pixels < start) {
      i--;
      start -= _extentAt(i, vp);
    }
    while (i < count - 1 && pixels >= start + _extentAt(i, vp)) {
      start += _extentAt(i, vp);
      i++;
    }
    return (i, start);
  }

  void _onImageScroll() {
    if (!_imageScroll.hasClients) return;
    final ScrollPosition pos = _imageScroll.position;
    if (pos.maxScrollExtent <= 0 || pos.viewportDimension <= 0) return;
    final (int idx, double start) = _indexAt(
      pos.pixels,
      _imageItems.length,
      MediaQuery.sizeOf(context),
      _anchorIndex,
    );
    _anchorIndex = idx;
    _anchorOffset = start;
    if (idx != _imageIndex) {
      setState(() => _imageIndex = idx);
      _scheduleHistory();
    }
  }

  void _onBookScroll() {
    if (!_bookScroll.hasClients) return;
    final ScrollPosition pos = _bookScroll.position;
    final int count = _book?.pageCount ?? 0;
    if (pos.maxScrollExtent <= 0 || pos.viewportDimension <= 0 || count == 0) {
      return;
    }
    final (int idx, double start) = _indexAt(
      pos.pixels,
      count,
      MediaQuery.sizeOf(context),
      _anchorIndex,
    );
    _anchorIndex = idx;
    _anchorOffset = start;
    if (idx != _bookPage) {
      setState(() => _bookPage = idx);
      _scheduleHistory();
    }
    // 다음 페이지들을 미리 받아 두어 스크롤이 걸리지 않게 한다(상한 있음).
    if (_settings.pages == ReadingPages.off) {
      for (int i = idx; i <= idx + 2 && i < count; i++) {
        unawaited(_pageFuture(i));
      }
      _trimBookCache(keepFrom: idx - 1);
    }
    _prefetchNearby();
  }

  /// 다음 프레임에 주변 항목 미리 읽기를 시작한다(빌드 중 호출 방지).
  void _scheduleNearbyPrefetch() {
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (mounted) _prefetchNearby();
    });
  }

  /// 지금 보는 위치 주변(±[range])을 미리 준비해 넘길 때 렉이 없게 한다.
  ///
  /// - 책: 페이지 바이트(압축 해제/렌더)를 미리 받아 둔다. 이미지 캐시가 남는다.
  /// - 이미지 폴더: 이웃 사진을 미리 디코드해 둔다(지연 경로는 해석까지).
  /// 이미 보고 있는 항목과 범위 밖은 건너뛴다.
  void _prefetchNearby() {
    const int range = 2;
    switch (_current.kind) {
      case ReadingItemKind.book:
        final int count = _book?.pageCount ?? 0;
        if (count == 0) return;
        for (int i = _bookPage - range; i <= _bookPage + range; i++) {
          if (i < 0 || i >= count || i == _bookPage) continue;
          unawaited(_pageFuture(i));
        }
        _trimBookCacheToWindow();
      case ReadingItemKind.image:
        if (_imageItems.length < 2) return;
        for (int i = _imageIndex - range; i <= _imageIndex + range; i++) {
          if (i < 0 || i >= _imageItems.length || i == _imageIndex) continue;
          unawaited(_prefetchImage(_imageItems[i]));
        }
      case ReadingItemKind.video:
      case ReadingItemKind.text:
        return;
    }
  }

  /// 사진 한 장을 미리 디코드해 둔다(지연 경로면 경로 해석부터).
  Future<void> _prefetchImage(ReadingItem item) async {
    try {
      final String? path = await _pathFor(item);
      if (!mounted || path == null || path.isEmpty) return;
      final File file = File(path);
      if (!file.existsSync()) return;
      await precacheImage(
        FileImage(file),
        context,
        onError: (Object _, StackTrace? _) {},
      );
    } catch (_) {
      // 미리 받기 실패는 무시한다(화면에 나올 때 다시 시도된다).
    }
  }

  /// 스크롤 모드에서 메모리를 묶기 위해 먼 쪽 페이지는 버린다.
  void _trimBookCache({required int keepFrom}) {
    if (_bookPageCache.length <= 8) return;
    final List<int> keys = _bookPageCache.keys.toList()..sort();
    for (final int k in keys) {
      if (_bookPageCache.length <= 8) break;
      if (k < keepFrom) _bookPageCache.remove(k);
    }
  }

  /// 지금 보는 페이지에서 먼 것부터 버려 캐시를 [keep]개 이하로 유지한다.
  ///
  /// 한장 넘김 모드에서도 쌓이지 않게 한다(특히 pdf는 페이지마다 렌더 결과가 쌓인다).
  void _trimBookCacheToWindow({int keep = 12}) {
    if (_bookPageCache.length <= keep) return;
    final int center = _bookPage;
    final List<int> keys = _bookPageCache.keys.toList()
      ..sort(
        (int a, int b) => (b - center).abs().compareTo((a - center).abs()),
      );
    for (final int k in keys) {
      if (_bookPageCache.length <= keep) break;
      _bookPageCache.remove(k);
    }
  }

  void _onTextScroll() {
    if (!mounted) return;
    setState(() {});
  }

  int _indexForProgress(double t, int count) {
    if (count <= 1) return 0;
    return (t.clamp(0, 1) * (count - 1)).round().clamp(0, count - 1);
  }

  bool get _bookSpreadMode {
    if (_settings.pages == ReadingPages.off) return false;
    final Size vp = MediaQuery.sizeOf(context);
    return effectivePageCount(
          _settings.pages,
          viewportWidth: vp.width,
          viewportHeight: vp.height,
        ) >=
        2;
  }

  /// 0..1 현재 진행도.
  double get _progress {
    switch (_current.kind) {
      case ReadingItemKind.image:
        return _imageItems.length <= 1
            ? 0
            : _imageIndex / (_imageItems.length - 1);
      case ReadingItemKind.video:
        return _videoItems.length <= 1
            ? 0
            : _videoIndex / (_videoItems.length - 1);
      case ReadingItemKind.book:
        final int count = _book?.pageCount ?? 0;
        return count <= 1 ? 0 : _bookPage / (count - 1);
      case ReadingItemKind.text:
        if (!_textScroll.hasClients) return 0;
        final ScrollPosition pos = _textScroll.position;
        if (pos.maxScrollExtent <= 0) return 0;
        return (pos.pixels / pos.maxScrollExtent).clamp(0, 1).toDouble();
    }
  }

  /// 페이지/항목 인덱스 -> 책 페이지 번호(스프레드 보정).
  int _bookPageAt(double t) => _indexForProgress(t, _book?.pageCount ?? 1);

  int _bookViewIndexForPage(int page) {
    final BookDocument? doc = _book;
    if (doc == null || !_bookSpreadMode) return page;
    final List<BookSpread> spreads = bookSpreads(doc.pageCount);
    final int i = spreads.indexWhere(
      (BookSpread s) => s.left == page || s.right == page,
    );
    return i < 0 ? 0 : i;
  }

  /// 미리보기를 연다(슬라이더를 잡으면).
  void _openPreview() {
    if (_previewOpen) return;
    setState(() {
      _previewOpen = true;
      _scrubValue = _progress;
    });
  }

  /// 미리보기를 닫는다(이동하지 않는다).
  void _closePreview() {
    if (!_previewOpen) return;
    setState(() {
      _previewOpen = false;
      _previewAligned = false;
      _scrubbing = false;
    });
  }

  void _startScrub() {
    setState(() {
      _previewOpen = true;
      _scrubbing = true;
      _scrubValue = _progress;
    });
  }

  void _updateScrub(double t) {
    final double v = t.clamp(0, 1).toDouble();
    setState(() {
      _previewOpen = true;
      _scrubbing = true;
      _scrubValue = v;
    });
    _syncPreviewToValue();
  }

  /// 손을 떼도 이동하지 않는다 — 미리보기는 남아 있고, 눌러야 이동한다.
  void _endScrub(double t) {
    setState(() {
      _scrubbing = false;
      _scrubValue = t.clamp(0, 1).toDouble();
    });
  }

  /// 항목/페이지 번호 → 진행도(0~1). [_progress]와 같은 규칙.
  double _progressOfIndex(int index) {
    final int count = switch (_current.kind) {
      ReadingItemKind.book => _book?.pageCount ?? 0,
      ReadingItemKind.image => _imageItems.length,
      ReadingItemKind.video => _videoItems.length,
      ReadingItemKind.text => 0,
    };
    if (count <= 1) return 0;
    return (index / (count - 1)).clamp(0.0, 1.0);
  }

  /// 슬라이더를 움직이면 미리보기 스크롤도 따라간다.
  void _syncPreviewToValue({bool force = false}) {
    if (!_previewScroll.hasClients || _previewExtent <= 0) return;
    final int? target = _scrubTargetIndex(_scrubValue);
    if (target == null) return;
    final double offset = _previewOffsetFor(target);
    if (!force && (offset - _previewScroll.offset).abs() < 0.5) return;
    _previewSyncing = true;
    _previewScroll.jumpTo(
      offset.clamp(0.0, _previewScroll.position.maxScrollExtent).toDouble(),
    );
    _previewSyncing = false;
  }

  /// 미리보기에서 항목 번호가 가운데 오는 스크롤 위치.
  double _previewOffsetFor(int index) =>
      (index - _previewFirst) * _previewExtent;

  /// 가운데에 온 항목 번호(스크롤 위치에서).
  int _previewIndexAtOffset(double offset) {
    if (_previewExtent <= 0) return _previewFirst;
    return (_previewFirst + offset / _previewExtent).round().clamp(
      _previewFirst,
      _previewLast,
    );
  }

  /// 미리보기에서 고른 항목으로 이동하고 미리보기를 닫는다.
  void _jumpToPreviewIndex(int index) {
    _closePreview();
    _jumpToProgress(_progressOfIndex(index));
  }

  /// 미리보기를 좌우로 밀면 가운데 항목이 바뀌고 슬라이더도 따라간다.
  void _onPreviewScroll() {
    if (_previewSyncing || !_previewOpen) return;
    if (!_previewScroll.hasClients) return;
    final ScrollPosition pos = _previewScroll.position;
    if (pos.viewportDimension <= 0 || pos.maxScrollExtent <= 0) return;
    final int index = _previewIndexAtOffset(pos.pixels);
    final int? target = _scrubTargetIndex(_scrubValue);
    if (target == index) return;
    setState(() => _scrubValue = _progressOfIndex(index));
  }

  void _jumpToProgress(double t) {
    final Size vp = MediaQuery.sizeOf(context);
    // 사용자가 직접 이동했으니 시작 위치 자동 맞춤은 멈춘다.
    _startJumpPending = false;
    switch (_current.kind) {
      case ReadingItemKind.image:
        final int idx = _indexForProgress(t, _imageItems.length);
        _imageIndex = idx;
        if (_settings.flow == ReadingFlow.paged) {
          if (_imageController.hasClients) _imageController.jumpToPage(idx);
        } else if (_imageScroll.hasClients) {
          final ScrollPosition pos = _imageScroll.position;
          _imageScroll.jumpTo(
            _offsetForIndex(idx, vp).clamp(0, pos.maxScrollExtent).toDouble(),
          );
        }
        setState(() {});
      case ReadingItemKind.video:
        final int idx = _indexForProgress(t, _videoItems.length);
        _videoIndex = idx;
        if (_videoController.hasClients) _videoController.jumpToPage(idx);
        _startVideo(idx);
      case ReadingItemKind.book:
        final int page = _bookPageAt(t);
        _bookPage = page;
        if (_settings.pages == ReadingPages.off) {
          if (_bookScroll.hasClients) {
            final ScrollPosition pos = _bookScroll.position;
            _bookScroll.jumpTo(
              _offsetForIndex(
                page,
                vp,
              ).clamp(0, pos.maxScrollExtent).toDouble(),
            );
          }
        } else if (_bookController.hasClients) {
          _bookController.jumpToPage(_bookViewIndexForPage(page));
        }
        setState(() {});
      case ReadingItemKind.text:
        if (_textScroll.hasClients) {
          final ScrollPosition pos = _textScroll.position;
          _textScroll.jumpTo(
            (t * pos.maxScrollExtent).clamp(0, pos.maxScrollExtent).toDouble(),
          );
        }
        setState(() {});
    }
  }

  Future<Uint8List?> _thumbFor(
    String key,
    Future<Uint8List?> Function() load,
  ) async {
    if (_thumbCache.containsKey(key)) return _thumbCache[key];
    Uint8List? bytes;
    try {
      bytes = await load();
    } catch (_) {
      bytes = null;
    }
    _thumbCache[key] = bytes;
    while (_thumbCache.length > _thumbCap) {
      _thumbCache.remove(_thumbCache.keys.first);
    }
    return bytes;
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            // 넘김/스크롤 어느 쪽이든 바 여닫기 규칙이 적용되도록 본문 전체에 건다.
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotify,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                // 바는 화면 탭으로만 여닫는다(스크롤/끌기로는 건드리지 않는다).
                onTap: _toggleChrome,
                // 화면 전체를 한 번에 확대한다(항목별이 아님). 두 손가락 확대도 된다.
                child: Listener(
                  onPointerDown: (PointerDownEvent e) {
                    _countPointer(1);
                    _onZoomPointerDown(e);
                  },
                  onPointerMove: _onZoomPointerMove,
                  onPointerUp: (PointerUpEvent e) {
                    _onZoomPointerUp(e);
                    _countPointer(-1);
                  },
                  onPointerCancel: (PointerCancelEvent e) => _countPointer(-1),
                  child: InteractiveViewer(
                    transformationController: _zoomTc,
                    minScale: 1,
                    maxScale: 8,
                    // 1배에서는 넘김/스크롤이 그대로, 확대했을 때만 끌어서 이동.
                    panEnabled: _zoomed,
                    // 삼성 갤러리처럼 이미지 밖으로는 넘어가지 않게 딱 맞춰 자른다.
                    boundaryMargin: EdgeInsets.zero,
                    onInteractionStart: (ScaleStartDetails d) {
                      _edgePull = 0;
                      _lastZoomTx = _zoomTc.value.getTranslation().x;
                    },
                    onInteractionUpdate: _onZoomInteractionUpdate,
                    onInteractionEnd: (ScaleEndDetails d) => _edgePull = 0,
                    child: _buildBody(),
                  ),
                ),
              ),
            ),
          ),
          if (_showChrome && widget.items.isNotEmpty) ...<Widget>[
            Positioned(top: 0, left: 0, right: 0, child: _buildTopOverlay()),
            Positioned(bottom: 0, left: 0, right: 0, child: _buildBottomBar()),
          ],
          // 스크러버 미리보기: 하단바 위쪽에 뜨고, 손을 떼도 남아 있다.
          // 뒤에 가운데 페이지를 크게, 앞에 스트립(밀어서 이동·눌러서 이동).
          // 바깥(뒷배경)을 누르면 닫힌다.
          if (_previewOpen)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: 64 + MediaQuery.paddingOf(context).bottom,
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: GestureDetector(
                      key: const Key('rd_scrub_backdrop'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _closePreview,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                  // 큰 미리보기(가운데 페이지).
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 12,
                    bottom: _previewStripH + 20,
                    child: IgnorePointer(
                      child: Center(
                        child: _buildScrubBig(_scrubTargetIndex(_scrubValue)),
                      ),
                    ),
                  ),
                  // 스트립(하단바 바로 위).
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 8,
                    child: Center(child: _buildScrubPreview()),
                  ),
                ],
              ),
            ),
          // 바가 숨겨졌을 때만: 페이지 현황을 좌상단에 옅게 띄운다.
          if (!_showChrome && widget.items.isNotEmpty)
            Positioned(
              left: 12,
              top: MediaQuery.paddingOf(context).top + 8,
              child: IgnorePointer(child: _PageBadge(text: _pageStatus)),
            ),
        ],
      ),
    );
  }

  /// 지금 보는 위치(예: 12 / 240 · 5%). 텍스트 뷰어는 페이지가 없어 빈 문자열.
  String get _pageStatus {
    final int index;
    final int total;
    switch (_current.kind) {
      case ReadingItemKind.image:
        index = _imageIndex + 1;
        total = _imageItems.length;
      case ReadingItemKind.video:
        index = _videoIndex + 1;
        total = _videoItems.length;
      case ReadingItemKind.book:
        index = _bookPage + 1;
        total = _book?.pageCount ?? 0;
      case ReadingItemKind.text:
        return '';
    }
    if (total <= 0) return '';
    final int percent = (index / total * 100).clamp(0, 100).round();
    return '$index / $total · $percent%';
  }

  Widget _buildBody() {
    if (widget.items.isEmpty) {
      return _errorView(tr('표시할 항목이 없습니다'));
    }
    if (_resolveError != null) return _errorView(_resolveError!);
    if (_resolving) {
      return const Center(child: CircularProgressIndicator());
    }
    switch (_current.kind) {
      case ReadingItemKind.image:
        return _buildImageBody();
      case ReadingItemKind.book:
        return _buildBookBody();
      case ReadingItemKind.text:
        return _buildTextBody();
      case ReadingItemKind.video:
        return _buildVideoBody();
    }
  }

  // image ---------------------------------------------------------------

  Widget _buildImageBody() {
    if (_imageError != null) return _errorView(_imageError!);
    final Size vp = MediaQuery.sizeOf(context);
    final bool vertical = _settings.axis == ReadingAxis.vertical;
    if (_settings.flow == ReadingFlow.paged) {
      return PageView.builder(
        key: const Key('rd_pager'),
        controller: _imageController,
        scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
        physics: _pagerLocked ? const NeverScrollableScrollPhysics() : null,
        itemCount: _imageItems.length,
        onPageChanged: (int i) {
          setState(() => _imageIndex = i);
          _scheduleHistory();
          _prefetchNearby();
        },
        itemBuilder: (BuildContext c, int i) => _pagedItem(
          vp: vp,
          aspect: _aspectForImage(_imageItems[i]),
          content: _imageContent(_imageItems[i], BoxFit.contain),
        ),
      );
    }
    // 스크롤: 항목이 원본 비율대로 이어진다(주 방향은 자르지 않음).
    return _maybeHidden(
      ListView.builder(
        key: const Key('rd_scroller'),
        controller: _imageScroll,
        physics: _pagerLocked ? const NeverScrollableScrollPhysics() : null,
        scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
        // 항목 크기를 미리 알려 주어(비율 기반) 아직 만들지 않은 항목까지
        // 정확한 위치로 바로 이동할 수 있게 한다. 이래야 로딩 중에 화면이
        // 밀리지 않는다.
        itemExtentBuilder: (int i, SliverLayoutDimensions _) =>
            _extentAt(i, vp),
        scrollCacheExtent: const ScrollCacheExtent.viewport(1.0),
        itemCount: _imageItems.length,
        itemBuilder: (BuildContext c, int i) => _scrollItem(
          vp: vp,
          aspect: _aspectForImage(_imageItems[i]),
          content: _imageContent(_imageItems[i], BoxFit.contain),
        ),
      ),
    );
  }

  /// 시작 위치를 잡는 동안에는 내용을 감춘다(보이지 않게 자리를 맞춘다).
  ///
  /// 감쌈은 항상 유지한다(구조가 바뀌면 목록이 새로 붙어 위치가 0이 된다).
  Widget _maybeHidden(Widget child) =>
      Opacity(opacity: _hideUntilPlaced ? 0 : 1, child: child);

  /// 페이지(넘김) 모드 항목: 한 화면 안에 맞춤대로 놓는다.
  ///
  /// 맞춤/커스텀 여백 때문에 내용이 화면보다 커지면 자르지 않고 밀어서 본다.
  Widget _pagedItem({
    required Size vp,
    required double aspect,
    required Widget content,
  }) {
    final Size size = readingContentSize(_settings, vp, aspect);
    final bool overflows =
        size.width > vp.width + 0.5 || size.height > vp.height + 0.5;
    final Widget sized = SizedBox(
      width: size.width,
      height: size.height,
      child: content,
    );
    return Padding(
      padding: EdgeInsets.all(_settings.gap / 2),
      child: overflows
          // 화면보다 큰 내용은 1배에서도 밀어 볼 수 있다(자르지 않음).
          ? InteractiveViewer(
              minScale: 1,
              maxScale: 8,
              constrained: false,
              child: sized,
            )
          : Center(child: sized),
    );
  }

  /// 스크롤 모드 항목: 주 방향은 원본 비율대로, 직각 방향은 맞춤대로.
  ///
  /// 직각 방향이 화면보다 커지는 맞춤(예: 좌우 스크롤 + 상하 늘림에서 아주
  /// 좁은 사진)이면 잘라 내지 않고 화면 밖으로 이어 그린다. 주 방향(스크롤
  /// 방향)은 어떤 맞춤에서도 자르지 않는다.
  Widget _scrollItem({
    required Size vp,
    required double aspect,
    required Widget content,
  }) {
    final Size size = readingContentSize(_settings, vp, aspect);
    final bool vertical = _settings.axis == ReadingAxis.vertical;
    return Padding(
      padding: EdgeInsets.all(_settings.gap / 2),
      // 주 방향 크기는 항목 크기가 정하고(그래야 이어짐이 원본대로다),
      // 직각 방향은 화면이 정한다. 직각 방향으로 더 큰 맞춤(예: 좌우 스크롤 +
      // 상하 늘림에서 아주 좁은 사진)이면 잘라 내지 않고 넘겨 그린다.
      child: SizedBox(
        width: vertical ? null : size.width,
        height: vertical ? size.height : null,
        child: OverflowBox(
          fit: OverflowBoxFit.deferToChild,
          alignment: Alignment.center,
          // 최소 제약을 0으로 풀어야 내용이 제 크기대로 그려진다(넘침 허용).
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: content,
          ),
        ),
      ),
    );
  }

  Widget _imageContent(ReadingItem item, BoxFit fit) {
    if (item.resolvePath == null) {
      return _imageWithAspect(item, FileImage(File(item.path)), fit);
    }
    return FutureBuilder<String?>(
      future: _pathFor(item),
      builder: (BuildContext c, AsyncSnapshot<String?> snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final String? path = snap.data;
        if (path == null || path.isEmpty || !File(path).existsSync()) {
          return const _MissingFile();
        }
        return _imageWithAspect(item, FileImage(File(path)), fit);
      },
    );
  }

  /// 이미지를 그리면서 실제 디코드된 비율을 기억한다.
  ///
  /// 파일 헤더만으로는 알 수 없는 곳(압축 파일 안 페이지, 기기 사진)도
  /// 이 경로로 정확한 비율을 얻는다. 비율을 알아야 항목 크기와 시작 위치가
  /// 원본대로 잡힌다.
  Widget _imageWithAspect(
    ReadingItem item,
    ImageProvider provider,
    BoxFit fit,
  ) {
    return AspectProbe(
      provider: provider,
      onAspect: (double a) => _recordImageAspect(item, a),
      child: Image(
        image: provider,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
            const _BrokenImage(),
      ),
    );
  }

  // book ---------------------------------------------------------------

  Future<Uint8List> _pageFuture(int index) {
    return _bookPageCache.putIfAbsent(index, () {
      // 디스크 캐시(설정한 기간)에 있으면 그걸 먼저 쓴다.
      final String? bookPath = _bookPath;
      if (bookPath == null || bookPath.isEmpty) {
        return _book!.pageBytes(index);
      }
      return ArchiveCache.instance.pageBytesCached(
        bookPath,
        index,
        () => _book!.pageBytes(index),
      );
    });
  }

  /// 항목별 비율(높이/너비). 그려질 때 실제 디코드 값으로 채워진다.
  final Map<int, double> _bookAspects = <int, double>{};

  /// 스크롤 모드 이미지 비율(높이/너비).
  final Map<ReadingItem, double> _imageAspects = <ReadingItem, double>{};

  /// 아직 재지 못한 항목에 쓸 비율 추정값(표본을 재면 갱신된다).
  double _bookAspectEstimate = 1.42;
  double _imageAspectEstimate = 1.4;

  /// 시작 위치를 맞추기 위해 앞쪽 비율을 미리 확보한 대상 위치.
  int? _prefetchTarget;
  bool _bookPrefetchDone = false;
  bool _imagePrefetchDone = false;

  /// 이미지 시작 위치를 맞출 때 거슬러 올라가 비율을 미리 재는 최대 개수.
  ///
  /// 헤더만 읽는 프로브라 항목당 비용이 작다. 여기까지는 정확한 크기로
  /// 시작 위치를 잡고, 그보다 더 뒤면 추정값 + 보정으로 맞춘다.
  static const int _maxPrefetchLookback = 4000;

  /// 항목별 비율 캐시 키(안정적인 id → 경로 → 이름).
  String _aspectKeyOf(ReadingItem item) =>
      item.id ?? (item.path.isNotEmpty ? item.path : item.name);

  double _aspectForImage(ReadingItem item) =>
      _imageAspects[item] ??
      AspectStore.instance.get(_aspectKeyOf(item)) ??
      _imageAspectEstimate;

  double _aspectForBook(int index) =>
      _bookAspects[index] ?? _bookAspectEstimate;

  /// 스크롤 모드에서 시작 항목 위치로 아직 이동하지 않았는지.
  bool _startJumpPending = false;

  /// 이동해야 할 항목 번호(스크롤 위치가 흔들려도 놓치지 않게 잡아 둔다).
  int? _pendingJumpIndex;

  /// 화면 기준이 되는 항목 번호와 그 항목의 시작 위치(px).
  ///
  /// 항목 크기(비율)를 늦게 알게 되어 앞쪽 크기가 바뀌면 스크롤 위치가
  /// 통째로 밀린다. 그때 이 기준 항목을 같은 자리에 다시 붙여 준다.
  int _anchorIndex = 0;
  double _anchorOffset = 0;

  /// 지금 손가락으로 끌고 있는 중인지(끄는 동안에는 자동 보정을 멈춘다).
  bool _dragging = false;

  /// 보정 예약(프레임당 한 번만 계산한다).
  bool _reanchorScheduled = false;

  /// 다시 그리기 예약(프레임당 한 번만).
  bool _relayoutScheduled = false;

  /// 사용자가 직접 스크롤했는지(그 뒤에는 자동 이동을 하지 않는다).
  bool _userScrolled = false;

  /// 디스크 캐시 키로 쓸 책 파일 경로(해석된 경로).
  String? _bookPath;

  /// 스크롤 중인가. 스크롤 중에는 항목 높이(비율)를 바꾸지 않는다.
  ///
  /// 빨리 넘기는 도중에 뒤늦게 온 비율로 앞쪽 크기가 바뀌면 화면이 통째로
  /// 밀려 보인다. 스크롤이 멈춘 뒤 한 번에 반영한다.
  bool _scrollBusy = false;
  final Map<ReadingItem, double> _pendingImageAspects = <ReadingItem, double>{};
  final Map<int, double> _pendingBookAspects = <int, double>{};

  /// 디코드된 비율을 기록한다(이미지 항목).
  void _recordImageAspect(ReadingItem item, double aspect) {
    final double a = aspect.clamp(0.2, 8.0);
    final double? known = _imageAspects[item];
    if (known != null && (known - a).abs() < 0.01) return;
    if (_scrollBusy) {
      _pendingImageAspects[item] = a;
      return;
    }
    _imageAspects[item] = a;
    // 다음에 이 항목을 다시 열 때는 재지 않고 바로 쓴다(진입 시 밀림 방지).
    AspectStore.instance.put(_aspectKeyOf(item), a);
    if (known == null) _imageAspectEstimate = a;
    _scheduleRelayout();
  }

  /// 스크롤이 멈췄을 때 미뤄 둔 비율을 한 번에 반영한다(화면은 앵커로 붙잡는다).
  void _applyPendingAspects() {
    if (_pendingImageAspects.isEmpty && _pendingBookAspects.isEmpty) return;
    for (final MapEntry<ReadingItem, double> e
        in _pendingImageAspects.entries) {
      if (_imageAspects[e.key] == null) _imageAspectEstimate = e.value;
      _imageAspects[e.key] = e.value;
    }
    for (final MapEntry<int, double> e in _pendingBookAspects.entries) {
      if (_bookAspects[e.key] == null) _bookAspectEstimate = e.value;
      _bookAspects[e.key] = e.value;
    }
    _pendingImageAspects.clear();
    _pendingBookAspects.clear();
    _scheduleRelayout();
  }

  /// 디코드된 비율을 기록한다(책 페이지).
  void _recordBookAspect(int index, double aspect) {
    final double a = aspect.clamp(0.2, 8.0);
    final double? known = _bookAspects[index];
    if (known != null && (known - a).abs() < 0.01) return;
    if (_scrollBusy) {
      _pendingBookAspects[index] = a;
      return;
    }
    _bookAspects[index] = a;
    if (known == null) _bookAspectEstimate = a;
    _scheduleRelayout();
  }

  /// 레이아웃 밀림을 피해 다음 프레임에 다시 그리고, 앞쪽 크기가 바뀌었으면
  /// 화면에 보이는 내용이 밀리지 않게 다시 붙인다.
  ///
  /// 측정이 몰려도 프레임당 한 번만 처리한다(화면이 튀지 않게).
  void _scheduleRelayout() {
    _scheduleReanchor();
    if (_relayoutScheduled) return;
    _relayoutScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _relayoutScheduled = false;
      if (!mounted) return;
      setState(() {});
      _jumpToStartIndex();
    });
  }

  /// 이미지 파일의 비율을 헤더만 읽어 미리 확보한다(빠름).
  Future<void> _probeImageAspect(ReadingItem item) async {
    if (_imageAspects.containsKey(item)) return;
    final String? path = await _pathFor(item);
    if (path == null || path.isEmpty) return;
    final ImageSize? size = await ImageSizeProbe.instance.size(path);
    if (!mounted || size == null || size.width <= 0 || size.height <= 0) return;
    _recordImageAspect(item, size.aspect);
  }

  /// 시작 항목 앞쪽 항목들의 비율을 미리 확보한다.
  ///
  /// 이미지는 헤더만 읽어 전부 재고(동시 실행은 프로브가 조절), 책은 여러
  /// 지점에서 몇 장을 표본으로 재어 추정값을 만든다(만화는 보통 같은 크기).
  /// 결과가 도착할 때마다 [_jumpToStartIndex]가 위치를 다시 맞춘다.
  Future<void> _prefetchPrecedingAspects(int target) async {
    if (target <= 0 || _prefetchTarget == target) return;
    _prefetchTarget = target;
    _imagePrefetchDone = false;
    _bookPrefetchDone = false;
    if (_current.kind == ReadingItemKind.book) {
      await _prefetchBookAspects(target);
    } else {
      await _prefetchImageAspects(target);
    }
    if (!mounted) return;
    _scheduleRelayout();
  }

  /// 지연 경로 항목을 미리 풀어 볼 개수 상한(통째로 받아오는 것을 막는다).
  static const int _maxLazyProbes = 24;

  Future<void> _prefetchImageAspects(int target) async {
    final int from = target > _maxPrefetchLookback
        ? target - _maxPrefetchLookback
        : 0;
    final List<Future<void>> jobs = <Future<void>>[];
    // 목표 항목에 가까운 것부터 잰다.
    // 경로가 바로 있는 항목은 전부 재고, 지연 경로(기기 사진/네트워크)는 여기서
    // 풀면 통째로 받아오게 되므로 가까운 몇 개만 본다.
    int lazy = 0;
    for (int i = target - 1; i >= from; i--) {
      final ReadingItem it = _imageItems[i];
      if (it.resolvePath != null) {
        if (lazy >= _maxLazyProbes) continue;
        lazy++;
      }
      jobs.add(_probeImageAspect(it));
    }
    await Future.wait(jobs);
    // 재지 못한 항목(헤더 해석 실패 등)은 추정값으로 두고 더 기다리지 않는다.
    _imagePrefetchDone = true;
  }

  Future<void> _prefetchBookAspects(int target) async {
    final Set<int> samples = <int>{
      0,
      target ~/ 4,
      target ~/ 2,
      (target * 3) ~/ 4,
      target - 1,
    };
    final List<double> found = <double>[];
    for (final int i in samples) {
      if (!mounted) return;
      if (i < 0) continue;
      if (_bookAspects.containsKey(i)) {
        found.add(_bookAspects[i]!);
        continue;
      }
      try {
        final Uint8List bytes = await _pageFuture(i);
        final double? aspect = await imageAspectOfBytes(bytes);
        if (aspect != null) {
          _bookAspects[i] = aspect.clamp(0.2, 8.0);
          found.add(aspect);
        }
      } catch (_) {
        // 못 재면 추정값을 그대로 쓴다.
      }
    }
    if (found.isNotEmpty) {
      found.sort();
      _bookAspectEstimate = found[found.length ~/ 2];
    }
    _bookPrefetchDone = true;
  }

  /// 지금 보는 종류가 '이어지는 스크롤' 방식인지.
  bool get _scrollFlowActive => switch (_current.kind) {
    ReadingItemKind.book => _settings.pages == ReadingPages.off,
    ReadingItemKind.image => _settings.flow == ReadingFlow.scroll,
    // 동영상은 항상 한 장 넘김이라 스크롤 흐름이 아니다.
    ReadingItemKind.video => false,
    ReadingItemKind.text => false,
  };

  /// 지금 보는 종류의 [i]번째 항목 비율.
  double _aspectAt(int i) => switch (_current.kind) {
    ReadingItemKind.book => _aspectForBook(i),
    ReadingItemKind.image when i >= 0 && i < _imageItems.length =>
      _aspectForImage(_imageItems[i]),
    _ => 1.0,
  };

  /// 앞쪽(0..target-1) 비율을 다 알게 됐는지.
  bool _precedingAspectsReady(int target) {
    if (_current.kind == ReadingItemKind.book) return _bookPrefetchDone;
    return _imagePrefetchDone;
  }

  /// 시작 위치를 잡는 동안 내용을 감출지(늦게 온 비율로 밀리는 과정을 가린다).
  bool _hideUntilPlaced = false;
  Timer? _revealTimer;

  /// 스크롤 모드에서도 시작 항목 위치로 이동한다(웹툰처럼 이어 보는 모드).
  ///
  /// 항목 크기는 화면에 그릴 때와 같은 [readingContentSize]로 계산한다.
  /// 비율을 나중에 알게 되면 그때마다 다시 맞춘다(사용자가 스크롤하면 멈춤).
  void _scheduleStartJump([int? index]) {
    _pendingJumpIndex = index ?? _activeIndex;
    _startJumpPending = true;
    _userScrolled = false;
    // 자리를 잡을 때까지는 감추고, 길어져도 0.5초 뒤에는 보여 준다.
    _hideUntilPlaced = true;
    _revealTimer?.cancel();
    _revealTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      if (_startJumpPending) _jumpToStartIndex(attempt: 40);
      if (_hideUntilPlaced) setState(() => _hideUntilPlaced = false);
    });
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _jumpToStartIndex();
    });
  }

  void _jumpToStartIndex({int attempt = 0}) {
    if (!mounted || !_startJumpPending || _userScrolled) return;
    // 페이지 넘김 모드는 컨트롤러가 시작 페이지를 이미 잡고 있다.
    if (!_scrollFlowActive) {
      _startJumpPending = false;
      return;
    }
    // 목록이 새로 붙거나 비율을 재는 동안 스크롤 위치가 흔들려도 처음 잡은
    // 항목을 놓치지 않는다(사용자가 누른/보던 항목).
    final int target = _pendingJumpIndex ?? _activeIndex;
    if (target <= 0) {
      _startJumpPending = false;
      _pendingJumpIndex = null;
      return;
    }
    final ScrollController c = _activeScroll();
    if (!c.hasClients) {
      // 방향/맞춤을 바꾸면 목록이 새로 붙는다. 그때까지 몇 프레임 미뤄 다시
      // 시도한다(이걸 놓치면 화면은 다른 곳, 표시는 다른 항목이 된다).
      if (attempt < 8) {
        WidgetsBinding.instance.addPostFrameCallback((Duration _) {
          if (mounted) _jumpToStartIndex(attempt: attempt + 1);
        });
      }
      return;
    }
    // 앞쪽 항목 비율을 다 알기 전에 추정값으로 자리를 잡으면, 비율이 도착할 때
    // 화면이 밀린다. 준비될 때까지 몇 프레임 미뤄 다시 시도한다.
    unawaited(_prefetchPrecedingAspects(target));
    final Size vp = MediaQuery.sizeOf(context);
    final double offset = _offsetForIndex(target, vp);
    final double max = c.position.maxScrollExtent;
    if (max <= 0) {
      if (attempt < 8) {
        WidgetsBinding.instance.addPostFrameCallback((Duration _) {
          if (mounted) _jumpToStartIndex(attempt: attempt + 1);
        });
      }
      return;
    }
    c.jumpTo(offset.clamp(0.0, max));
    // 기준 항목을 이 자리로 잡는다(이후 보정은 이 항목을 붙잡고 한다).
    _anchorIndex = target;
    _anchorOffset = offset.clamp(0.0, max);
    // 앞쪽 비율을 모두 알 때까지는 계속 맞춘다.
    if (_precedingAspectsReady(target)) {
      _startJumpPending = false;
      _pendingJumpIndex = null;
      if (_hideUntilPlaced) setState(() => _hideUntilPlaced = false);
    }
  }

  /// 스크롤 알림: 사용자 스크롤 여부와 끌기 상태를 갱신하고, 손을 뗐을 때
  /// 지금 보는 항목을 기준으로 다시 붙인다.
  ///
  /// 바(상단 정보/툴바 + 하단 진행도)는 이렇게 여닫는다.
  /// - 좌우 스크롤/넘김: 어느 쪽으로 밀어도 감춘다
  /// - 상하 스크롤: 내려가면 감추고, 되돌리면 보여 준다
  bool _onScrollNotify(ScrollNotification n) {
    if (n is ScrollStartNotification ||
        n is ScrollUpdateNotification ||
        n is ScrollEndNotification) {
      _markScroll();
    }
    if (n is UserScrollNotification) {
      if (n.direction != ScrollDirection.idle) _userScrolled = true;
    } else if (n is ScrollStartNotification) {
      if (n.dragDetails != null) _dragging = true;
      _scrollBusy = true;
    } else if (n is ScrollUpdateNotification) {
      _scrollBusy = true;
    } else if (n is ScrollEndNotification) {
      _dragging = false;
      _scrollBusy = false;
      // 미뤄 둔 비율을 이제 반영한다(그 뒤 앵커로 보던 자리를 붙잡는다).
      _applyPendingAspects();
      _reanchor();
    }
    return false;
  }

  /// 앞쪽 항목 크기가 바뀌어도 화면에 보이는 내용이 밀리지 않게 다시 붙인다.
  ///
  /// 기준 항목([_anchorIndex])의 시작 위치가 얼마나 움직였는지 계산해 그만큼
  /// 스크롤을 같이 옮긴다. 항목 안에서 보던 위치(비율)는 그대로 유지된다.
  void _reanchor() {
    if (!mounted || !_scrollFlowActive || _dragging) return;
    final ScrollController c = _activeScroll();
    if (!c.hasClients) return;
    final Size vp = MediaQuery.sizeOf(context);
    final int count = _activeItemCount();
    if (count <= 0) return;
    // 지금 화면 맨 위에 있는 항목과, 그 항목 안에서 보던 위치(0~1)를 잡는다.
    final (int idx, double start) = _indexAt(c.offset, count, vp, _anchorIndex);
    final double extent = _extentAt(idx, vp);
    final double frac = extent > 0
        ? ((c.offset - start) / extent).clamp(0.0, 1.0)
        : 0.0;
    // 늦게 확정된 항목이 커져도 그 항목을 같은 비율로 붙잡아 화면이 밀리지 않는다.
    final double nowStart = _offsetForIndex(idx, vp);
    final double target = nowStart + frac * extent;
    _anchorIndex = idx;
    _anchorOffset = nowStart;
    if ((target - c.offset).abs() < 0.5) return;
    final double max = c.position.maxScrollExtent;
    if (max <= 0) return;
    c.jumpTo(target.clamp(0.0, max));
  }

  /// 한 프레임에 한 번만 보정한다(측정이 몰려도 화면이 튀지 않게).
  void _scheduleReanchor() {
    if (_reanchorScheduled) return;
    _reanchorScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _reanchorScheduled = false;
      _reanchor();
    });
  }

  /// 시작 항목 위치: id가 있으면 id로, 없으면 넘어온 위치로 정한다.
  int _resolveStartIndex() {
    if (widget.items.isEmpty) return 0;
    final String? id = widget.startId;
    if (id != null && id.isNotEmpty) {
      final int byId = widget.items.indexWhere((ReadingItem it) => it.id == id);
      if (byId >= 0) return byId;
    }
    return widget.start.clamp(0, widget.items.length - 1);
  }

  /// 목록에서 현재 항목이 있는 자리를 찾는다.
  ///
  /// id → 동일 인스턴스 → 경로 → 이름 순서로 **우선순위**를 두고 찾는다.
  /// (이름이 같은 항목이 여럿일 때 첫 항목으로 잘못 잡히지 않게 하기 위함)
  int _indexIn(List<ReadingItem> list) {
    if (list.isEmpty) return -1;
    final String? startId = widget.startId;
    if (startId != null && startId.isNotEmpty) {
      final int byId = list.indexWhere((ReadingItem it) => it.id == startId);
      if (byId >= 0) return byId;
    }
    final int byIdentity = list.indexWhere(
      (ReadingItem it) => identical(it, _current),
    );
    if (byIdentity >= 0) return byIdentity;
    if (_current.path.isNotEmpty) {
      final int byPath = list.indexWhere(
        (ReadingItem it) => it.path == _current.path,
      );
      if (byPath >= 0) return byPath;
    }
    if (_current.name.isNotEmpty) {
      final int byName = list.indexWhere(
        (ReadingItem it) => it.name == _current.name,
      );
      if (byName >= 0) return byName;
    }
    return -1;
  }

  Widget _buildBookBody() {
    if (_bookLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_bookError != null) {
      return _errorView(
        '${tr('책을 열지 못했습니다')}\n${_bookError is FormatException ? (_bookError! as FormatException).message : _bookError}',
        extraAction: _bookNeedsPassword
            ? FilledButton(
                onPressed: _promptBookPassword,
                child: Text(tr('비밀번호 입력')),
              )
            : null,
      );
    }
    final BookDocument? doc = _book;
    if (doc == null) return _errorView(tr('책을 열지 못했습니다'));
    final Size vp = MediaQuery.sizeOf(context);
    final Axis axis = _settings.axis == ReadingAxis.vertical
        ? Axis.vertical
        : Axis.horizontal;

    if (_settings.pages == ReadingPages.off) {
      // 웹툰처럼 이어지는 스크롤: 페이지 비율대로 크기를 잡아 흔들리지 않게 한다.
      return _maybeHidden(
        ListView.builder(
          key: const Key('rd_book_scroller'),
          controller: _bookScroll,
          physics: _pagerLocked ? const NeverScrollableScrollPhysics() : null,
          scrollDirection: axis,
          // 페이지 비율로 크기를 미리 알려 준다(로딩 중 화면 밀림 방지).
          itemExtentBuilder: (int i, SliverLayoutDimensions _) =>
              _extentAt(i, vp),
          scrollCacheExtent: const ScrollCacheExtent.viewport(1.0),
          itemCount: doc.pageCount,
          itemBuilder: (BuildContext c, int i) => _scrollItem(
            vp: vp,
            aspect: _aspectForBook(i),
            content: _bookPageImage(i),
          ),
        ),
      );
    }

    final int eff = effectivePageCount(
      _settings.pages,
      viewportWidth: vp.width,
      viewportHeight: vp.height,
    );
    if (eff >= 2) {
      final List<BookSpread> spreads = bookSpreads(doc.pageCount);
      return PageView.builder(
        key: const Key('rd_book_pager'),
        controller: _bookController,
        physics: _pagerLocked ? const NeverScrollableScrollPhysics() : null,
        scrollDirection: axis,
        itemCount: spreads.length,
        onPageChanged: (int i) {
          setState(() => _bookPage = spreads[i].left ?? 0);
          _scheduleHistory();
          _prefetchNearby();
        },
        itemBuilder: (BuildContext c, int i) => _spread(spreads[i]),
      );
    }
    return PageView.builder(
      key: const Key('rd_book_pager'),
      controller: _bookController,
      scrollDirection: axis,
      itemCount: doc.pageCount,
      onPageChanged: (int i) {
        setState(() => _bookPage = i);
        _scheduleHistory();
        _prefetchNearby();
      },
      itemBuilder: (BuildContext c, int i) => Padding(
        padding: EdgeInsets.all(_settings.gap / 2),
        child: _pagedItem(
          vp: vp,
          aspect: _aspectForBook(i),
          content: _bookPageImage(i),
        ),
      ),
    );
  }

  Widget _spread(BookSpread spread) {
    final int? left = spread.left;
    final int? right = spread.right;
    return Row(
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: EdgeInsets.all(_settings.gap / 2),
            child: left == null
                ? const SizedBox.shrink()
                : _bookPageImage(left),
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.all(_settings.gap / 2),
            child: right == null
                ? const SizedBox.shrink()
                : _bookPageImage(right),
          ),
        ),
      ],
    );
  }

  /// 페이지 하나를 그리고, 실제 디코드된 비율을 기억한다.
  Widget _bookPageImage(int index) {
    return FutureBuilder<Uint8List>(
      future: _pageFuture(index),
      builder: (BuildContext c, AsyncSnapshot<Uint8List> snap) {
        if (snap.hasError) return const _BrokenImage();
        final Uint8List? bytes = snap.data;
        if (bytes == null) return const SizedBox.expand();
        final ImageProvider provider = MemoryImage(bytes);
        return AspectProbe(
          provider: provider,
          onAspect: (double a) => _recordBookAspect(index, a),
          child: Image(
            image: provider,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                const _BrokenImage(),
          ),
        );
      },
    );
  }

  // text ---------------------------------------------------------------

  Widget _buildTextBody() {
    if (_textLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_textError || _text == null) {
      return _errorView('${tr('텍스트를 읽지 못했습니다')}\n$_path');
    }
    return SingleChildScrollView(
      key: const Key('rd_text'),
      controller: _textScroll,
      physics: _pagerLocked ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 48),
      child: Text(
        _text!,
        style: TextStyle(
          color: Colors.white,
          fontSize: 16 * _settings.textScale,
          height: 1.5,
        ),
      ),
    );
  }

  // video ---------------------------------------------------------------

  Widget _buildVideoBody() {
    if (_videoItems.isEmpty) {
      return _errorView(tr('표시할 동영상이 없습니다'));
    }
    return PageView.builder(
      key: const Key('rd_video_pager'),
      controller: _videoController,
      physics: _pagerLocked ? const NeverScrollableScrollPhysics() : null,
      scrollDirection: _settings.axis == ReadingAxis.vertical
          ? Axis.vertical
          : Axis.horizontal,
      itemCount: _videoItems.length,
      onPageChanged: (int i) {
        if (i == _videoIndex) return;
        final bool autoplay = _videoAutoplayAt == i;
        _videoAutoplayAt = null;
        _videoIndex = i;
        _startVideo(i, autoplay: autoplay);
        _scheduleHistory();
      },
      itemBuilder: (BuildContext c, int i) => i == _videoIndex
          ? _buildVideoView()
          : const Center(
              child: Icon(
                Icons.play_circle_outline,
                color: Colors.white38,
                size: 64,
              ),
            ),
    );
  }

  String _fmtVideoTime(Duration d) {
    final int total = d.inSeconds;
    final int h = total ~/ 3600;
    final int m = (total % 3600) ~/ 60;
    final int sec = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
  }

  void _seekVideo(VideoPlayerController controller, int seconds) {
    final Duration total = controller.value.duration;
    final int target = (controller.value.position.inSeconds + seconds)
        .clamp(0, total.inSeconds)
        .toInt();
    unawaited(controller.seekTo(Duration(seconds: target)));
  }

  Widget _videoButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    Color color = Colors.white,
  }) {
    return IconButton(
      iconSize: 30,
      visualDensity: VisualDensity.compact,
      color: color,
      tooltip: tooltip,
      icon: Icon(icon),
      onPressed: onPressed,
    );
  }

  void _toggleVideoControls() {
    setState(() => _videoControlsVisible = !_videoControlsVisible);
    if (_videoControlsVisible) _scheduleVideoHide();
  }

  void _scheduleVideoHide() {
    _videoHideTimer?.cancel();
    _videoHideTimer = null;
    final int seconds = SettingsStore.instance.videoAutoHideSeconds;
    if (seconds <= 0) return; // 자동 숨김 끔
    final VideoPlayerController? controller = _video;
    if (controller == null || !controller.value.isPlaying) return;
    _videoHideTimer = Timer(Duration(seconds: seconds), () {
      if (mounted && _video?.value.isPlaying == true) {
        setState(() => _videoControlsVisible = false);
      }
    });
  }

  void _onVideoDoubleTap() {
    final VideoPlayerController? controller = _video;
    if (controller == null) return;
    final double width = MediaQuery.sizeOf(context).width;
    final double x = _videoDoubleTapX ?? width / 2;
    final int seek = SettingsStore.instance.videoSeekSeconds;
    _seekVideo(controller, x < width / 2 ? -seek : seek);
    setState(() => _videoControlsVisible = true);
    _scheduleVideoHide();
  }

  void _startHoldSpeed() {
    if (!SettingsStore.instance.videoHold2x) return;
    final VideoPlayerController? controller = _video;
    if (controller == null) return;
    _videoHoldSpeed = _videoSpeed;
    setState(() => _videoSpeed = 2.0);
    unawaited(controller.setPlaybackSpeed(2.0));
  }

  void _endHoldSpeed() {
    if (_videoSpeed == _videoHoldSpeed) return;
    final VideoPlayerController? controller = _video;
    if (controller == null) return;
    setState(() => _videoSpeed = _videoHoldSpeed);
    unawaited(controller.setPlaybackSpeed(_videoHoldSpeed));
  }

  /// 지금 영상의 파일 경로(유틸리티/위치 저장 공용).
  String get _videoCurrentPath {
    final String? held = _videoPath;
    if (held != null && held.isNotEmpty) return held;
    final String resolved = _path;
    if (resolved.isNotEmpty) return resolved;
    return _videoItems.isEmpty ? '' : _videoItems[_videoIndex].path;
  }

  /// 잠자기 타이머를 건다(0 = 끔). 만료되면 재생을 멈춘다.
  void _setVideoSleepTimer(int minutes) {
    _videoSleepTimer?.cancel();
    _videoSleepTimer = null;
    final int clamped = minutes.clamp(0, 60);
    setState(() => _videoSleepMinutes = clamped);
    if (clamped <= 0) return;
    _videoSleepTimer = Timer(Duration(minutes: clamped), () {
      if (!mounted) return;
      _videoSleepTimer = null;
      final VideoPlayerController? controller = _video;
      if (controller != null) {
        if (controller.value.isPlaying) unawaited(controller.pause());
        _saveVideoPosition();
      }
      setState(() {
        _videoSleepMinutes = 0;
        _videoControlsVisible = true;
      });
      _snack(tr('잠자기 타이머가 끝나 재생을 멈췄습니다'));
    });
  }

  Future<void> _openVideoExternally() async {
    final String path = _videoCurrentPath;
    bool ok;
    try {
      ok = await ExternalOpen.openWith(path, mimeType: _mimeFor(path));
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (!ok) _snack(tr('연결 프로그램을 실행하지 못했습니다'));
  }

  Future<void> _copyVideoPath() async {
    final String path = _videoCurrentPath;
    if (path.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: path));
    if (!mounted) return;
    _snack(tr('경로를 복사했습니다'));
  }

  Future<void> _shareVideo() async {
    final String path = _videoCurrentPath;
    if (path.isEmpty) return;
    try {
      await SharePlus.instance.share(
        ShareParams(files: <XFile>[XFile(path)]),
      );
    } catch (_) {
      if (mounted) _snack(tr('공유하지 못했습니다'));
    }
  }

  Future<void> _showVideoInfo() async {
    final String path = _videoCurrentPath;
    final VideoPlayerController? controller = _video;
    int bytes = 0;
    try {
      if (path.isNotEmpty) bytes = await File(path).length();
    } catch (_) {
      // 크기를 못 읽어도 나머지 정보는 보여 준다.
    }
    if (!mounted) return;
    final Size size = controller?.value.size ?? Size.zero;
    final Duration duration = controller?.value.duration ?? Duration.zero;
    final String resolution = size.width > 0 && size.height > 0
        ? '${size.width.round()}×${size.height.round()}'
        : tr('알 수 없음');
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(tr('동영상 정보')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _infoLine(ctx, tr('이름'), _videoItems[_videoIndex].name),
              _infoLine(ctx, tr('경로'), path, selectable: true),
              _infoLine(ctx, tr('크기'), _fmtVideoSize(bytes)),
              _infoLine(ctx, tr('해상도'), resolution),
              _infoLine(
                ctx,
                tr('길이'),
                duration.inMilliseconds > 0
                    ? _fmtVideoTime(duration)
                    : tr('알 수 없음'),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('확인')),
          ),
        ],
      ),
    );
  }

  Widget _infoLine(
    BuildContext context,
    String label,
    String value, {
    bool selectable = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          selectable ? SelectableText(value) : Text(value),
        ],
      ),
    );
  }

  static String _fmtVideoSize(int bytes) {
    if (bytes <= 0) return tr('알 수 없음');
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  /// 잠자기 타이머 메뉴(끔/15/30/60분).
  Widget _videoSleepMenu() {
    final bool active = _videoSleepMinutes > 0;
    return PopupMenuButton<int>(
      key: const Key('rd_video_sleep'),
      tooltip: tr('잠자기 타이머'),
      padding: EdgeInsets.zero,
      iconSize: 24,
      color: const Color(0xEE101010),
      icon: Icon(
        Icons.bedtime_outlined,
        color: active ? const Color(0xFFE86F12) : Colors.white,
      ),
      onSelected: _setVideoSleepTimer,
      itemBuilder: (BuildContext ctx) => <PopupMenuEntry<int>>[
        PopupMenuItem<int>(value: 0, child: Text(tr('끔'))),
        PopupMenuItem<int>(value: 15, child: Text('15${tr('분')}')),
        PopupMenuItem<int>(value: 30, child: Text('30${tr('분')}')),
        PopupMenuItem<int>(value: 60, child: Text('60${tr('분')}')),
      ],
    );
  }

  /// 다른 앱 열기/경로 복사/정보/공유.
  Widget _videoMoreMenu() {
    return PopupMenuButton<String>(
      key: const Key('rd_video_more'),
      tooltip: tr('더보기'),
      padding: EdgeInsets.zero,
      iconSize: 26,
      color: const Color(0xEE101010),
      icon: const Icon(Icons.more_vert, color: Colors.white),
      onSelected: (String value) {
        switch (value) {
          case 'open':
            unawaited(_openVideoExternally());
          case 'copy':
            unawaited(_copyVideoPath());
          case 'info':
            unawaited(_showVideoInfo());
          case 'share':
            unawaited(_shareVideo());
        }
      },
      itemBuilder: (BuildContext ctx) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'open',
          child: Text(tr('다른 앱으로 열기')),
        ),
        PopupMenuItem<String>(value: 'copy', child: Text(tr('경로 복사'))),
        PopupMenuItem<String>(value: 'info', child: Text(tr('정보'))),
        PopupMenuItem<String>(value: 'share', child: Text(tr('공유'))),
      ],
    );
  }

  Widget _buildVideoView() {
    if (!_videoReady || _video == null) {
      if (_videoError) {
        return _errorView(
          '${tr('동영상을 재생할 수 없습니다')}\n${_videoItems[_videoIndex].name}',
        );
      }
      return const Center(child: CircularProgressIndicator());
    }
    final VideoPlayerController controller = _video!;
    final Size viewport = MediaQuery.sizeOf(context);
    final double maxVideoHeight = (viewport.height * 0.58).clamp(160.0, 620.0);
    final Widget video = _videoFill
        ? FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: VideoPlayer(controller),
            ),
          )
        : VideoPlayer(controller);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleVideoControls,
              onDoubleTapDown: (TapDownDetails details) =>
                  _videoDoubleTapX = details.localPosition.dx,
              onDoubleTap: _onVideoDoubleTap,
              onLongPressStart: SettingsStore.instance.videoHold2x
                  ? (_) => _startHoldSpeed()
                  : null,
              onLongPressEnd: SettingsStore.instance.videoHold2x
                  ? (_) => _endHoldSpeed()
                  : null,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxVideoHeight),
                child: AspectRatio(
                  aspectRatio: controller.value.aspectRatio > 0
                      ? controller.value.aspectRatio
                      : 16 / 9,
                  child: ClipRect(child: video),
                ),
              ),
            ),
            const SizedBox(height: 6),
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: controller,
              builder: (BuildContext c, VideoPlayerValue value, Widget? _) {
                final Duration total = value.duration;
                final Duration pos = value.position;
                final double maxMs = total.inMilliseconds == 0
                    ? 1
                    : total.inMilliseconds.toDouble();
                final double posMs = pos.inMilliseconds
                    .clamp(0, total.inMilliseconds)
                    .toDouble();
                final bool showControls =
                    _videoControlsVisible || !value.isPlaying;
                return AnimatedOpacity(
                  opacity: showControls ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: IgnorePointer(
                    ignoring: !showControls,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                          ),
                          child: Slider(
                            value: posMs,
                            max: maxMs,
                            onChanged: (double v) => unawaited(
                              controller.seekTo(
                                Duration(milliseconds: v.round()),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Text(
                              _fmtVideoTime(pos),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                                fontFeatures: <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Text(
                              _fmtVideoTime(total),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                                fontFeatures: <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 0,
                          children: <Widget>[
                            _videoButton(
                              icon: Icons.replay_10,
                              tooltip: tr('뒤로 10초'),
                              onPressed: () => _seekVideo(controller, -10),
                            ),
                            _videoButton(
                              icon: value.isPlaying
                                  ? Icons.pause_circle_filled
                                  : Icons.play_circle_filled,
                              tooltip: value.isPlaying ? '일시정지' : '재생',
                              onPressed: () {
                                if (value.isPlaying) {
                                  _videoHideTimer?.cancel();
                                  unawaited(controller.pause());
                                } else {
                                  unawaited(controller.play());
                                  _scheduleVideoHide();
                                }
                              },
                            ),
                            _videoButton(
                              icon: Icons.forward_10,
                              tooltip: tr('앞으로 10초'),
                              onPressed: () => _seekVideo(controller, 10),
                            ),
                            Container(
                              height: 32,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x66101010),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<double>(
                                  value: _videoSpeed,
                                  dropdownColor: const Color(0xEE101010),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                  items:
                                      const <double>[
                                        0.5,
                                        0.75,
                                        1.0,
                                        1.25,
                                        1.5,
                                        2.0,
                                      ].map((double speed) {
                                        return DropdownMenuItem<double>(
                                          value: speed,
                                          child: Text('${speed}x'),
                                        );
                                      }).toList(),
                                  onChanged: (double? speed) {
                                    if (speed == null) return;
                                    setState(() => _videoSpeed = speed);
                                    unawaited(
                                      controller.setPlaybackSpeed(speed),
                                    );
                                  },
                                ),
                              ),
                            ),
                            _videoButton(
                              icon: Icons.repeat,
                              tooltip: tr('반복'),
                              color: _videoLoop
                                  ? const Color(0xFFE86F12)
                                  : Colors.white,
                              onPressed: () {
                                setState(() => _videoLoop = !_videoLoop);
                                unawaited(controller.setLooping(_videoLoop));
                              },
                            ),
                            _videoButton(
                              icon: _videoMuted
                                  ? Icons.volume_off
                                  : Icons.volume_up,
                              tooltip: _videoMuted ? tr('소리 켜기') : tr('음소거'),
                              color: _videoMuted
                                  ? const Color(0xFFE86F12)
                                  : Colors.white,
                              onPressed: () {
                                setState(() => _videoMuted = !_videoMuted);
                                unawaited(
                                  controller.setVolume(_videoMuted ? 0 : 1),
                                );
                              },
                            ),
                            _videoButton(
                              icon: _videoFill
                                  ? Icons.fit_screen
                                  : Icons.aspect_ratio,
                              tooltip: _videoFill ? tr('화면 맞춤') : tr('화면 채우기'),
                              color: _videoFill
                                  ? const Color(0xFFE86F12)
                                  : Colors.white,
                              onPressed: () =>
                                  setState(() => _videoFill = !_videoFill),
                            ),
                            _videoSleepMenu(),
                            _videoMoreMenu(),
                          ],
                        ),
                        if (value.isBuffering)
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                color: Colors.white54,
                                strokeWidth: 2,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // error --------------------------------------------------------------

  Widget _errorView(String message, {Widget? extraAction}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.error_outline, color: Colors.white54, size: 48),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _retry, child: Text(tr('다시 시도'))),
            if (extraAction != null) ...<Widget>[
              const SizedBox(height: 8),
              extraAction,
            ],
          ],
        ),
      ),
    );
  }

  // 상단(정보+툴바) / 하단(진행도) ------------------------------------

  Widget _glass({required Widget child}) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(color: const Color(0x99101010), child: child),
      ),
    );
  }

  Widget _buildTopOverlay() {
    return _glass(
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[_buildInfoPanel(), _buildToolbarRow()],
        ),
      ),
    );
  }

  Widget _buildInfoPanel() {
    return Padding(
      key: const Key('rd_info'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _visibleItem.name,
            key: const Key('rd_info_name'),
            maxLines: 2,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _infoSubtitle(),
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  String get _kindLabel {
    switch (_current.kind) {
      case ReadingItemKind.image:
        return tr('이미지');
      case ReadingItemKind.video:
        return tr('동영상');
      case ReadingItemKind.book:
        return tr('책');
      case ReadingItemKind.text:
        return tr('텍스트');
    }
  }

  String _infoSubtitle() {
    final String pos;
    switch (_current.kind) {
      case ReadingItemKind.image:
        pos = '${_imageIndex + 1} / ${_imageItems.length}';
      case ReadingItemKind.video:
        pos = '${_videoIndex + 1} / ${_videoItems.length}';
      case ReadingItemKind.book:
        final int n = _book?.pageCount ?? 0;
        pos = n == 0 ? '- / -' : '${_bookPage + 1} / $n';
      case ReadingItemKind.text:
        pos = '${(_progress * 100).round()}%';
    }
    final String? size = _fileSizeLabel();
    return size == null ? '$pos · $_kindLabel' : '$pos · $_kindLabel · $size';
  }

  String? _fileSizeLabel() {
    try {
      final File f = File(_path);
      if (!f.existsSync()) return null;
      final int len = f.lengthSync();
      if (len < 1024) return '$len B';
      if (len < 1024 * 1024) return '${(len / 1024).toStringAsFixed(1)} KB';
      return '${(len / (1024 * 1024)).toStringAsFixed(1)} MB';
    } catch (_) {
      return null;
    }
  }

  /// 북마크할 대상 경로. 책은 책 파일, 그 밖의 항목은 담긴 폴더.
  ///
  /// 실제 파일 경로가 확인될 때만 북마크한다(SAF 문서 id·지연 경로는 제외).
  String? get _bookmarkPath {
    final ReadingItem item = _visibleItem;
    if (item.kind == ReadingItemKind.book) {
      return item.path.isEmpty ? null : item.path;
    }
    // SAF 문서 id(content://…)·asset id 처럼 경로가 아닌 값은 제외한다.
    if (item.path.contains('://')) return null;
    final String folder = parentOf(item.path);
    return folder.isEmpty ? null : folder;
  }

  /// 북마크 위치(책은 페이지, 그 밖의 항목은 목록 순번).
  int get _bookmarkIndex {
    final ReadingItem item = _visibleItem;
    if (item.kind == ReadingItemKind.book) return _bookPage;
    final int at = widget.items.indexOf(item);
    return at >= 0 ? at : _itemIndex;
  }

  bool get _bookmarked {
    final String? path = _bookmarkPath;
    return path != null &&
        FavoritesStore.instance.hasBookmark(path, _bookmarkIndex);
  }

  /// 즐겨찾기(북마크) 목록에 보일 이름.
  String _bookmarkName(String container) {
    final ReadingItem item = _visibleItem;
    if (item.kind == ReadingItemKind.book) {
      return tr('{name} {page}페이지')
          .replaceAll('{name}', item.name)
          .replaceAll('{page}', '${_bookPage + 1}');
    }
    return item.name;
  }

  /// 지금 위치를 즐겨찾기(북마크)에 담거나 뺀다.
  void _toggleBookmark() {
    final String? path = _bookmarkPath;
    if (path == null) {
      _snack(tr('이 항목은 북마크할 수 없습니다'));
      return;
    }
    final String id = favoriteBookmarkId(path, _bookmarkIndex);
    final bool on = FavoritesStore.instance.toggleBookmark(
      path: path,
      name: _bookmarkName(path),
      index: _bookmarkIndex,
      location: parentOf(path),
    );
    _groupHintTimer?.cancel();
    setState(() {
      // 추가했을 때만 '그룹으로 옮기기'를 잠깐 보여 준다.
      _pendingGroupBookmark = on ? id : null;
    });
    if (on) {
      _groupHintTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _pendingGroupBookmark = null);
      });
    }
    _snack(on ? tr('북마크에 추가했습니다') : tr('북마크에서 제거했습니다'));
  }

  /// 방금 담은 북마크를 그룹으로 옮긴다(그룹이 없으면 안내).
  Future<void> _moveBookmarkToGroup() async {
    final String? id = _pendingGroupBookmark;
    if (id == null) return;
    final List<FavoriteGroup> groups = FavoritesStore.instance.groups;
    if (groups.isEmpty) {
      _snack(tr('그룹이 없습니다. 즐겨찾기 탭에서 만들 수 있습니다'));
      return;
    }
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => SimpleDialog(
        title: Text(tr('그룹으로 옮기기')),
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
    if (picked == null || !mounted) return;
    FavoritesStore.instance.setEntryGroup(id, picked.isEmpty ? null : picked);
    _groupHintTimer?.cancel();
    setState(() => _pendingGroupBookmark = null);
    _snack(tr('그룹으로 옮겼습니다'));
  }

  Widget _buildToolbarRow() {
    final bool isText = _current.kind == ReadingItemKind.text;
    return SizedBox(
      key: const Key('reading_toolbar'),
      // '그룹으로 옮기기'가 뜨면 그만큼 아래로 늘어난다(북마크 버튼 바로 아래).
      height: _pendingGroupBookmark == null ? 56 : 100,
      child: Listener(
        // 툴바를 만지면 아이콘 아래 이름이 잠깐 나타난다.
        onPointerDown: (_) => _revealToolbarLabels(),
        child: Row(
          children: <Widget>[
            _iconButton(
              key: const Key('rd_back'),
              tooltip: tr('뒤로'),
              icon: Icons.arrow_back,
              label: tr('뒤로'),
              onPressed: _back,
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    _iconButton(
                      key: const Key('rd_axis'),
                      tooltip: _settings.axis == ReadingAxis.horizontal
                          ? tr('읽기방향: 좌우')
                          : tr('읽기방향: 상하'),
                      label: _settings.axis == ReadingAxis.horizontal
                          ? tr('좌우')
                          : tr('상하'),
                      icon: _settings.axis == ReadingAxis.horizontal
                          ? Icons.swap_horiz
                          : Icons.swap_vert,
                      onPressed: () => _apply(
                        _settings.copyWith(
                          axis: _settings.axis == ReadingAxis.horizontal
                              ? ReadingAxis.vertical
                              : ReadingAxis.horizontal,
                        ),
                      ),
                    ),
                    _iconButton(
                      key: const Key('rd_flow'),
                      tooltip: _settings.flow == ReadingFlow.paged
                          ? tr('방식: 넘김')
                          : tr('방식: 스크롤'),
                      label: _settings.flow == ReadingFlow.paged
                          ? tr('넘김')
                          : tr('스크롤'),
                      icon: _settings.flow == ReadingFlow.paged
                          ? Icons.menu_book
                          : Icons.swipe_vertical,
                      onPressed: () => _apply(
                        _settings.copyWith(
                          flow: _settings.flow == ReadingFlow.paged
                              ? ReadingFlow.scroll
                              : ReadingFlow.paged,
                        ),
                      ),
                    ),
                    _pagesButton(),
                    // 즐겨찾기 저장소가 준비된 뒤에만 북마크 버튼을 보여 준다.
                    if (FavoritesStore.isReady)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          _iconButton(
                            key: const Key('rd_bookmark'),
                            tooltip: _bookmarked
                                ? tr('북마크 해제')
                                : tr('이 위치를 북마크'),
                            label: tr('북마크'),
                            active: _bookmarked,
                            icon: _bookmarked
                                ? Icons.bookmark
                                : Icons.bookmark_border,
                            onPressed: _toggleBookmark,
                          ),
                          // 담은 직후에만 북마크 버튼 '바로 아래'에 잠깐 뜬다.
                          if (_pendingGroupBookmark != null)
                            _iconButton(
                              key: const Key('rd_bookmark_group'),
                              tooltip: tr('그룹으로 옮기기'),
                              label: tr('그룹'),
                              icon: Icons.folder_special_outlined,
                              onPressed: _moveBookmarkToGroup,
                            ),
                        ],
                      ),
                    _iconButton(
                      key: const Key('rd_gap'),
                      tooltip: tr('간격'),
                      label: tr('간격'),
                      icon: Icons.space_bar,
                      onPressed: _editGap,
                    ),
                    _iconButton(
                      key: const Key('rd_fit'),
                      tooltip: tr('맞춤: {fit}')
                          .replaceAll('{fit}', _fitLabel(_settings.fit)),
                      label: _fitLabel(_settings.fit),
                      active: _settings.fit != ReadingFit.contain,
                      icon: _fitIcon(_settings.fit),
                      onPressed: _cycleFit,
                    ),
                    if (_settings.fit == ReadingFit.custom)
                      _iconButton(
                        key: const Key('rd_fit_scale'),
                        tooltip: tr('커스텀 여백'),
                        label: '${(_settings.customScale * 100).round()}%',
                        icon: Icons.photo_size_select_large,
                        onPressed: _editCustomScale,
                      ),
                    if (isText) ...<Widget>[
                      _iconButton(
                        key: const Key('rd_text_minus'),
                        tooltip: tr('글자 작게'),
                        label: tr('글자−'),
                        icon: Icons.text_decrease,
                        onPressed: () => _apply(
                          _settings.copyWith(
                            textScale: _settings.textScale - 0.1,
                          ),
                        ),
                      ),
                      _iconButton(
                        key: const Key('rd_text_plus'),
                        tooltip: tr('글자 크게'),
                        label: tr('글자+'),
                        icon: Icons.text_increase,
                        onPressed: () => _apply(
                          _settings.copyWith(
                            textScale: _settings.textScale + 0.1,
                          ),
                        ),
                      ),
                    ],
                    _presetButton(),
                    _saveButton(),
                    _iconButton(
                      key: const Key('rd_open_with'),
                      tooltip: tr('연결프로그램'),
                      label: tr('앱으로'),
                      icon: Icons.open_in_new,
                      onPressed: _openWithSheet,
                    ),
                    _iconButton(
                      key: const Key('rd_shortcut'),
                      tooltip: tr('바로가기'),
                      label: tr('바로가기'),
                      icon: Icons.add_to_home_screen,
                      onPressed: _shortcutDialog,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return _glass(
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                activeTrackColor: const Color(0xFF7FB0FF),
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              ),
              child: Slider(
                key: const Key('rd_scrubber'),
                value: (_scrubbing || _previewOpen ? _scrubValue : _progress)
                    .clamp(0.0, 1.0)
                    .toDouble(),
                onChangeStart: (double _) => _startScrub(),
                onChanged: _updateScrub,
                onChangeEnd: _endScrub,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 스크러버 미리보기(앞쪽 스트립).
  ///
  /// 전체 페이지를 담은 가로 목록이라 밀면 손가락을 그대로 따라온다
  /// (가운데로 튕겨 돌아가지 않는다). 가운데 항목이 대상 페이지다.
  Widget _buildScrubPreview() {
    final int total = _pageCountOfCurrentKind();
    if (total <= 0) return const SizedBox.shrink();
    final double screenW = MediaQuery.sizeOf(context).width;
    // 한 화면에 3장 남짓 보이게 맞춰 화면 밖으로 잘리지 않게 한다.
    final double cardW = ((screenW - 32) / 3.4).clamp(64.0, 120.0);
    final double cardH = cardW * 4 / 3;
    const double gap = 8;
    _previewStripH = cardH + 30;
    _previewFirst = 0;
    _previewLast = total - 1;
    _previewExtent = cardW + gap;
    // 스크롤이 붙은 뒤 한 번만 지금 위치에 맞춘다(그 뒤로는 건드리지 않는다).
    if (!_previewAligned) {
      _previewAligned = true;
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted && _previewOpen) _syncPreviewToValue(force: true);
      });
    }
    final int? target = _scrubTargetIndex(_scrubValue);
    final double stripW = screenW - 24;
    return SizedBox(
      key: const Key('rd_scrub_preview'),
      width: stripW,
      height: cardH + 30,
      child: ListView.builder(
        controller: _previewScroll,
        scrollDirection: Axis.horizontal,
        itemExtent: _previewExtent,
        itemCount: total,
        // 가운데 항목이 정확히 가운데 오도록 양쪽을 같은 만큼 띄운다.
        padding: EdgeInsets.symmetric(
          horizontal: (stripW - _previewExtent) / 2,
        ),
        itemBuilder: (BuildContext c, int i) => _scrubCard(
          index: i,
          current: i == target,
          cardW: cardW,
          cardH: cardH,
        ),
      ),
    );
  }

  /// 미리보기 뒤에 크게 띄우는, 지금 가운데에 있는 페이지.
  Widget _buildScrubBig(int? index) {
    if (index == null) return const SizedBox.shrink();
    final Size screen = MediaQuery.sizeOf(context);
    final double w = math.min(screen.width * 0.72, 420);
    final double h = screen.height * 0.46;
    return Container(
      key: const Key('rd_scrub_big'),
      width: w,
      height: h,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0x33000000),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 24,
            spreadRadius: -6,
          ),
        ],
      ),
      child: _scrubNeighborThumb(index),
    );
  }

  /// 미리보기 한 장(누르면 그 페이지로 이동).
  Widget _scrubCard({
    required int index,
    required bool current,
    required double cardW,
    required double cardH,
  }) {
    return GestureDetector(
      key: ValueKey<String>('rd_scrub_card_$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _jumpToPreviewIndex(index),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: cardW,
              height: cardH,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: current ? const Color(0xFF7FB0FF) : Colors.white24,
                  width: current ? 2 : 1,
                ),
              ),
              child: _scrubNeighborThumb(index),
            ),
            const SizedBox(height: 4),
            Text(
              '${index + 1}',
              style: TextStyle(
                color: Colors.white.withValues(alpha: current ? 0.95 : 0.7),
                fontSize: current ? 13 : 11,
                fontWeight: current ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 좌우 이웃 썸네일(가운데와 같은 규칙으로 읽는다).
  Widget _scrubNeighborThumb(int index) {
    switch (_current.kind) {
      case ReadingItemKind.book:
        final BookDocument? doc = _book;
        if (doc == null || index >= doc.pageCount) return const SizedBox();
        return FutureBuilder<Uint8List?>(
          future: _thumbFor('book:$index', () => doc.pageBytes(index)),
          builder: (BuildContext c, AsyncSnapshot<Uint8List?> snap) =>
              _scrubNeighborImage(snap.data),
        );
      case ReadingItemKind.image:
        if (index >= _imageItems.length) return const SizedBox();
        final ReadingItem item = _imageItems[index];
        return FutureBuilder<String?>(
          future: _pathFor(item),
          builder: (BuildContext c, AsyncSnapshot<String?> snap) {
            final String? path = snap.data;
            if (path == null || path.isEmpty) {
              return const Center(
                child: Icon(Icons.image_outlined, color: Colors.white24),
              );
            }
            return FutureBuilder<Uint8List?>(
              future: _thumbFor('img:$path', () async {
                final File f = File(path);
                return f.existsSync() ? f.readAsBytes() : null;
              }),
              builder: (BuildContext cc, AsyncSnapshot<Uint8List?> s2) =>
                  _scrubNeighborImage(s2.data),
            );
          },
        );
      case ReadingItemKind.video:
        return const Center(
          child: Icon(Icons.play_circle_outline, color: Colors.white38),
        );
      case ReadingItemKind.text:
        return const SizedBox();
    }
  }

  Widget _scrubNeighborImage(Uint8List? bytes) {
    if (bytes == null) {
      return const Center(
        child: Icon(Icons.image_outlined, color: Colors.white24),
      );
    }
    return Image.memory(
      bytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (BuildContext c, Object e, StackTrace? s) => const Center(
        child: Icon(Icons.image_outlined, color: Colors.white24),
      ),
    );
  }

  /// 스크럽 위치가 가리키는 항목/페이지 번호(0부터). 없으면 null.
  int? _scrubTargetIndex(double t) => switch (_current.kind) {
    ReadingItemKind.book =>
      _book == null ? null : _indexForProgress(t, _book!.pageCount),
    ReadingItemKind.image =>
      _imageItems.isEmpty ? null : _indexForProgress(t, _imageItems.length),
    ReadingItemKind.video =>
      _videoItems.isEmpty ? null : _indexForProgress(t, _videoItems.length),
    ReadingItemKind.text => null,
  };

  /// 미리보기 가운데에 띄울 이름.
  String _scrubNameAt(int index) => switch (_current.kind) {
    ReadingItemKind.book => _current.name,
    ReadingItemKind.image =>
      index < _imageItems.length ? _imageItems[index].name : _current.name,
    ReadingItemKind.video =>
      index < _videoItems.length ? _videoItems[index].name : _current.name,
    ReadingItemKind.text => _current.name,
  };

  /// 툴바 버튼. 툴바를 만진 직후에는 아이콘 아래에 이름이 잠깐 보인다.
  Widget _iconButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    String? label,
    bool active = false,
  }) {
    final Color color = active ? const Color(0xFF7FB0FF) : Colors.white;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: key,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, color: color, size: 22),
              if (_toolbarLabels && label != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    label,
                    style: TextStyle(color: color, fontSize: 9),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 툴바를 만지면 아이콘 이름을 잠깐 보여준다.
  void _revealToolbarLabels() {
    _labelTimer?.cancel();
    if (!_toolbarLabels) setState(() => _toolbarLabels = true);
    _labelTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _toolbarLabels = false);
    });
  }

  /// 팝업 버튼 아이콘. 툴바를 만지면 아이콘 아래 이름도 함께 보여 준다.
  Widget _menuIcon(IconData icon, String label) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Icon(icon, color: Colors.white, size: 22),
      if (_toolbarLabels)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 9),
          ),
        ),
    ],
  );

  Widget _pagesButton() {
    return PopupMenuButton<ReadingPages>(
      key: const Key('rd_pages'),
      tooltip: tr('페이지'),
      color: const Color(0xFF1E1E1E),
      icon: _menuIcon(Icons.grid_view, tr('페이지')),
      onSelected: (ReadingPages p) => _apply(_settings.copyWith(pages: p)),
      itemBuilder: (BuildContext c) => <PopupMenuEntry<ReadingPages>>[
        PopupMenuItem<ReadingPages>(
          value: ReadingPages.off,
          child: Text(tr('끄기')),
        ),
        PopupMenuItem<ReadingPages>(
          value: ReadingPages.one,
          child: Text(tr('1페이지')),
        ),
        PopupMenuItem<ReadingPages>(
          value: ReadingPages.two,
          child: Text(tr('2페이지')),
        ),
        PopupMenuItem<ReadingPages>(
          value: ReadingPages.auto,
          child: Text(tr('자동')),
        ),
      ],
    );
  }

  Widget _presetButton() {
    final List<ReadingPreset> presets = ReadingSettingsStore.instance.presets;
    return PopupMenuButton<String>(
      key: const Key('rd_preset'),
      tooltip: tr('프리셋'),
      color: const Color(0xFF1E1E1E),
      icon: _menuIcon(Icons.bookmarks_outlined, tr('프리셋')),
      onSelected: (String value) {
        if (value == '__save__') {
          _savePresetDialog();
          return;
        }
        if (value == '__delete__') {
          _deletePresetDialog();
          return;
        }
        for (final ReadingPreset p in presets) {
          if (p.name == value) {
            _apply(p.settings);
            return;
          }
        }
      },
      itemBuilder: (BuildContext c) => <PopupMenuEntry<String>>[
        for (final ReadingPreset p in presets)
          PopupMenuItem<String>(value: p.name, child: Text(p.name)),
        const PopupMenuDivider(),
        PopupMenuItem<String>(value: '__save__', child: Text(tr('이름 붙여 저장…'))),
        PopupMenuItem<String>(value: '__delete__', child: Text(tr('프리셋 삭제…'))),
      ],
    );
  }

  Widget _saveButton() {
    return PopupMenuButton<String>(
      key: const Key('rd_save'),
      tooltip: tr('설정 저장'),
      color: const Color(0xFF1E1E1E),
      icon: _menuIcon(Icons.save_alt, tr('설정 저장')),
      onSelected: (String value) => _saveTo(value == 'global'),
      itemBuilder: (BuildContext c) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'global', child: Text(tr('전역 설정으로'))),
        PopupMenuItem<String>(value: 'content', child: Text(tr('이 콘텐츠에만'))),
      ],
    );
  }
}

/// 이미지가 실제로 디코드된 뒤 그 비율(높이/너비)을 한 번 알려 준다.
///
/// 파일 헤더만으로는 알 수 없는 곳(압축 파일 안 페이지, 기기 사진)도
/// 이 위젯을 거치면 정확한 비율을 얻는다. 항목 크기와 시작 위치 계산에 쓴다.
class AspectProbe extends StatefulWidget {
  final ImageProvider provider;
  final ValueChanged<double> onAspect;
  final Widget child;

  const AspectProbe({
    super.key,
    required this.provider,
    required this.onAspect,
    required this.child,
  });

  @override
  State<AspectProbe> createState() => _AspectProbeState();
}

class _AspectProbeState extends State<AspectProbe> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  double? _reported;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(AspectProbe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) _resolve();
  }

  void _resolve() {
    final ImageStream stream = widget.provider.resolve(
      createLocalImageConfiguration(context),
    );
    if (_stream?.key == stream.key) return;
    _detach();
    _listener = ImageStreamListener(
      _onImage,
      onError: (Object _, StackTrace? _) {},
    );
    _stream = stream..addListener(_listener!);
  }

  void _detach() {
    final ImageStreamListener? listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _listener = null;
    _stream = null;
  }

  void _onImage(ImageInfo info, bool sync) {
    final int w = info.image.width;
    final int h = info.image.height;
    if (w <= 0 || h <= 0) return;
    final double a = h / w;
    if (_reported != null && (_reported! - a).abs() < 0.005) return;
    _reported = a;
    widget.onAspect(a);
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 좌상단에 옅게 띄우는 페이지 현황(읽기를 방해하지 않게).
class _PageBadge extends StatelessWidget {
  final String text;

  const _PageBadge({required this.text});

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Text(
      text,
      style: const TextStyle(
        // 사진 위에서도 읽히도록 옅은 흰색 + 옅은 그림자.
        color: Colors.white38,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        shadows: <Shadow>[Shadow(color: Colors.black45, blurRadius: 4)],
      ),
    );
  }
}

class _BrokenImage extends StatelessWidget {
  const _BrokenImage();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Icon(Icons.broken_image_outlined, color: Colors.white38, size: 48),
    );
  }
}

/// 지연 경로 이미지의 파일을 찾지 못했을 때 표시.
class _MissingFile extends StatelessWidget {
  const _MissingFile();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          tr('파일을 찾을 수 없습니다'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70),
        ),
      ),
    );
  }
}

/// 설정을 바꾸기 전에 잡아 두는 읽던 위치.
class _ReadingPos {
  /// 페이지 모드에서의 페이지 번호(또는 항목 번호).
  final int index;

  /// 스크롤 모드에서의 전체 진행 비율(0..1).
  final double fraction;

  const _ReadingPos({required this.index, required this.fraction});
}

/// 맞춤 방식에 따라 콘텐츠가 차지할 크기를 계산한다.
///
/// [aspect]는 높이/너비, [vp]는 화면(또는 페이지) 크기.
///
/// 규칙: **스크롤 방향(주 방향)은 절대 자르지 않는다.** 맞춤과 커스텀 여백은
/// 주 방향과 직각인 쪽만 다룬다. 그래서 옆으로 긴 사진은 좌우 스크롤에서
/// 화면 밖으로 이어지고(파노라마), 위아래로 긴 사진은 상하 스크롤에서
/// 이어진다.
Size readingContentSize(ReadingSettings s, Size vp, double aspect) {
  final double a = aspect.isFinite && aspect > 0.01 ? aspect : 1.0;
  // 담기: 화면 안에 전부 들어가는 배율(자르지 않음).
  final double contain = math.min(vp.width, vp.height / a);
  // 직각 방향을 꽉 채우는 배율(좌우 스크롤이면 상하, 상하 스크롤이면 좌우).
  final double fillPerp = s.axis == ReadingAxis.vertical
      ? vp.width
      : vp.height / a;
  final double scale = switch (s.fit) {
    ReadingFit.contain => contain,
    ReadingFit.fitWidth => vp.width,
    ReadingFit.fitHeight => vp.height / a,
    // 커스텀: 담기에서 직각 여백을 (1 - 비율)만큼 없앤다.
    ReadingFit.custom =>
      contain + (1 - s.customScale.clamp(0.0, 1.0)) * (fillPerp - contain),
  };
  return Size(scale, scale * a);
}

/// 맞춤 방식 이름(툴바 라벨/툴팁).
String _fitLabel(ReadingFit fit) => switch (fit) {
  ReadingFit.contain => tr('담기'),
  ReadingFit.fitWidth => tr('좌우'),
  ReadingFit.fitHeight => tr('상하'),
  ReadingFit.custom => tr('커스텀'),
};

/// 맞춤 방식 아이콘.
IconData _fitIcon(ReadingFit fit) => switch (fit) {
  ReadingFit.contain => Icons.fit_screen,
  ReadingFit.fitWidth => Icons.swap_horiz,
  ReadingFit.fitHeight => Icons.swap_vert,
  ReadingFit.custom => Icons.photo_size_select_large,
};
