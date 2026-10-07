import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../widgets/animated_thumb.dart';
import 'archive_utils.dart';
import 'cover_cache.dart';

/// 썬네일 디코드 크기 버킷 단위(px).
const int kThumbBucketStep = 64;

/// 버킷 최솟값(px). 너무 작은 타일도 최소한 이만큼은 디코드한다.
const int kThumbBucketMin = 64;

/// 버킷 최댓값(px). 큰 사진이 많아도 이 이상은 디코드하지 않는다.
const int kThumbBucketMax = 1024;

/// 이미지 캐시에 보관할 최대 항목 수.
const int kThumbImageCacheMaxEntries = 250;

/// 이미지 캐시에 보관할 최대 바이트(96MB).
const int kThumbImageCacheMaxBytes = 96 << 20;

/// 로컬 파일 썬네일용 디코드 크기 버킷.
///
/// 규칙: `logicalExtent * devicePixelRatio`를 64px 단위로 **올림**한 뒤
/// 64와 1024 사이로 자른다. 즉 결과는 항상 64의 배수이고 최소 64, 최대 1024다.
///
/// 줌을 바꿀 때마다 새 크기로 다시 디코드해 캐시가 쓸모없어지는 것을 막는다.
int thumbBucketPx(double logicalExtent, double devicePixelRatio) {
  final double dpr =
      devicePixelRatio.isFinite && devicePixelRatio > 0 ? devicePixelRatio : 1.0;
  if (logicalExtent.isNaN || logicalExtent <= 0) return kThumbBucketMin;
  final double raw = logicalExtent * dpr;
  if (raw <= kThumbBucketMin) return kThumbBucketMin;
  if (raw >= kThumbBucketMax) return kThumbBucketMax;
  return (raw / kThumbBucketStep).ceil() * kThumbBucketStep;
}

bool _cacheLimitsApplied = false;

/// Flutter 이미지 캐시 상한을 앱 전체에서 한 번만 조정한다.
///
/// [FileThumb]가 처음 그려질 때 자동으로 호출되므로 따로 부를 필요는 없다.
void ensureThumbImageCacheLimits() {
  if (_cacheLimitsApplied) return;
  _cacheLimitsApplied = true;
  final ImageCache cache = PaintingBinding.instance.imageCache;
  cache.maximumSize = kThumbImageCacheMaxEntries;
  cache.maximumSizeBytes = kThumbImageCacheMaxBytes;
}

bool _isAnimatedName(String path) {
  final String lower = path.toLowerCase();
  return lower.endsWith('.gif') || lower.endsWith('.webp');
}

/// 로컬 파일 썬네일 위젯. 이미지가 아니면 [fallback]을 그대로 돌려준다.
///
/// - 이미지 파일은 [extent]에 맞는 버킷 크기([thumbBucketPx])로만 디코드한다.
///   `cacheWidth`가 같으면 Flutter 이미지 캐시가 결과를 재사용하므로 줌/재빌드에서
///   다시 디코드하지 않는다.
/// - GIF/WebP(움짤)는 [AnimatedThumb]에 위임해 정지/재생 정책을 그대로 쓴다.
/// - 개별 캐시를 들지 않는다(전역 이미지 캐시만 사용, 중복 캐싱 없음).
/// - 파일이 없거나 이미지가 아니면 예외 없이 [fallback]을 그린다.
class FileThumb extends StatelessWidget {
  const FileThumb({
    super.key,
    required this.path,
    this.extent,
    this.fit = BoxFit.contain,
    this.fallback,
    this.overlay,
  });

  /// 로컬 파일 경로.
  final String path;

  /// 타일 논리 크기(px). null이면 원본 크기(디코드 크기 힌트 없음).
  final double? extent;

  final BoxFit fit;

  /// 이미지가 아니거나 읽을 수 없을 때 그릴 위젯.
  final Widget? fallback;

  /// 동영상 재생 아이콘 등 이미지 위에 얹을 위젯.
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    if (!_cacheLimitsApplied) ensureThumbImageCacheLimits();
    final Widget image = _image(context);
    final Widget? top = overlay;
    if (top == null) return image;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[image, top],
    );
  }

  Widget _image(BuildContext context) {
    final Widget missing = fallback ?? const _DefaultThumbFallback();
    // 표지 캐시 파일은 확장자가 `.img`라 이름 규칙으로는 이미지가 아니다.
    if (!isImageName(path) && !CoverCache.isCoverCachePath(path)) {
      return missing;
    }
    final double? logicalExtent = extent;
    final int? cacheWidth = logicalExtent == null
        ? null
        : thumbBucketPx(
            logicalExtent,
            MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
          );
    if (_isAnimatedName(path)) {
      // AnimatedThumb는 없는 파일을 조용히 빈 박스로 그리므로 여기서 걸러 낸다.
      if (!File(path).existsSync()) return missing;
      return AnimatedThumb(
        path: path,
        fit: fit,
        decodeWidth: cacheWidth,
      );
    }
    return Image.file(
      File(path),
      fit: fit,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          missing,
    );
  }
}

/// [FileThumb]의 기본 대체 표시(회색 박스 + 아이콘).
class _DefaultThumbFallback extends StatelessWidget {
  const _DefaultThumbFallback();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        Icons.image_not_supported_outlined,
        size: 32,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

/// [FileThumb]와 같은 버킷으로 이미지를 미리 데운다(선택 사항).
///
/// 이웃 항목을 자동으로 데우지 않는다. 필요한 곳에서만 골라 부른다.
/// 이미지가 아니거나 파일이 없으면 아무것도 하지 않는다.
Future<void> precacheFileThumb(
  String path,
  double? extent, {
  double devicePixelRatio = 1.0,
}) async {
  if (!isImageName(path)) return;
  final File file = File(path);
  if (!file.existsSync()) return;
  final ImageProvider provider = extent == null
      ? FileImage(file)
      : ResizeImage.resizeIfNeeded(
          thumbBucketPx(extent, devicePixelRatio),
          null,
          FileImage(file),
        );
  final ImageStream stream = provider.resolve(ImageConfiguration.empty);
  final Completer<void> done = Completer<void>();
  late final ImageStreamListener listener;
  void finish() {
    if (done.isCompleted) return;
    done.complete();
    stream.removeListener(listener);
  }

  listener = ImageStreamListener(
    (ImageInfo info, bool synchronousCall) => finish(),
    onError: (Object error, StackTrace? stackTrace) => finish(),
  );
  stream.addListener(listener);
  return done.future;
}
