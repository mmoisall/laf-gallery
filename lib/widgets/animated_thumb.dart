import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data/file_kinds.dart';

/// 썬네일이 어떤 방식으로 자동재생될지에 대한 판단 결과.
enum AnimatedThumbPlan {
  /// 정지 이미지(첫장)만 그린다.
  staticOnly,

  /// 앞부분([AnimatedThumbPolicy.partialPlayDuration])만 재생하고 멈춘다.
  playPartial,

  /// 보이는 동안 계속 반복 재생한다.
  playFull,
}

/// 파일 크기·프레임 수·길이를 보고 재생 계획을 정하는 순수 판단 함수 모음.
///
/// 부수효과가 없어 단위 테스트로 그대로 검증할 수 있다.
class AnimatedThumbPolicy {
  const AnimatedThumbPolicy._();

  /// 이 크기를 넘는 파일은 자동재생하지 않는다(첫장만). 기본 4MB.
  static const int maxAutoPlayBytes = 4 * 1024 * 1024;

  /// 이 프레임 수를 넘으면 앞부분만 재생한다. 기본 120프레임.
  static const int maxFullFrames = 120;

  /// 이 길이를 넘으면 앞부분만 재생한다. 기본 8초.
  static const Duration maxFullDuration = Duration(seconds: 8);

  /// 앞부분만 재생할 때 재생하는 길이. 기본 약 1.2초.
  static const Duration partialPlayDuration = Duration(milliseconds: 1200);

  /// 재생 계획을 고른다.
  ///
  /// - 프레임이 1장 이하면 정지.
  /// - 파일이 [maxAutoPlayBytes]를 넘으면 정지.
  /// - 프레임이 [maxFullFrames]를 넘거나 길이가 [maxFullDuration]를 넘으면 부분 재생.
  /// - 그 밖에는 전체 재생.
  static AnimatedThumbPlan planFor({
    required int byteLength,
    required int frameCount,
    required Duration totalDuration,
  }) {
    if (frameCount <= 1) return AnimatedThumbPlan.staticOnly;
    if (byteLength > maxAutoPlayBytes) return AnimatedThumbPlan.staticOnly;
    if (frameCount > maxFullFrames) return AnimatedThumbPlan.playPartial;
    if (totalDuration > maxFullDuration) return AnimatedThumbPlan.playPartial;
    return AnimatedThumbPlan.playFull;
  }
}

/// 한 프레임(디코드된 이미지 + 표시 시간).
class AnimatedThumbFrame {
  const AnimatedThumbFrame(this.image, this.duration);

  final ui.Image image;
  final Duration duration;
}

/// 디코드된 애니메이션 소스.
///
/// [firstFrame]의 이미지 소유권은 호출자에게 넘어간다. [nextFrame]이 돌려주는
/// 이미지도 호출자가 폐기해야 한다. [dispose]는 코덱만 정리한다.
class AnimatedThumbSource {
  AnimatedThumbSource({
    required this.frameCount,
    required this.totalDuration,
    required this.byteLength,
    required this.firstFrame,
    required this.nextFrame,
    this.dispose,
  });

  final int frameCount;
  final Duration totalDuration;
  final int byteLength;

  /// 첫장(정지 프레임). 깜빡임 없이 먼저 그리기 위해 사용한다.
  final AnimatedThumbFrame firstFrame;

  /// 다음 프레임을 얻는다. 마지막 뒤에는 첫장으로 돌아온다.
  final Future<AnimatedThumbFrame> Function() nextFrame;

  /// 코덱 정리 훅(선택).
  final VoidCallback? dispose;
}

/// 경로에서 애니메이션 소스를 만드는 함수. 테스트에서 대체할 수 있다.
typedef AnimatedThumbDecoder = Future<AnimatedThumbSource?> Function(
  String path,
  int? decodeWidth,
);

/// 썬네일 자동재생 예산/상태(전역).
///
/// - 동시에 재생할 수 있는 썬네일 수를 제한한다([maxConcurrent], 기본 3).
/// - 시스템 부하(메모리 압박·느린 프레임)를 감지하면 잠시 재생을 쉰다([shedding]).
/// - 앱이 백그라운드면 재생하지 않는다([foreground]).
///
/// [install]을 앱 시작 시 한 번 불러 관찰자를 등록할 수 있지만, 부르지 않아도
/// 첫 썬네일이 만들어질 때 자동으로 등록되어 동작한다.
class AnimatedThumbBudget extends ChangeNotifier with WidgetsBindingObserver {
  AnimatedThumbBudget._();

  /// 전역 인스턴스.
  static final AnimatedThumbBudget instance = AnimatedThumbBudget._();

  /// 메모리 압박 감지 시 재생을 쉬는 시간.
  static const Duration memoryPressureShedding = Duration(seconds: 30);

  /// 느린 프레임 감지 시 재생을 쉬는 시간.
  static const Duration slowFrameShedding = Duration(seconds: 5);

  /// build+raster 평균이 이 시간을 넘으면 부하로 본다. 기본 24ms.
  static const Duration slowFrameThreshold = Duration(milliseconds: 24);

  /// 평균을 낼 최근 프레임 수.
  static const int _timingWindow = 12;

  /// 바쁜 환경 설정(관찰자 등록). 여러 번 불러도 한 번만 등록된다.
  static void install() => instance._ensureInstalled();

  final Stopwatch _clock = Stopwatch()..start();
  final List<int> _recentFrameMicros = <int>[];

  bool _installed = false;
  int _maxConcurrent = 3;
  bool? _sheddingOverride;
  Duration _shedUntil = Duration.zero;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  int _active = 0;

  /// 동시에 자동재생할 수 있는 썬네일 수(기본 3, 0이면 전부 정지).
  int get maxConcurrent => _maxConcurrent;

  set maxConcurrent(int v) {
    final int next = v < 0 ? 0 : v;
    if (next == _maxConcurrent) return;
    _maxConcurrent = next;
    notifyListeners();
  }

  /// 지금 부하가 심해 자동재생을 쉬어야 하는가.
  bool get shedding {
    final bool? override = _sheddingOverride;
    if (override != null) return override;
    if (_shedUntil == Duration.zero) return false;
    return _clock.elapsed < _shedUntil;
  }

  /// 테스트/수동 제어용. null이면 실제 감지값을 따른다.
  set sheddingOverride(bool? v) {
    if (v == _sheddingOverride) return;
    _sheddingOverride = v;
    notifyListeners();
  }

  /// 앱이 전면에 있는가. 백그라운드면 재생하지 않는다.
  bool get foreground => _lifecycle == AppLifecycleState.resumed;

  /// 현재 재생 중인 썬네일 수.
  int get activeCount => _active;

  void _ensureInstalled() {
    if (_installed) return;
    _installed = true;
    final WidgetsBinding binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _lifecycle = binding.lifecycleState ?? AppLifecycleState.resumed;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_sheddingOverride != null) return;
    for (final FrameTiming t in timings) {
      _recentFrameMicros
          .add(t.buildDuration.inMicroseconds + t.rasterDuration.inMicroseconds);
    }
    while (_recentFrameMicros.length > _timingWindow) {
      _recentFrameMicros.removeAt(0);
    }
    if (_recentFrameMicros.length < 5) return;
    int sum = 0;
    for (final int v in _recentFrameMicros) {
      sum += v;
    }
    final int avg = sum ~/ _recentFrameMicros.length;
    if (avg > slowFrameThreshold.inMicroseconds) {
      final Duration until = _clock.elapsed + slowFrameShedding;
      if (until > _shedUntil) {
        _shedUntil = until;
        notifyListeners();
      }
    }
  }

  @override
  void didHaveMemoryPressure() {
    if (_sheddingOverride != null) return;
    _shedUntil = _clock.elapsed + memoryPressureShedding;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == _lifecycle) return;
    _lifecycle = state;
    notifyListeners();
  }

  /// 재생 슬롯을 얻는다. 자리가 없으면 false.
  bool tryAcquire() {
    if (_maxConcurrent <= 0) return false;
    if (_active >= _maxConcurrent) return false;
    _active++;
    notifyListeners();
    return true;
  }

  /// 재생 슬롯을 반납한다.
  void release() {
    if (_active <= 0) return;
    _active--;
    notifyListeners();
  }

  /// 테스트에서 전역 상태를 초기값으로 되돌린다.
  @visibleForTesting
  void debugReset() {
    _active = 0;
    _shedUntil = Duration.zero;
    _recentFrameMicros.clear();
    _maxConcurrent = 3;
    _sheddingOverride = null;
    _lifecycle = AppLifecycleState.resumed;
  }
}

/// GIF/WebP 썬네일을 시스템 부담 없이 그리는 공용 위젯.
///
/// - 항상 첫장(정지 프레임)을 먼저 그린 뒤 재생을 시작해 깜빡임이 없다.
/// - 정지/재생 전환 시 코덱을 재사용하고 새로 만들지 않는다.
/// - GIF/WebP가 아니면 정지 이미지로만 그린다(비용 최소).
/// - 부하 감지·백그라운드·동시 재생 수 제한을 [AnimatedThumbBudget]으로 지킨다.
class AnimatedThumb extends StatefulWidget {
  const AnimatedThumb({
    super.key,
    required this.path,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.allowAutoPlay = true,
    this.decodeWidth,
  });

  /// 로컬 파일 경로.
  final String path;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// 타일이 보이는 동안만 자동재생(기본 true).
  final bool allowAutoPlay;

  /// 디코드 폭 힌트(타일 extent).
  final int? decodeWidth;

  /// 테스트용 디코더 대체 훅. null이면 실제 파일을 디코드한다.
  @visibleForTesting
  static AnimatedThumbDecoder? debugDecoderOverride;

  @override
  State<AnimatedThumb> createState() => _AnimatedThumbState();
}

class _AnimatedThumbState extends State<AnimatedThumb> {
  AnimatedThumbSource? _source;
  AnimatedThumbPlan _plan = AnimatedThumbPlan.staticOnly;
  ui.Image? _image;
  Timer? _timer;
  Duration _frameDelay = const Duration(milliseconds: 40);
  Duration _played = Duration.zero;
  ScrollPosition? _scroll;
  int _generation = 0;
  bool _playing = false;
  bool _holdsSlot = false;
  bool _partialDone = false;
  bool _static = false;
  bool _evalScheduled = false;
  bool _advanceInFlight = false;
  AnimatedThumbSource? _pendingDispose;

  @override
  void initState() {
    super.initState();
    AnimatedThumbBudget.install();
    AnimatedThumbBudget.instance.addListener(_onBudgetChanged);
    if (AnimatedThumb.debugDecoderOverride == null &&
        !_isAnimatedName(widget.path)) {
      // GIF/WebP가 아니면 디코드 없이 정지 이미지로 그린다.
      _static = true;
    } else {
      _load();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ScrollPosition? position = Scrollable.maybeOf(context)?.position;
    if (!identical(position, _scroll)) {
      _scroll?.removeListener(_scheduleEvaluate);
      _scroll = position;
      _scroll?.addListener(_scheduleEvaluate);
    }
    _scheduleEvaluate();
  }

  @override
  void didUpdateWidget(AnimatedThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.decodeWidth != widget.decodeWidth) {
      _reset();
      if (AnimatedThumb.debugDecoderOverride == null &&
          !_isAnimatedName(widget.path)) {
        _static = true;
      } else {
        _load();
      }
    } else if (oldWidget.allowAutoPlay != widget.allowAutoPlay) {
      _scheduleEvaluate();
    }
  }

  @override
  void dispose() {
    _generation++;
    AnimatedThumbBudget.instance.removeListener(_onBudgetChanged);
    _scroll?.removeListener(_scheduleEvaluate);
    _scroll = null;
    _timer?.cancel();
    _timer = null;
    if (_holdsSlot) {
      _holdsSlot = false;
      AnimatedThumbBudget.instance.release();
    }
    _image?.dispose();
    _image = null;
    _releaseSource(_source);
    _source = null;
    super.dispose();
  }

  /// 코덱 정리. 프레임 디코드가 진행 중이면 끝난 뒤로 미룬다.
  void _releaseSource(AnimatedThumbSource? source) {
    if (source == null) return;
    if (_advanceInFlight) {
      _pendingDispose = source;
    } else {
      source.dispose?.call();
    }
  }

  void _flushPendingDispose() {
    final AnimatedThumbSource? pending = _pendingDispose;
    if (pending == null) return;
    _pendingDispose = null;
    pending.dispose?.call();
  }

  static bool _isAnimatedName(String path) {
    final String ext = extensionOf(path);
    return ext == '.gif' || ext == '.webp';
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    if (_holdsSlot) {
      _holdsSlot = false;
      AnimatedThumbBudget.instance.release();
    }
    _playing = false;
    _partialDone = false;
    _played = Duration.zero;
    _image?.dispose();
    _image = null;
    _releaseSource(_source);
    _source = null;
    _plan = AnimatedThumbPlan.staticOnly;
    _static = false;
  }

  Future<void> _load() async {
    final int generation = ++_generation;
    AnimatedThumbSource? source;
    try {
      final AnimatedThumbDecoder decoder =
          AnimatedThumb.debugDecoderOverride ?? _decodeFile;
      source = await decoder(widget.path, widget.decodeWidth);
    } catch (_) {
      source = null;
    }
    if (!mounted || generation != _generation) {
      source?.dispose?.call();
      source?.firstFrame.image.dispose();
      return;
    }
    if (source == null) {
      setState(() {
        _static = true;
      });
      return;
    }
    final AnimatedThumbSource loaded = source;
    _source = loaded;
    _plan = AnimatedThumbPolicy.planFor(
      byteLength: loaded.byteLength,
      frameCount: loaded.frameCount,
      totalDuration: loaded.totalDuration,
    );
    setState(() {
      _image = loaded.firstFrame.image;
      _frameDelay = _clampDuration(loaded.firstFrame.duration);
    });
    _scheduleEvaluate();
  }

  /// 실제 파일을 디코드한다. GIF/WebP가 아니면 null.
  static Future<AnimatedThumbSource?> _decodeFile(
    String path,
    int? decodeWidth,
  ) async {
    if (!_isAnimatedName(path)) return null;
    final File file = File(path);
    final int byteLength = await file.length();
    final Uint8List bytes = await file.readAsBytes();
    final ui.ImmutableBuffer buffer =
        await ui.ImmutableBuffer.fromUint8List(bytes);
    final ui.ImageDescriptor descriptor = await ui.ImageDescriptor.encoded(buffer);
    final ui.Codec codec = await descriptor.instantiateCodec(
      targetWidth: (decodeWidth != null && decodeWidth > 0) ? decodeWidth : null,
    );
    buffer.dispose();
    final int frameCount = codec.frameCount;
    final ui.FrameInfo first = await codec.getNextFrame();
    Duration total = first.duration;
    if (frameCount <= AnimatedThumbPolicy.maxFullFrames) {
      // 길이 판단이 필요하므로 전체 프레임의 표시 시간을 합산한다.
      // 다 합산하면 코덱이 다시 첫장 위치로 돌아온다.
      for (int i = 1; i < frameCount; i++) {
        final ui.FrameInfo info = await codec.getNextFrame();
        total += info.duration;
        info.image.dispose();
      }
    }
    return AnimatedThumbSource(
      frameCount: frameCount,
      totalDuration: total,
      byteLength: byteLength,
      firstFrame: AnimatedThumbFrame(first.image, first.duration),
      nextFrame: () async {
        final ui.FrameInfo info = await codec.getNextFrame();
        return AnimatedThumbFrame(info.image, info.duration);
      },
      dispose: codec.dispose,
    );
  }

  static Duration _clampDuration(Duration d) {
    const Duration min = Duration(milliseconds: 20);
    const Duration max = Duration(seconds: 1);
    if (d < min) return min;
    if (d > max) return max;
    return d;
  }

  void _onBudgetChanged() => _scheduleEvaluate();

  void _scheduleEvaluate() {
    if (!mounted || _evalScheduled) return;
    _evalScheduled = true;
    scheduleMicrotask(() {
      _evalScheduled = false;
      if (mounted) _evaluatePlayback();
    });
  }

  bool get _autoPlayAllowed {
    if (!widget.allowAutoPlay) return false;
    if (_partialDone) return false;
    if (_plan == AnimatedThumbPlan.staticOnly) return false;
    if (_source == null || _image == null) return false;
    final AnimatedThumbBudget budget = AnimatedThumbBudget.instance;
    if (budget.shedding) return false;
    if (!budget.foreground) return false;
    if (!_isVisible()) return false;
    return true;
  }

  void _evaluatePlayback() {
    if (_autoPlayAllowed) {
      _startPlaying();
    } else {
      _stopPlaying(releaseSlot: true);
    }
  }

  void _startPlaying() {
    if (_playing) return;
    if (!_holdsSlot) {
      if (!AnimatedThumbBudget.instance.tryAcquire()) return;
      _holdsSlot = true;
    }
    _playing = true;
    _played = Duration.zero;
    _scheduleNextFrame();
  }

  void _stopPlaying({required bool releaseSlot}) {
    final bool wasPlaying = _playing;
    _timer?.cancel();
    _timer = null;
    _playing = false;
    if (releaseSlot && _holdsSlot) {
      _holdsSlot = false;
      AnimatedThumbBudget.instance.release();
    }
    if (wasPlaying && mounted) setState(() {});
  }

  void _scheduleNextFrame() {
    _timer?.cancel();
    _timer = Timer(_frameDelay, _advance);
  }

  Future<void> _advance() async {
    final AnimatedThumbSource? source = _source;
    if (!_playing || source == null || !mounted) return;
    if (_plan == AnimatedThumbPlan.playPartial &&
        _played >= AnimatedThumbPolicy.partialPlayDuration) {
      _partialDone = true;
      _stopPlaying(releaseSlot: true);
      return;
    }
    final int generation = _generation;
    AnimatedThumbFrame frame;
    _advanceInFlight = true;
    try {
      frame = await source.nextFrame();
    } catch (_) {
      _stopPlaying(releaseSlot: true);
      return;
    } finally {
      _advanceInFlight = false;
      _flushPendingDispose();
    }
    if (!mounted || generation != _generation || !_playing) {
      frame.image.dispose();
      return;
    }
    final ui.Image? previous = _image;
    setState(() {
      _image = frame.image;
      _frameDelay = _clampDuration(frame.duration);
    });
    if (previous != null) previous.dispose();
    _played += _frameDelay;
    _scheduleNextFrame();
  }

  bool _isVisible() {
    final RenderObject? renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return true;
    if (renderObject.size.isEmpty) return true;
    final Size? screen = MediaQuery.maybeSizeOf(context);
    if (screen == null || screen.isEmpty) return true;
    final Offset origin = renderObject.localToGlobal(Offset.zero);
    return (origin & renderObject.size).overlaps(Offset.zero & screen);
  }

  @override
  Widget build(BuildContext context) {
    final ui.Image? image = _image;
    if (image != null) {
      return RawImage(
        image: image,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        filterQuality: FilterQuality.low,
      );
    }
    if (_static) return _staticImage();
    return SizedBox(width: widget.width, height: widget.height);
  }

  Widget _staticImage() => Image.file(
        File(widget.path),
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, _, _) => const SizedBox.expand(),
      );
}
