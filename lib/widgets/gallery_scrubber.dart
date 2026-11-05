import 'dart:async';

import 'package:flutter/gestures.dart' show Drag, GestureBinding;
import 'package:flutter/material.dart';

import '../data/settings_store.dart';
import 'scrubber_sensitivity.dart';

/// 스크러버 영역(손잡이·라벨)의 부드러운 그림자.
const List<BoxShadow> kScrubberShadow = <BoxShadow>[
  BoxShadow(
    color: Color(0x59000000),
    blurRadius: 18,
    spreadRadius: -4,
    offset: Offset(0, 6),
  ),
  BoxShadow(
    color: Color(0x2E000000),
    blurRadius: 6,
    spreadRadius: -1,
    offset: Offset(0, 2),
  ),
];

/// 스크러버 라벨 칩의 그림자.
const List<BoxShadow> kScrubberChipShadow = <BoxShadow>[
  BoxShadow(
    color: Color(0x4D000000),
    blurRadius: 10,
    spreadRadius: -2,
    offset: Offset(0, 3),
  ),
];

/// 화면 가장자리의 고정 스크러버 레일(세로=오른쪽, 가로=아래).
/// 크롬이 나타나거나 사라져도 크기와 절대 좌표는 바뀌지 않는다.
Widget scrubberHost({
  Key? key,
  required Axis axis,
  required BuildContext context,
  required Widget child,
}) {
  final MediaQueryData mq = MediaQuery.of(context);
  const double reservedBottom = 80;
  final double reservedTop =
      mq.padding.top + kToolbarHeight + kTextTabBarHeight;
  if (axis == Axis.horizontal) {
    // 가로 스크러버는 화면 아래쪽 200dp를 쓰지만, 바 사이 공간이 그보다
    // 좁으면(작은 가로 화면) 실제 가용 높이로 줄여 툴바를 덮지 않게 한다.
    final double available =
        (mq.size.height - reservedTop - reservedBottom).clamp(120.0, 240.0);
    return Positioned(
      key: key,
      left: 0,
      right: 0,
      height: available < 200 ? available : 200,
      bottom: reservedBottom,
      child: child,
    );
  }
  final double extent = (mq.size.height - reservedTop - reservedBottom)
      .clamp(120.0, mq.size.height)
      .toDouble();
  return Positioned(
    key: key,
    top: reservedTop,
    right: 0,
    width: 56,
    height: extent,
    child: child,
  );
}

/// 스크러버 눈금 단위(날짜 기준). 단위를 바꾸면 눈금·라벨도 바뀐다.
enum IndexUnit { year, month, day }

/// 드래그 위치(fraction)와 단위로 그 자리의 라벨을 만든다.
typedef ScrubberLabelBuilder = String Function(double fraction, int unit);

/// 보이는 범위(span)와 중심 위치로 지금 쓸 단위를 고른다.
typedef ScrubberUnitForSpan = int Function(double span, double center);
typedef ScrubberTicksBuilder = List<ScrubberMark> Function(
  int unit,
  double from,
  double to,
);

/// 스크러버 레일에 찍는 눈금 하나(위치 + 이름).
class ScrubberMark {
  final double fraction;
  final String label;

  const ScrubberMark(this.fraction, this.label);
}

/// 스크롤 위치를 핸들 드래그로 훑는 공용 스크러버.
///
/// 레일은 드래그를 목록 스크롤로 흘려보내고 탭은 핸들만 표시한다. 희미한 핸들은
/// 항상 남겨 조작 시작점을 제공하며, 설정 시간 동안 눈금과 버튼을 강조한다.
class GalleryScrubber extends StatefulWidget {
  final Axis axis;

  /// 현재 스크롤 비율(0~1).
  final double position;

  /// 화면에 보이는 범위 비율(0~1). 파란 범위 표시와 눈금 창에 쓴다.
  final double minSpan;

  /// 단위 이름(더블탭으로 순환). 예: `['연', '월', '일']`.
  final List<String> unitLabels;

  final ScrubberLabelBuilder labelFor;
  final ScrubberUnitForSpan unitForSpan;
  final ScrubberTicksBuilder ticksFor;

  /// 드래그로 고른 새 위치(0~1).
  final ValueChanged<double> onJump;

  /// 화살표를 누르면 한 화면씩 이동한다(-1=위/왼쪽, 1=아래/오른쪽).
  final ValueChanged<int> onStep;

  final VoidCallback? onDragStart;
  final VoidCallback? onDragEnd;
  final ScrollController? railScrollController;

  /// 탭 좌우 스와이프 잠금을 알린다(값이 바뀌면 호출).
  final ValueChanged<bool>? onSwipeBlock;

  const GalleryScrubber({
    super.key,
    required this.axis,
    required this.position,
    required this.minSpan,
    required this.unitLabels,
    required this.labelFor,
    required this.unitForSpan,
    required this.ticksFor,
    required this.onJump,
    required this.onStep,
    this.railScrollController,
    this.onDragStart,
    this.onDragEnd,
    this.onSwipeBlock,
  });

  @override
  State<GalleryScrubber> createState() => _GalleryScrubberState();
}

class _GalleryScrubberState extends State<GalleryScrubber> {
  final GlobalKey _stackKey = GlobalKey();
  bool _dragging = false;
  Drag? _railDrag;

  double _dragY = 0;
  double _target = 0;
  bool _railVisible = false;
  double _screenWidth = 0;
  double _screenHeight = 0;
  double _dragSensitivity = 1;
  Timer? _hideRailTimer;

  double get _viewSpan => widget.minSpan.clamp(0.0, 1.0);

  double _viewStart(double progress) =>
      (progress * (1 - _viewSpan)).clamp(0.0, 1.0);

  double _viewEnd(double progress) =>
      (_viewStart(progress) + _viewSpan).clamp(0.0, 1.0);

  double _viewCenter(double progress) =>
      (_viewStart(progress) + _viewEnd(progress)) / 2;

  int _unitAt(double center) => widget.unitForSpan(_viewSpan, center);

  @override
  void didUpdateWidget(covariant GalleryScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && oldWidget.position != widget.position) {
      _showRailSoon();
    }
  }

  @override
  void dispose() {
    _blockSwipe(false);
    _releaseAllArenas();
    _hideRailTimer?.cancel();
    _railDrag?.cancel();
    super.dispose();
  }

  /// 스크롤이 움직일 때 전체 UI를 보이고, 마지막 이동 후 설정 시간에 숨긴다.
  void _showRailSoon({bool force = false}) {
    _hideRailTimer?.cancel();
    final int seconds = SettingsStore.instance.scrubberHandleSeconds;
    if (!_railVisible && mounted) setState(() => _railVisible = true);
    final int durationMs = seconds == 0 ? (force ? 1200 : 180) : seconds * 1000;
    _hideRailTimer = Timer(Duration(milliseconds: durationMs), () {
      if (mounted && !_dragging && _railDrag == null) {
        setState(() => _railVisible = false);
      }
    });
  }

  /// 탭 좌우 스와이프 잠금을 알린다(스크러버를 잡는 동안 탭이 넘어가지 않게).
  void _blockSwipe(bool v) => widget.onSwipeBlock?.call(v);

  void _startRailDrag(DragStartDetails details) {
    // 손잡이를 잡고 있으면 레일 드래그는 하지 않는다(같은 손가락 이중 조작 방지).
    if (_dragging) return;
    _blockSwipe(true);
    // 우리 드래그가 인정됐다: 잡아 둔 아레나를 풀어 준다.
    _releaseAllArenas();
    final ScrollController? controller = widget.railScrollController;
    if (controller == null || !controller.hasClients) return;
    final ScrollPosition position = controller.position;
    if (!position.hasContentDimensions) return;
    _railDrag = position.drag(details, () => _railDrag = null);
    _showRailSoon();
  }

  void _updateRailDrag(DragUpdateDetails details) {
    if (_dragging) return;
    _railDrag?.update(details);
    _showRailSoon();
  }

  void _endRailDrag(DragEndDetails details) {
    if (_dragging) return;
    _blockSwipe(false);
    _releaseAllArenas();
    final Drag? drag = _railDrag;
    _railDrag = null;
    drag?.end(details);
    _showRailSoon();
  }

  void _cancelRailDrag() {
    if (_dragging) return;
    _blockSwipe(false);
    _releaseAllArenas();
    final Drag? drag = _railDrag;
    _railDrag = null;
    drag?.cancel();
    _showRailSoon();
  }

  Offset _toLocal(Offset global) {
    final RenderBox box =
        _stackKey.currentContext!.findRenderObject()! as RenderBox;
    return box.globalToLocal(global);
  }

  /// 핸들 드래그 시작: 지금 위치에서 출발해 **이동량을 누적**한다.
  ///
  /// 기준점(anchor) 방식이 아니라 증분 방식이라, 축에 수직으로 움직여 감도만
  /// 바뀔 때는 진행도가 흔들리지 않는다.
  void _startPanAt(Offset global) {
    final Offset local = _toLocal(global);
    _dragSensitivity = _sensitivityAt(global);
    _dragY = widget.axis == Axis.vertical ? local.dy : local.dx;
    _target = widget.position.clamp(0.0, 1.0);
    _dragging = true;
    _railVisible = true;
    _hideRailTimer?.cancel();
    widget.onDragStart?.call();
  }

  /// 세로는 X축, 가로는 Y축 위치로 최소/최대 감도 구간을 고른다.
  double _sensitivityAt(Offset global) {
    final bool vertical = widget.axis == Axis.vertical;
    final double dimension = vertical ? _screenWidth : _screenHeight;
    final double coordinate = vertical ? global.dx : global.dy;
    return scrubberSensitivityAt(
      coordinateFraction: coordinate / (dimension <= 0 ? 1 : dimension),
      edgeZoneFraction: SettingsStore.instance.scrubberEdgeZonePercent / 100,
      minSensitivityFraction:
          SettingsStore.instance.scrubberMinSensitivityPercent / 100,
      curve: ScrubberCurve
          .values[SettingsStore.instance.scrubberCurveIndex.clamp(0, 2)],
      ignoreEdgeZone: SettingsStore.instance.scrubberIgnoreEdgeZone,
    );
  }

  String _sensitivityLabel() {
    final double percent = _dragSensitivity * 100;
    final int digits = percent < 1 ? 2 : (percent < 10 ? 1 : 0);
    return '${percent.toStringAsFixed(digits)}% 감도';
  }

  /// 손가락 이동을 누적한다. 축 방향 이동만 진행도를 바꾸고, 축에 수직인
  /// 이동은 감도(그리고 라벨 위치)만 바꾼다.
  void _updatePanAt(Offset delta, Offset global, Size size) {
    if (!_dragging) return;
    final Offset local = _toLocal(global);
    final double sensitivity = _sensitivityAt(global);
    final double along = widget.axis == Axis.vertical ? delta.dy : delta.dx;
    // 진행도는 0~1 비율이므로 레일 길이로 나눈다(끝에서 끝 = 전체 이동).
    final double railExtent = widget.axis == Axis.vertical
        ? size.height
        : size.width;
    final double step = scrubberProgressDelta(
      alongDelta: along,
      railExtent: railExtent,
      sensitivity: sensitivity,
    );
    final double target = (_target + step).clamp(0.0, 1.0);
    setState(() {
      _railVisible = true;
      _dragY = widget.axis == Axis.vertical ? local.dy : local.dx;
      _target = target;
      _dragSensitivity = sensitivity;
    });
    if (step != 0) widget.onJump(target);
  }

  void _endPan() {
    if (!mounted) return;
    setState(() {
      _dragging = false;
      _railVisible = true;
    });
    _showRailSoon();
    widget.onDragEnd?.call();
  }

  /// 손잡이 드래그: 제스처 인식기 대신 원시 포인터로 받는다.
  ///
  /// 인식기(pan)는 아레나 경쟁에서 밀리거나 리빌드로 위젯이 다시 만들어지면
  /// 도중에 취소된다(손잡이를 잡아도 조금만 움직이고 끊기는 원인).
  /// 포인터 리스너는 손가락이 떨어질 때까지 계속 이벤트를 받으므로 끊기지 않는다.
  Widget _dragHandle({required Size size, required Widget child}) => Listener(
    key: const Key('gallery_scrubber_handle'),
    behavior: HitTestBehavior.opaque,
    onPointerDown: (PointerDownEvent e) {
      // 그리드 스크롤이 같은 포인터를 가져가지 못하게 잠깐 붙잡는다.
      GestureBinding.instance.gestureArena.hold(e.pointer);
      _heldPointers.add(e.pointer);
      _handlePointer = e.pointer;
      _blockSwipe(true);
      _startPanAt(e.position);
    },
    onPointerMove: (PointerMoveEvent e) {
      if (e.pointer != _handlePointer) return;
      _updatePanAt(e.delta, e.position, size);
    },
    onPointerUp: (PointerUpEvent e) {
      if (e.pointer != _handlePointer) return;
      _handlePointer = null;
      _releaseArena(e.pointer);
      _endPan();
      _blockSwipe(false);
    },
    onPointerCancel: (PointerCancelEvent e) {
      if (e.pointer != _handlePointer) return;
      _handlePointer = null;
      _releaseArena(e.pointer);
      _endPan();
      _blockSwipe(false);
    },
    child: child,
  );

  /// 아레나를 잡아 둔 포인터(레일에서 시작한 드래그가 그리드에 뺏기지 않게).
  final Set<int> _heldPointers = <int>{};

  /// 지금 손잡이를 잡고 있는 포인터.
  int? _handlePointer;

  void _holdArena(PointerDownEvent e) {
    // translucent라 그리드 스크롤도 같은 포인터를 노린다. 잠깐 붙잡아 두고
    // 우리 드래그가 인정되면 풀어 준다(안 잡으면 첫 드래그가 중간에 뺏긴다).
    GestureBinding.instance.gestureArena.hold(e.pointer);
    _heldPointers.add(e.pointer);
  }

  void _releaseArena(int pointer) {
    if (_heldPointers.remove(pointer)) {
      GestureBinding.instance.gestureArena.release(pointer);
    }
  }

  void _releaseAllArenas() {
    for (final int p in _heldPointers.toList()) {
      GestureBinding.instance.gestureArena.release(p);
    }
    _heldPointers.clear();
  }

  Widget _railGesture({required Widget child}) => Listener(
    onPointerDown: _holdArena,
    onPointerUp: (PointerUpEvent e) => _releaseArena(e.pointer),
    onPointerCancel: (PointerCancelEvent e) => _releaseArena(e.pointer),
    child: GestureDetector(
    // 탭은 아래(그리드 항목)로 통과시키고, 끌기만 여기서 받는다.
    behavior: HitTestBehavior.translucent,
    key: const Key('gallery_scrubber_track'),
    onVerticalDragStart: widget.axis == Axis.vertical ? _startRailDrag : null,
    onVerticalDragUpdate: widget.axis == Axis.vertical ? _updateRailDrag : null,
    onVerticalDragEnd: widget.axis == Axis.vertical ? _endRailDrag : null,
    onVerticalDragCancel: widget.axis == Axis.vertical ? _cancelRailDrag : null,
    onHorizontalDragStart: widget.axis == Axis.horizontal
        ? _startRailDrag
        : null,
    onHorizontalDragUpdate: widget.axis == Axis.horizontal
        ? _updateRailDrag
        : null,
    onHorizontalDragEnd: widget.axis == Axis.horizontal ? _endRailDrag : null,
    onHorizontalDragCancel: widget.axis == Axis.horizontal
        ? _cancelRailDrag
        : null,
    child: child,
    ),
  );

  int _tickLabelStride(int count) => (count / 8).ceil().clamp(1, 72);

  Widget _tickLabel(String label) => Container(
    constraints: const BoxConstraints(maxWidth: 88),
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.68),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 9,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _buildHorizontal(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double trackStart = 6;
        _screenWidth = MediaQuery.sizeOf(context).width;
        _screenHeight = MediaQuery.sizeOf(context).height;
        final double trackLength = (constraints.maxWidth - 12).clamp(
          1.0,
          double.infinity,
        );
        final double progress = (_dragging ? _target : widget.position).clamp(
          0.0,
          1.0,
        );
        final double from = _viewStart(progress);
        final double to = _viewEnd(progress);
        final double center = (from + to) / 2;
        final double handleX = _dragging
            ? _dragY
            : trackStart + center * trackLength;
        final int unit = _unitAt(center);
        final List<ScrubberMark> marks = widget.ticksFor(unit, from, to);
        final int labelStride = _tickLabelStride(marks.length);
        final double handleLength = (constraints.maxHeight * 0.72)
            .clamp(120.0, 180.0)
            .toDouble();
        final Size size = constraints.biggest;

        return Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: <Widget>[
            if (_railVisible || _dragging)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 26,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.transparent,
                          Theme.of(context).colorScheme.surface
                              .withValues(alpha: 0.10),
                          Theme.of(context).colorScheme.surface
                              .withValues(alpha: 0.34),
                        ],
                        stops: const <double>[0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: Stack(
                  children: <Widget>[
                    if (_dragging) ...<Widget>[
                      Positioned(
                        left: trackStart,
                        right: trackStart,
                        bottom: 5,
                        height: 4,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Positioned(
                        left: trackStart + from * trackLength,
                        bottom: 5,
                        width: ((to - from).clamp(0.02, 1.0)) * trackLength,
                        height: 4,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Positioned(
                        left: trackStart + center * trackLength - 4,
                        bottom: 3,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_dragging)
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(
                    children: <Widget>[
                      for (int i = 0; i < marks.length && i < 72; i++)
                        Positioned(
                          left:
                              trackStart + marks[i].fraction * trackLength - 40,
                          bottom: 8,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (i % labelStride == 0)
                                _tickLabel(marks[i].label),
                              const SizedBox(height: 4),
                              Container(
                                width: 1.5,
                                height: i % labelStride == 0 ? 22 : 12,
                                color: Colors.white70,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (_railVisible || _dragging)
              Positioned(
                left: trackStart,
                right: trackStart,
                bottom: 0,
                height: 48,
                child: _railGesture(child: const SizedBox.expand()),
              ),
            if (_railVisible || _dragging)
              Positioned(
                left: (handleX - 28).clamp(0.0, constraints.maxWidth - 56),
                bottom: 8,
                child: _dragHandle(
                  size: size,
                  child: SizedBox(
                    width: 56,
                    height: handleLength,
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: <Widget>[
                        if (_railVisible || _dragging)
                          Container(
                            width: 54,
                            height: 34,
                            decoration: BoxDecoration(
                              color: const Color(0xFF06272B),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.white24),
                              boxShadow: kScrubberShadow,
                            ),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: GestureDetector(
                                    key: const Key('scrubber_step_backward'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => widget.onStep(-1),
                                    child: const Icon(
                                      Icons.keyboard_arrow_left,
                                      size: 17,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: GestureDetector(
                                    key: const Key('scrubber_step_forward'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => widget.onStep(1),
                                    child: const Icon(
                                      Icons.keyboard_arrow_right,
                                      size: 17,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Container(
                            width: 32,
                            height: 8,
                            decoration: BoxDecoration(
                              color: Colors.white70,
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: kScrubberShadow,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_dragging)
              Positioned(
                left: (_dragY - 60).clamp(4.0, constraints.maxWidth - 124),
                bottom: 26,
                child: IgnorePointer(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 120),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: kScrubberChipShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          widget.labelFor(_viewCenter(_target), unit),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _sensitivityLabel(),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_dragging || _railVisible)
              Positioned(
                left: 12,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: kScrubberChipShadow,
                    ),
                    child: Text(
                      '화면 범위 ${(100 * _viewSpan).round()}% · ${widget.unitLabels[unit]}',
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.axis == Axis.horizontal) return _buildHorizontal(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double trackTop = 6;
        _screenWidth = MediaQuery.sizeOf(context).width;
        _screenHeight = MediaQuery.sizeOf(context).height;
        final double trackHeight = (constraints.maxHeight - 12).clamp(
          1.0,
          double.infinity,
        );
        final double progress = (_dragging ? _target : widget.position).clamp(
          0.0,
          1.0,
        );
        final double from = _viewStart(progress);
        final double to = _viewEnd(progress);
        final double center = (from + to) / 2;
        final double handleY = _dragging
            ? _dragY
            : trackTop + center * trackHeight;
        final int unit = _unitAt(center);
        final List<ScrubberMark> dynamicTicks = widget.ticksFor(unit, from, to);
        final int tickLabelStride = _tickLabelStride(dynamicTicks.length);
        const double handleWidth = 56;

        return Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: <Widget>[
            if (_railVisible || _dragging)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 26,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: <Color>[
                          Colors.transparent,
                          Theme.of(context).colorScheme.surface
                              .withValues(alpha: 0.10),
                          Theme.of(context).colorScheme.surface
                              .withValues(alpha: 0.34),
                        ],
                        stops: const <double>[0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: Stack(
                  children: <Widget>[
                    if (_dragging) ...<Widget>[
                      Positioned(
                        right: 5,
                        top: trackTop,
                        height: trackHeight,
                        child: Container(
                          width: 4,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 5,
                        top: trackTop + from * trackHeight,
                        height: ((to - from).clamp(0.02, 1.0)) * trackHeight,
                        child: Container(
                          width: 4,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 3,
                        top: trackTop + center * trackHeight - 4,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_dragging)
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(
                    children: <Widget>[
                      for (int i = 0; i < dynamicTicks.length && i < 72; i++)
                        Positioned(
                          right: 8,
                          top:
                              trackTop + dynamicTicks[i].fraction * trackHeight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (i % tickLabelStride == 0)
                                _tickLabel(dynamicTicks[i].label),
                              const SizedBox(width: 4),
                              Container(
                                width: i % tickLabelStride == 0 ? 22 : 12,
                                height: 1.5,
                                color: Colors.white70,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (_railVisible || _dragging)
              Positioned(
                right: 0,
                top: trackTop,
                bottom: trackTop,
                width: 48,
                child: _railGesture(child: const SizedBox.expand()),
              ),
            if (_railVisible || _dragging)
              Positioned(
                right: 8,
                top: (handleY - 28).clamp(0.0, constraints.maxHeight - 56),
                child: _dragHandle(
                  size: constraints.biggest,
                  child: SizedBox(
                    width: handleWidth,
                    height: 56,
                    child: Stack(
                      alignment: Alignment.centerRight,
                      children: <Widget>[
                        if (_railVisible || _dragging)
                          Container(
                            width: 34,
                            height: 54,
                            decoration: BoxDecoration(
                              color: const Color(0xFF06272B),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.white24),
                              boxShadow: kScrubberShadow,
                            ),
                            child: Column(
                              children: <Widget>[
                                Expanded(
                                  child: GestureDetector(
                                    key: const Key('scrubber_step_backward'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => widget.onStep(-1),
                                    child: const Center(
                                      child: Icon(
                                        Icons.keyboard_arrow_up,
                                        size: 17,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: GestureDetector(
                                    key: const Key('scrubber_step_forward'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => widget.onStep(1),
                                    child: const Center(
                                      child: Icon(
                                        Icons.keyboard_arrow_down,
                                        size: 17,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Container(
                            width: 8,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Colors.white70,
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: kScrubberShadow,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_dragging)
              Positioned(
                right: 58,
                top: (_dragY - 46).clamp(0.0, constraints.maxHeight - 42),
                child: IgnorePointer(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: kScrubberChipShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          widget.labelFor(_viewCenter(_target), unit),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _sensitivityLabel(),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_dragging || _railVisible)
              Positioned(
                right: 50,
                bottom: 12,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: kScrubberChipShadow,
                    ),
                    child: Text(
                      '화면 범위 ${(100 * _viewSpan).round()}% · ${widget.unitLabels[unit]}',
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
