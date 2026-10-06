import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/book_document.dart';
import '../widgets/tab_stack.dart';
import 'reading_mode_screen.dart';

/// 썸네일 동시 로딩 수 상한(메모리 폭주 방지).
const int _kMaxConcurrentLoads = 4;

/// 디코드된 썸네일 캐시 상한(장). 넘으면 가장 오래된 것부터 버린다.
const int _kThumbCacheCap = 24;

/// 책파일의 페이지들을 그리드로 보여준다(즐겨찾는 페이지를 골라 바로 열기).
class BookGalleryScreen extends StatefulWidget {
  final String path;
  final String name;

  const BookGalleryScreen({super.key, required this.path, required this.name});

  @override
  BookGalleryScreenState createState() => BookGalleryScreenState();
}

class BookGalleryScreenState extends State<BookGalleryScreen> {
  BookDocument? _doc;
  int _pageCount = 0;
  bool _loading = true;
  Object? _error;

  /// 문서 세대. 다시 시도 때마다 올려 이전 로딩 결과를 버린다.
  int _generation = 0;

  /// 삽입 순서 = 최근 사용 순(LRU). 마지막이 가장 최근.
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
      final Uint8List bytes = await doc.pageBytes(index);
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
    final Widget screen = ReadingModeScreen(
      items: <ReadingItem>[ReadingItem.book(widget.name, widget.path)],
      start: index,
      title: widget.name,
    );
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      stack.push(screen);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => screen),
      );
    }
  }

  void _back() {
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      stack.pop();
    } else {
      Navigator.maybePop(context);
    }
  }

  // --- 빌드 ---------------------------------------------------------------

  String get _subtitle {
    if (_error != null) return '열 수 없음';
    if (_loading) return '여는 중…';
    return '$_pageCount페이지';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: '뒤로',
          onPressed: _back,
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.name,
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
      ),
      body: _body(),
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
      return const Center(child: Text('페이지가 없습니다'));
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        const double pad = 3;
        const double gap = 3;
        final int cols = ((c.maxWidth - pad * 2) / 120).floor().clamp(2, 8);
        final double extent =
            ((c.maxWidth - pad * 2 - gap * (cols - 1)) / cols).clamp(1, 4096);
        return GridView.builder(
          padding: const EdgeInsets.all(pad),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
          ),
          itemCount: _pageCount,
          itemBuilder: (BuildContext context, int index) =>
              _tile(index, extent),
        );
      },
    );
  }

  Widget _tile(int index, double extent) {
    final Uint8List? bytes = _getCache(index);
    if (bytes == null) _requestThumb(index);
    final Widget content;
    if (bytes != null) {
      final double dpr = MediaQuery.of(context).devicePixelRatio;
      content = Image.memory(
        bytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: (extent * dpr).round().clamp(1, 4096),
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
            _placeholder(index, failed: true),
      );
    } else {
      content = _placeholder(index, failed: _failed.contains(index));
    }
    return InkWell(
      key: ValueKey<String>('book_page_$index'),
      onTap: () => _openPage(index),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: content,
      ),
    );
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
            const Text('책을 열 수 없습니다', style: TextStyle(fontSize: 16)),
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
            FilledButton(
              onPressed: _retry,
              child: const Text('다시 시도'),
            ),
          ],
        ),
      ),
    );
  }
}
