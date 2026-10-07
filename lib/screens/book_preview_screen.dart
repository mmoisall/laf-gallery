import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../data/archive_cache.dart';
import '../data/book_document.dart';
import '../data/external_open.dart';
import '../data/file_kinds.dart';
import '../data/favorites_store.dart';
import '../data/history_store.dart';
import '../data/settings_store.dart';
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
        pageBuilder: (BuildContext context, Animation<double> a,
                Animation<double> b) =>
            BookPreviewScreen(path: path, name: name),
        transitionsBuilder: (BuildContext context, Animation<double> a,
                Animation<double> b, Widget child) =>
            FadeTransition(opacity: a, child: child),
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

  const BookPreviewScreen({
    super.key,
    required this.path,
    required this.name,
  });

  @override
  State<BookPreviewScreen> createState() => BookPreviewScreenState();
}

class BookPreviewScreenState extends State<BookPreviewScreen> {
  BookDocument? _doc;
  int _pageCount = 0;
  bool _loading = true;
  Object? _error;

  /// 문서 세대. 다시 시도 때마다 올려 이전 로딩 결과를 버린다.
  int _generation = 0;

  /// 삽입 순서 = 최근 사용 순(LRU).
  final LinkedHashMap<int, Uint8List> _cache =
      LinkedHashMap<int, Uint8List>();

  /// 큐에 있거나 로딩 중인 페이지 번호.
  final Set<int> _pending = <int>{};

  /// 로딩에 실패한 페이지 번호(무한 재시도 방지).
  final Set<int> _failed = <int>{};

  final Queue<int> _queue = Queue<int>();
  int _active = 0;

  /// 현재 연 문서(테스트/연결용). dispose 후에는 null.
  @visibleForTesting
  BookDocument? get document => _doc;

  @override
  void initState() {
    super.initState();
    _openDocument();
  }

  @override
  void dispose() {
    final BookDocument? doc = _doc;
    _doc = null;
    if (doc != null) unawaited(doc.dispose());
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
  int get _lastPage =>
      HistoryStore.instance.byId(widget.path)?.lastPage ?? 0;

  /// 즐겨찾기(바로가기) 등록을 켜고 끈다.
  void _toggleFavorite() {
    final bool on = FavoritesStore.instance.toggleShortcut(
      path: widget.path,
      name: widget.name,
      isFolder: false,
      location: _folder,
    );
    setState(() {});
    _say(on ? '즐겨찾기에 추가했습니다.' : '즐겨찾기에서 제거했습니다.');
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
      _say('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다');
      return;
    }
    bool ok = false;
    try {
      ok = await ExternalOpen.pinShortcut(
        filePath: widget.path,
        label: widget.name,
        target: 'laf',
        mimeType: mimeTypeForName(widget.name),
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    _say(ok ? '홈 화면에 바로가기를 추가했습니다' : '바로가기를 추가하지 못했습니다');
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
                    color: Colors.black.withValues(alpha: 0.72),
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
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
                      child: Column(
                        children: <Widget>[
                          _cover(),
                          const SizedBox(height: 14),
                          _nextStrip(),
                        ],
                      ),
                    ),
                  ),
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
          tooltip: '닫기',
          onPressed: _close,
        ),
        Expanded(
          child: Text(
            widget.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 12),
      ],
    );
  }

  /// 가운데 큰 표지(1페이지).
  Widget _cover() {
    final Size screen = MediaQuery.sizeOf(context);
    final double width = math.min(
      screen.width * 0.72,
      screen.height * 0.46 * (2 / 3),
    );
    final Widget inner = _coverContent();
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 30,
                spreadRadius: -6,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: inner,
          ),
        ),
      ),
    );
  }

  Widget _coverContent() {
    if (_loading) {
      return _box(child: const CircularProgressIndicator());
    }
    if (_error != null) {
      return _box(
        child: const Icon(
          Icons.menu_book_rounded,
          size: 64,
          color: Colors.white54,
        ),
        message: '책을 열 수 없습니다.',
      );
    }
    final Uint8List? bytes = _getCache(0);
    if (bytes == null) {
      _requestThumb(0);
      if (_failed.contains(0)) {
        return _box(
          child: const Icon(
            Icons.broken_image_outlined,
            size: 64,
            color: Colors.white54,
          ),
          message: '표지를 표시할 수 없습니다.',
        );
      }
      return _box(child: const CircularProgressIndicator());
    }
    return Image.memory(
      bytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          _box(
        child: const Icon(
          Icons.broken_image_outlined,
          size: 64,
          color: Colors.white54,
        ),
        message: '표지를 표시할 수 없습니다.',
      ),
    );
  }

  Widget _box({required Widget child, String? message}) {
    return Container(
      color: Colors.black.withValues(alpha: 0.35),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          child,
          if (message != null) ...<Widget>[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 다음 페이지 N장(N = 설정값) 미리보기.
  Widget _nextStrip() {
    if (_loading || _error != null || _pageCount <= 1) {
      return const SizedBox.shrink();
    }
    final int count = SettingsStore.instance.bookPreviewCount.clamp(1, 8);
    final List<int> indices = <int>[
      for (int i = 1; i <= count && i < _pageCount; i++) i,
    ];
    if (indices.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: indices.length,
        separatorBuilder: (BuildContext context, int _) =>
            const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final int index = indices[i];
          return Tooltip(
            message: '${index + 1}페이지',
            child: GestureDetector(
              onTap: () => _openReading(index),
              child: SizedBox(
                width: 72,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _nextThumb(index),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _nextThumb(int index) {
    final Uint8List? bytes = _getCache(index);
    if (bytes == null) {
      _requestThumb(index);
      return Center(
        child: _failed.contains(index)
            ? const Icon(Icons.broken_image_outlined,
                size: 20, color: Colors.white54)
            : Text(
                '${index + 1}',
                style: const TextStyle(color: Colors.white54, fontSize: 13),
              ),
      );
    }
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          const Center(
        child: Icon(Icons.broken_image_outlined,
            size: 20, color: Colors.white54),
      ),
    );
  }

  // --- 버튼 ---------------------------------------------------------------

  Widget _actions() {
    final HistoryEntry? entry = HistoryStore.instance.byId(widget.path);
    final int last = entry?.lastPage ?? 0;
    final bool hasHistory = last > 0;
    final int total =
        (entry?.pageCount ?? 0) > 0 ? entry!.pageCount : _pageCount;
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
                  ? '$last / $total · ${(last / total * 100).round()}%'
                  : '$last페이지',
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
                    '처음부터',
                    Icons.replay,
                    outlined: true,
                    onPressed: () => _openReading(0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _button(
                    '이어보기',
                    Icons.play_arrow_rounded,
                    onPressed: () => _openReading(last - 1),
                  ),
                ),
              ],
            ),
          ] else
            _button(
              '처음부터',
              Icons.play_arrow_rounded,
              onPressed: () => _openReading(0),
            ),
          const SizedBox(height: 8),
          _button(
            '갤러리모드로 열기',
            Icons.grid_view_rounded,
            outlined: true,
            onPressed: _openGallery,
          ),
          const SizedBox(height: 8),
          _button(
            '다른앱에서 열기',
            Icons.open_in_new_rounded,
            outlined: true,
            onPressed: () => openWithExternal(
              context,
              widget.path,
              widget.name,
            ),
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
