import 'dart:typed_data';
import 'dart:async';
import 'dart:ui' as ui;

/// 이미지 바이트의 비율(높이/너비)을 헤더만 해석해 알아낸다.
///
/// 압축 파일 안 페이지처럼 파일 경로가 없는 이미지에 쓴다. 실패하면 null.
Future<double?> imageAspectOfBytes(Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final int w = descriptor.width;
    final int h = descriptor.height;
    if (w <= 0 || h <= 0) return null;
    return h / w;
  } catch (_) {
    return null;
  } finally {
    descriptor?.dispose();
    buffer?.dispose();
  }
}

/// 이미지의 픽셀 크기(가로 x 세로)와 종횡비.
class ImageSize {
  final int width;
  final int height;

  const ImageSize(this.width, this.height);

  /// 세로/가로 비율. 높이가 0인 비정상 값은 1.0으로 본다.
  double get aspect => height == 0 ? 1.0 : height / width;
}

/// 이미지 파일의 크기를 헤더만 읽어 알아내는 프로세스 전역 프로브.
///
/// 갤러리 모드에서 수천 개 항목을 스크롤해도 부하가 튀지 않도록:
/// - [size]는 이미 알거나 실패한 항목이면 즉시 끝난다.
/// - 모르면 `dart:ui`의 [ui.ImmutableBuffer.fromFilePath] +
///   [ui.ImageDescriptor.encoded]로 헤더만 해석한다(전체 디코드 금지).
/// - 결과(실패 포함)를 `path + sizeBytes + mtimeMs` 키로 메모리에 캐시한다.
///   실패는 `null`로 캐시해 같은 파일을 반복해서 IO하지 않는다.
/// - [maxConcurrent](기본 4)만큼만 동시에 실행하고 나머지는 큐에서 기다린다.
///   대기 중인 같은 키 요청은 Future 하나를 공유한다.
///
/// 모든 예외는 흡수되어 `null`이 된다(없는 파일/이미지 아님/권한 없음 등).
class ImageSizeProbe {
  ImageSizeProbe._();

  static final ImageSizeProbe instance = ImageSizeProbe._();

  /// 캐시 키 -> 크기. 값이 `null`이면 "알아내기 실패"를 뜻한다(음성 캐시).
  final Map<String, ImageSize?> _cache = <String, ImageSize?>{};

  /// 진행 중(실행+대기)인 키 -> 공유할 Future.
  final Map<String, Future<ImageSize?>> _inflight = <String, Future<ImageSize?>>{};

  /// 아직 슬롯을 받지 못한 요청들.
  final List<_PendingProbe> _queue = <_PendingProbe>[];

  int _running = 0;
  int _maxConcurrent = 4;

  /// 동시에 진행 중인(디스크/디코더를 점유한) 요청 수.
  int get inFlight => _running;

  /// 동시 실행 상한(기본 4).
  int get maxConcurrent => _maxConcurrent;

  /// 테스트용 상한 변경. 이미 실행 중인 요청은 건드리지 않는다.
  set maxConcurrent(int v) {
    final int clamped = v < 1 ? 1 : v;
    if (clamped == _maxConcurrent) return;
    _maxConcurrent = clamped;
    _pump();
  }

  /// 캐시를 비운다. 진행 중인 요청의 결과는 이후 다시 채워진다.
  void clear() {
    _cache.clear();
  }

  /// 캐시 키(호출자가 우선순위를 지정할 때 쓴다).
  String keyOf(String path, {int? sizeBytes, int? mtimeMs}) =>
      _key(path, sizeBytes, mtimeMs);

  /// 기다리는 요청 중 [keys]를 맨 앞으로 당긴다(화면에 보이는 항목 우선).
  ///
  /// 순서는 [keys] 순서를 유지한다(위에서 아래로 그리는 순서와 맞춘다).
  void prioritizeKeys(Iterable<String> keys) {
    if (_queue.isEmpty) return;
    final List<String> want = <String>[
      for (final String k in keys)
        if (k.isNotEmpty) k,
    ];
    if (want.isEmpty) return;
    final Set<String> wanted = want.toSet();
    final List<_PendingProbe> front = <_PendingProbe>[
      for (final String k in want)
        for (final _PendingProbe q in _queue)
          if (q.key == k) q,
    ];
    if (front.isEmpty) return;
    _queue.removeWhere((_PendingProbe q) => wanted.contains(q.key));
    _queue.insertAll(0, front);
  }

  /// 캐시에 있는 값만 즉시 돌려준다(디스크/네트워크 접근 없음).
  ImageSize? cached(String path, {int? sizeBytes, int? mtimeMs}) {
    return _cache[_key(path, sizeBytes, mtimeMs)];
  }

  /// [path]의 이미지 크기. 이미 알거나 실패한 경우 즉시 끝난다.
  ///
  /// [sizeBytes]/[mtimeMs]를 주면 캐시 키에 포함해, 파일이 바뀌면 새로 읽는다.
  /// 알 수 없으면 `null`을 돌려주며 예외를 던지지 않는다.
  Future<ImageSize?> size(String path, {int? sizeBytes, int? mtimeMs}) {
    final String key = _key(path, sizeBytes, mtimeMs);
    if (_cache.containsKey(key)) {
      return Future<ImageSize?>.value(_cache[key]);
    }
    final Future<ImageSize?>? shared = _inflight[key];
    if (shared != null) return shared;

    final Completer<ImageSize?> completer = Completer<ImageSize?>();
    _inflight[key] = completer.future;
    _queue.add(_PendingProbe(key, path, completer));
    _pump();
    return completer.future;
  }

  /// 빈 슬롯이 있는 만큼 큐에서 꺼내 실행한다.
  void _pump() {
    while (_running < _maxConcurrent && _queue.isNotEmpty) {
      final _PendingProbe pending = _queue.removeAt(0);
      _running++;
      unawaited(_run(pending));
    }
  }

  Future<void> _run(_PendingProbe pending) async {
    ImageSize? result;
    try {
      result = await _probe(pending.path);
    } catch (_) {
      // _probe가 이미 흡수하지만, 방어적으로 한 번 더 막는다.
      result = null;
    }
    _cache[pending.key] = result;
    _inflight.remove(pending.key);
    if (!pending.completer.isCompleted) pending.completer.complete(result);
    _running--;
    _pump();
  }

  /// 헤더만 해석해 크기를 얻는다. 실패하면 `null`. 절대 던지지 않는다.
  static Future<ImageSize?> _probe(String path) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(path);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final int width = descriptor.width;
      final int height = descriptor.height;
      if (width <= 0 || height <= 0) return null;
      return ImageSize(width, height);
    } catch (_) {
      return null;
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  static String _key(String path, int? sizeBytes, int? mtimeMs) {
    return '$path\u0000${sizeBytes ?? ''}\u0000${mtimeMs ?? ''}';
  }
}

class _PendingProbe {
  _PendingProbe(this.key, this.path, this.completer);

  final String key;
  final String path;
  final Completer<ImageSize?> completer;
}
