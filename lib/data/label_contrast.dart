import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'archive_utils.dart';

/// 축소 디코드 시 긴 변의 목표 픽셀 수.
///
/// 32px(긴 변 기준)면 최대 32x32 = 1024 픽셀만 읽어 밝기를 추정할 수 있다.
/// 16px(최대 256 픽셀)보다 표본이 4배 많아 라벨 대비 판단이 안정적이고,
/// 디코드 비용은 여전히 작다. 짧은 변은 종횡비에 따라 1px까지 내려간다.
const int kLabelSampleExtent = 32;

/// 평균 밝기를 계산할 때 무시하는 알파 임계값.
///
/// 완전 투명(0)과 거의 투명한 가장자리를 제외하기 위해 32 미만은 버린다.
const int kLabelMinAlpha = 32;

/// 이미지 파일의 평균 밝기(0=검정, 1=흰색)를 알아내는 프로세스 전역 프로브.
///
/// 타일 위에 얹는 이름 라벨의 글자색(흰/검)을 뒤집는 데 쓴다. 갤러리에서
/// 수천 개 타일을 스크롤해도 부하가 튀지 않도록:
/// - [luminance]는 이미 알거나 실패한 항목이면 즉시 끝난다.
/// - 모르면 `dart:ui`의 [ui.ImmutableBuffer.fromFilePath] +
///   [ui.ImageDescriptor.encoded] + `instantiateCodec(targetWidth|targetHeight: 32)`로
///   아주 작게만 디코드한다(전체 해상도 디코드 금지). GIF/WebP는 첫 프레임만 본다.
/// - 결과(실패 포함)를 `path + sizeBytes + mtimeMs` 키로 메모리에 캐시한다.
///   실패는 `null`로 캐시해 같은 파일을 반복해서 IO하지 않는다.
/// - [maxConcurrent](기본 4)만큼만 동시에 실행하고 나머지는 큐에서 기다린다.
///   대기 중인 같은 키 요청은 Future 하나를 공유한다.
/// - 모든 예외는 흡수되어 `null`이 된다(없는 파일/이미지 아님/권한 없음 등).
///
/// ## 샘플링 한계(notes)
/// 긴 변을 32px로 줄여 종횡비를 유지하므로, 파노라마처럼 극단적으로 긴 이미지는
/// 짧은 변이 1px로 눌린다. 이때는 이미지 일부(가느다란 띠)만 보고 밝기를 추정한다.
/// 즉 타일 전체가 아니라 축소된 전경(및 알파 >= 32 픽셀)의 평균일 뿐이다.
/// 밝기 공식은 sRGB 채널에 대한 단순 가중 `(0.2126R + 0.7152G + 0.0722B)/255`이며,
/// 선형 광도로 변환하지 않는다. 4px 격자 샘플링은 32px 격자에서 표본을 16개로
/// 줄여 세부 구조를 놓치므로 쓰지 않고, 디코드된 모든 유효 픽셀을 평균한다.
class LabelContrast {
  LabelContrast._();

  static final LabelContrast instance = LabelContrast._();

  /// 캐시 키 -> 평균 밝기. 값이 `null`이면 "알아내기 실패"를 뜻한다(음성 캐시).
  final Map<String, double?> _cache = <String, double?>{};

  /// 진행 중(실행+대기)인 키 -> 공유할 Future.
  final Map<String, Future<double?>> _inflight = <String, Future<double?>>{};

  /// 아직 슬롯을 받지 못한 요청들.
  final List<_PendingLuminance> _queue = <_PendingLuminance>[];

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

  /// 캐시에 있는 값만 즉시 돌려준다(디스크/네트워크 접근 없음).
  double? cached(String path, {int? sizeBytes, int? mtimeMs}) {
    return _cache[_key(path, sizeBytes, mtimeMs)];
  }

  /// [path]의 평균 밝기(0=검정, 1=흰색). 이미 알거나 실패한 경우 즉시 끝난다.
  ///
  /// [sizeBytes]/[mtimeMs]를 주면 캐시 키에 포함해, 파일이 바뀌면 새로 읽는다.
  /// 알 수 없으면 `null`을 돌려주며 예외를 던지지 않는다.
  Future<double?> luminance(String path, {int? sizeBytes, int? mtimeMs}) {
    final String key = _key(path, sizeBytes, mtimeMs);
    if (_cache.containsKey(key)) {
      return Future<double?>.value(_cache[key]);
    }
    final Future<double?>? shared = _inflight[key];
    if (shared != null) return shared;

    final Completer<double?> completer = Completer<double?>();
    _inflight[key] = completer.future;
    _queue.add(_PendingLuminance(key, path, completer));
    _pump();
    return completer.future;
  }

  /// 빈 슬롯이 있는 만큼 큐에서 꺼내 실행한다.
  void _pump() {
    while (_running < _maxConcurrent && _queue.isNotEmpty) {
      final _PendingLuminance pending = _queue.removeAt(0);
      _running++;
      unawaited(_run(pending));
    }
  }

  Future<void> _run(_PendingLuminance pending) async {
    double? result;
    try {
      result = await _meanLuminance(pending.path);
    } catch (_) {
      // _meanLuminance가 이미 흡수하지만, 방어적으로 한 번 더 막는다.
      result = null;
    }
    _cache[pending.key] = result;
    _inflight.remove(pending.key);
    if (!pending.completer.isCompleted) pending.completer.complete(result);
    _running--;
    _pump();
  }

  /// 작게 디코드해 픽셀 평균 밝기를 얻는다. 실패하면 `null`. 절대 던지지 않는다.
  static Future<double?> _meanLuminance(String path) async {
    // 라벨 대비는 이미지에만 의미가 있다. APK/ZIP/문서까지 디코드하려 들면
    // 큰 파일을 통째로 메모리에 올려 앱이 죽을 수 있다.
    if (!isImageName(path) && !path.toLowerCase().endsWith('.img')) {
      return null;
    }
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(path);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final int width = descriptor.width;
      final int height = descriptor.height;
      if (width <= 0 || height <= 0) return null;

      // 긴 변을 kLabelSampleExtent로 맞춰 종횡비를 유지한다(한쪽만 지정).
      codec = width >= height
          ? await descriptor.instantiateCodec(targetWidth: kLabelSampleExtent)
          : await descriptor.instantiateCodec(targetHeight: kLabelSampleExtent);

      final ui.FrameInfo frame = await codec.getNextFrame();
      image = frame.image;

      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (data == null) return null;
      return _averageLuminance(data);
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  /// rawRgba 바이트에서 알파 >= [kLabelMinAlpha] 픽셀만 평균한다.
  static double? _averageLuminance(ByteData data) {
    final Uint8List bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final int pixels = bytes.length ~/ 4;
    double sum = 0;
    int count = 0;
    for (int i = 0; i < pixels; i++) {
      final int o = i * 4;
      if (bytes[o + 3] < kLabelMinAlpha) continue;
      sum +=
          (0.2126 * bytes[o] + 0.7152 * bytes[o + 1] + 0.0722 * bytes[o + 2]) /
          255.0;
      count++;
    }
    if (count == 0) return null;
    return sum / count;
  }

  static String _key(String path, int? sizeBytes, int? mtimeMs) {
    return '$path\u0000${sizeBytes ?? ''}\u0000${mtimeMs ?? ''}';
  }
}

class _PendingLuminance {
  _PendingLuminance(this.key, this.path, this.completer);

  final String key;
  final String path;
  final Completer<double?> completer;
}
