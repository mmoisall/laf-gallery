import 'dart:async';

import 'package:flutter/material.dart';

import '../data/settings_store.dart';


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
  required Axis axis,
  required BuildContext context,
  required Widget child,
}) {
  final MediaQueryData mq = MediaQuery.of(context);
  const double reservedBottom = 80;
  final double reservedTop =
      mq.padding.top + kToolbarHeight + kTextTabBarHeight;
  if (axis == Axis.horizontal) {
    return Positioned(
      left: 0,
      right: 0,
      height: 200,
      bottom: reservedBottom,
      child: child,
    );
  }
  final double extent = (mq.size.height - reservedTop - reservedBottom)
      .clamp(120.0, mq.size.height)
      .toDouble();
  return Positioned(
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

/// 단위를 골랐을 때 한 번의 드래그가 훑는 스크롤 범위(0~1)를 돌려준다.
typedef ScrubberSpanForUnit = double Function(int unit, double center);

/// [from]~[to] 구간에 그릴 눈금 목록을 만든다.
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
  final ScrubberSpanForUnit spanForUnit;
  final ScrubberTicksBuilder ticksFor;

  /// 드래그로 고른 새 위치(0~1).
  final ValueChanged<double> onJump;

  /// 화살표를 누르면 한 화면씩 이동한다(-1=위/왼쪽, 1=아래/오른쪽).
  final ValueChanged<int> onStep;

  /// 레일 위 스와이프가 목록을 상대 이동시킬 양(px).
  final ValueChanged<double>? onRailScrollDelta;

  final VoidCallback? onDragStart;
  final VoidCallback? onDragEnd;

  const GalleryScrubber({
    super.key,
    required this.axis,
    required this.position,
    required this.minSpan,
    required this.unitLabels,
    required this.labelFor,
    required this.unitForSpan,
    required this.spanForUnit,
    required this.ticksFor,
    required this.onJump,
    required this.onStep,
    this.onRailScrollDelta,
    this.onDragStart,
    this.onDragEnd,
  });

  @override
  State<GalleryScrubber> createState() => _GalleryScrubberState();
}

class _GalleryScrubberState extends State<GalleryScrubber> {
  final GlobalKey _stackKey = GlobalKey();
  bool _dragging = false;

  /// 드래그 이동량 스케일(단위 순환으로 바뀜). 화면에 보이는 창과는 별개다.
  double _dragSpan = 1;
  double _anchorValue = 0;
  double _anchorFraction = 0.5;
  double _dragY = 0;
  double _target = 0;
  int _unitOverride = -1;
  bool _railVisible = false;
  double _screenWidth = 0;
  Timer? _hideRailTimer;

  /// 화면에 보이는(뷰포트) 범위. 파란 범위 표시와 눈금 창에 쓴다.
  double get _viewSpan => widget.minSpan.clamp(0.0, 1.0);

  int _unitAt(double center) => _unitOverride >= 0
      ? _unitOverride
      : widget.unitForSpan(_viewSpan, center);

  @override
  void initState() {
    super.initState();
    // 기본 감도는 1:1(전체 범위)이고, 설정 비율이 여기에 곱해진다.
    _dragSpan = 1;
  }

  @override
  void didUpdateWidget(covariant GalleryScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && oldWidget.position != widget.position) {
      _showRailSoon();
    }
  }

  @override
  void dispose() {
    _hideRailTimer?.cancel();
    super.dispose();
  }

  /// 스크롤/레일 탭 후 설정 시간 동안 핸들과 조작 버튼을 강조한다.
  void _showRailSoon({bool force = false}) {
    _hideRailTimer?.cancel();
    final int seconds = SettingsStore.instance.scrubberHandleSeconds;
    if (seconds <= 0 && !force) {
      if (_railVisible && mounted) setState(() => _railVisible = false);
      return;
    }
    if (!_railVisible && mounted) setState(() => _railVisible = true);
    final int durationMs = force && seconds <= 0 ? 1500 : seconds * 1000;
    _hideRailTimer = Timer(Duration(milliseconds: durationMs), () {
      if (mounted) setState(() => _railVisible = false);
    });
  }

  Offset _toLocal(Offset global) {
    final RenderBox box =
        _stackKey.currentContext!.findRenderObject()! as RenderBox;
    return box.globalToLocal(global);
  }

  double _fractionAt(Offset global, Size size) {
    final Offset local = _toLocal(global);
    final double length =
        (widget.axis == Axis.vertical ? size.height : size.width) - 12;
    final double coordinate = widget.axis == Axis.vertical
        ? local.dy
        : local.dx;
    return ((coordinate - 6) / length.clamp(1.0, double.infinity)).clamp(
      0.0,
      1.0,
    );
  }

  /// 핸들 드래그의 기준 위치를 잡는다(아직 레일/목록은 움직이지 않는다).
  void _startPanAt(Offset global, Size size) {
    final Offset local = _toLocal(global);
    _anchorFraction = _fractionAt(global, size);
    _anchorValue = widget.position;
    _dragY = widget.axis == Axis.vertical ? local.dy : local.dx;
    _target = _anchorValue;
    _dragging = true;
    _railVisible = true;
    _unitOverride = -1;
    _hideRailTimer?.cancel();
    widget.onDragStart?.call();
  }

  /// 화면 오른쪽 15% = 100%, 왼쪽 15% = 설정된 최소 감도, 그 사이는 선형.
  double _sensitivityAt(double globalX) {
    final double width = _screenWidth <= 0 ? 1 : _screenWidth;
    final double min = SettingsStore.instance.scrubberMinSensitivity / 100.0;
    final double t = (globalX / width).clamp(0.0, 1.0);
    if (t >= 0.85) return 1.0;
    if (t <= 0.15) return min;
    return min + (1.0 - min) * ((t - 0.15) / 0.7);
  }

  void _updatePanAt(Offset global, Size size) {
    if (!_dragging) return;
    final Offset local = _toLocal(global);
    final double fraction = _fractionAt(global, size);
    final double sensitivity = _sensitivityAt(global.dx);
    final double span = _dragSpan.clamp(widget.minSpan.clamp(0.0, 1.0), 1.0);
    final double target =
        (_anchorValue + (fraction - _anchorFraction) * span * sensitivity)
            .clamp(0.0, 1.0);
    setState(() {
      _railVisible = true;
      _dragY = widget.axis == Axis.vertical ? local.dy : local.dx;
      _target = target;
    });
    widget.onJump(target);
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

  void _cycleUnit() {
    final int next = (_unitAt(widget.position) + 1) % widget.unitLabels.length;
    setState(() {
      _unitOverride = next;
      _dragSpan = widget
          .spanForUnit(next, widget.position)
          .clamp(widget.minSpan.clamp(0.0, 1.0), 1.0);
      _railVisible = true;
    });
    _showRailSoon();
  }

  Widget _dragHandle({required Size size, required Widget child}) =>
      GestureDetector(
        key: const Key('gallery_scrubber_handle'),
        behavior: HitTestBehavior.opaque,
        onPanStart: (DragStartDetails d) => _startPanAt(d.globalPosition, size),
        onPanUpdate: (DragUpdateDetails d) =>
            _updatePanAt(d.globalPosition, size),
        onPanEnd: (DragEndDetails _) => _endPan(),
        onPanCancel: _endPan,
        child: child,
      );

  Widget _railGesture({required Widget child}) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    key: const Key('gallery_scrubber_track'),
    onTap: () => _showRailSoon(force: true),
    onVerticalDragUpdate:
        widget.axis == Axis.vertical && widget.onRailScrollDelta != null
        ? (DragUpdateDetails d) => widget.onRailScrollDelta!.call(-d.delta.dy)
        : null,
    onHorizontalDragUpdate:
        widget.axis == Axis.horizontal && widget.onRailScrollDelta != null
        ? (DragUpdateDetails d) => widget.onRailScrollDelta!.call(-d.delta.dx)
        : null,
    child: child,
  );

  Widget _buildHorizontal(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double trackStart = 6;
        _screenWidth = MediaQuery.sizeOf(context).width;
        final double trackLength = (constraints.maxWidth - 12).clamp(
          1.0,
          double.infinity,
        );
        final double position = (_dragging ? _target : widget.position).clamp(
          0.0,
          1.0,
        );
        final double handleX = _dragging
            ? _dragY
            : trackStart + widget.position.clamp(0.0, 1.0) * trackLength;
        final double center = position;
        final double from = (center - _viewSpan / 2).clamp(0.0, 1.0);
        final double to = (center + _viewSpan / 2).clamp(0.0, 1.0);
        final int unit = _unitAt(center);
        final List<ScrubberMark> marks = widget.ticksFor(unit, from, to);
        final double handleLength = (constraints.maxHeight * 0.72)
            .clamp(120.0, 180.0)
            .toDouble();
        final Size size = constraints.biggest;

        return Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: <Widget>[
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
                        left: trackStart + position * trackLength - 4,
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
                              trackStart +
                              (0.5 + (marks[i].fraction - center) / _viewSpan) *
                                  trackLength,
                          bottom: 8,
                          child: Container(
                            width: 1.5,
                            height: i % 4 == 0 ? 22 : 12,
                            color: Colors.white60,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Positioned(
              left: trackStart,
              right: trackStart,
              bottom: 0,
              height: 48,
              child: _railGesture(child: const SizedBox.expand()),
            ),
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
                    child: Text(
                      widget.labelFor(_target, unit),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (_dragging || _railVisible)
              Positioned(
                left: 12,
                bottom: 8,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _cycleUnit,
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
                      '단위 · ${widget.unitLabels[unit]}',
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
        final double trackHeight = (constraints.maxHeight - 12).clamp(
          1.0,
          double.infinity,
        );
        final double position = (_dragging ? _target : widget.position).clamp(
          0.0,
          1.0,
        );
        final double handleY = _dragging
            ? _dragY
            : trackTop + widget.position.clamp(0.0, 1.0) * trackHeight;
        final double center = position;
        final double from = (center - _viewSpan / 2).clamp(0.0, 1.0);
        final double to = (center + _viewSpan / 2).clamp(0.0, 1.0);
        final int unit = _unitAt(center);
        final List<ScrubberMark> dynamicTicks = widget.ticksFor(unit, from, to);
        const double handleWidth = 56;

        return Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: <Widget>[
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
                        top: trackTop + position * trackHeight - 4,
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
                              trackTop +
                              (0.5 +
                                      (dynamicTicks[i].fraction - center) /
                                          _viewSpan) *
                                  trackHeight,
                          child: Container(
                            width: i % 4 == 0 ? 22 : 12,
                            height: 1.5,
                            color: Colors.white60,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Positioned(
              right: 0,
              top: trackTop,
              bottom: trackTop,
              width: 48,
              child: _railGesture(child: const SizedBox.expand()),
            ),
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
                right: 16,
                top: (_dragY - 46).clamp(0.0, constraints.maxHeight - 30),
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
                    child: Text(
                      widget.labelFor(_target, unit),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (_dragging || _railVisible)
              Positioned(
                right: 50,
                bottom: 12,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _cycleUnit,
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
                      '단위 · ${widget.unitLabels[unit]}',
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
