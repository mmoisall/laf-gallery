import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'thumb_disk_cache.dart';

/// 원본을 작은 썸네일 파일로 줄여 캐시한다.
///
/// 네트워크·SAF처럼 파일을 통째로 받아야 하는 곳에서, 다시 볼 때는 작은
/// 파일만 읽도록 해 표시 속도와 저장 용량을 함께 줄인다.
class ThumbDownscale {
  ThumbDownscale._();

  static final ThumbDownscale instance = ThumbDownscale._();

  /// 동시에 줄이는 작업 수(디코드+인코드는 메모리를 많이 쓴다).
  static const int maxConcurrent = 2;

  int _running = 0;
  final List<Completer<void>> _waiters = <Completer<void>>[];

  /// 지금 줄이는 중인 작업 수(테스트/진단용).
  int get inFlight => _running;

  Future<T> _withSlot<T>(Future<T> Function() task) async {
    if (_running >= maxConcurrent) {
      final Completer<void> waiter = Completer<void>();
      _waiters.add(waiter);
      await waiter.future;
    } else {
      _running++;
    }
    try {
      return await task();
    } finally {
      if (_waiters.isNotEmpty) {
        _waiters.removeAt(0).complete();
      } else {
        _running--;
      }
    }
  }

  /// 캐시 키(원본 id + 크기 + 수정시각 + 목표 크기).
  static String keyOf(
    String id, {
    int? sizeBytes,
    int? mtimeMs,
    required int px,
  }) => '${ThumbDiskCache.keyOf(id, sizeBytes: sizeBytes, mtimeMs: mtimeMs)}'
      '|t$px';

  /// 작은 썸네일 파일 경로. 실패하면 null(호출자는 원본을 그대로 쓴다).
  Future<String?> smallOf({
    required String id,
    required String originalPath,
    required int px,
    int? sizeBytes,
    int? mtimeMs,
  }) async {
    if (originalPath.isEmpty || px <= 0) return null;
    final String key = keyOf(
      id,
      sizeBytes: sizeBytes,
      mtimeMs: mtimeMs,
      px: px,
    );
    final String? cached = ThumbDiskCache.instance.pathOf(key);
    if (cached != null) return cached;
    return _withSlot(() async {
      // 슬롯을 기다리는 동안 다른 요청이 만들어 뒀을 수 있다.
      final String? again = ThumbDiskCache.instance.pathOf(key);
      if (again != null) return again;
      final Uint8List? bytes = await _encode(originalPath, px);
      if (bytes == null || bytes.isEmpty) return null;
      return ThumbDiskCache.instance.putBytes(key, bytes, extension: '.png');
    });
  }

  /// [path]를 [px] 이하로 줄여 PNG 바이트로 만든다.
  Future<Uint8List?> _encode(String path, int px) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(path);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final int w = descriptor.width;
      final int h = descriptor.height;
      if (w <= 0 || h <= 0) return null;
      // 긴 변을 [px]에 맞춘다(작은 원본은 그대로).
      final int targetW = w >= h ? px : (px * w / h).round();
      final int targetH = h > w ? px : (px * h / w).round();
      if (w <= targetW && h <= targetH) return null;
      codec = await descriptor.instantiateCodec(
        targetWidth: targetW,
        targetHeight: targetH,
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      image = frame.image;
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}
