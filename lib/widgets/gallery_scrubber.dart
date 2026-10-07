import 'dart:async';

import 'package:flutter/material.dart';

import '../data/settings_store.dart';
import 'hold_drag_handle.dart';

/// 스크러버 손잡이를 잡으려면 이만큼 눌러야 한다(스치는 터치로 점프 방지).
const Duration kScrubberHold = Duration(milliseconds: 300);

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

/// 스크러버 레일 위치(세로 스크롤=오른쪽, 가로 스크롤=아래).
///
/// 상·하단 영역이 스크롤로 접혀도 화면에서의 위치와 길이가 변하지 않도록
/// 앱바·탭바·하단바가 보이는 상태의 좌표를 기준으로 고정한다.
Widget scrubberHost({
  required Axis axis,
  required BuildContext context,
  required bool chromeVisible,
  required Widget child,
}) {
  if (axis != Axis.vertical) {
    return Positioned(
      left: 0,
      right: 0,
      height: 200,
      bottom: 0,
      child: child,
    );
  }
  final MediaQueryData mq = MediaQuery.of(context);
  const double reservedBottom = 80;
  final double reservedTop =
      mq.padding.top + kToolbarHeight + kTextTabBarHeight;
  final double extent = (mq.size.height - reservedTop - reservedBottom)
      .clamp(120.0, mq.size.height)
      .toDouble();
  return Positioned(
    // 크롬이 접히면 body가 위로 올라가므로 그만큼 내려 화면 위치를 유지한다.
    top: chromeVisible ? 0 : reservedTop,
    right: 0,
    width: 200,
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
    int unit, double from, double to);

/// 스크러버 레일에 찍는 눈금 하나(위치 + 이름).
class ScrubberMark {
  final double fraction;
  final String label;

  const ScrubberMark(this.fraction, this.label);
}

/// 스크롤 위치를 손잡이로 훑어 빠르게 이동하는 공용 스크러버.
///
/// 사진 갤러리(기기 사진)와 탐색기 갤러리모드가 같은 위젯을 쓴다.
/// 핸들을 [kScrubberHold]만큼 눌러 잡은 뒤에만 드래그가 시작되고, 드래그 중에는
/// [onJump]로 대상 위치를 알려 준다(부모가 그 비율로 스크롤을 옮긴다).
/// 손잡이 표시 시간은 `SettingsStore.scrubberHandleSeconds`를 따른다.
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

  /// 손잡이 위·아래 화살표를 눌렀을 때(-1=위/왼쪽, 1=아래/오른쪽).
  final ValueChanged<int> onStep;

  /// 드래그를 잡은 순간/놓은 순간(미리보기 카드 표시 등에 쓴다).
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

  /// 스크롤/드래그 후 설정된 초 동안만 핸들을 보여준다(0초면 즉시 숨김).
  void _showRailSoon() {
    _hideRailTimer?.cancel();
    final int seconds = SettingsStore.instance.scrubberHandleSeconds;
    if (seconds <= 0) {
      if (_railVisible && mounted) setState(() => _railVisible = false);
      return;
    }
    if (!_railVisible && mounted) setState(() => _railVisible = true);
    _hideRailTimer = Timer(Duration(seconds: seconds), () {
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
    final double coordinate =
        widget.axis == Axis.vertical ? local.dy : local.dx;
    return ((coordinate - 6) / length.clamp(1.0, double.infinity))
        .clamp(0.0, 1.0);
  }

  /// 핸들을 잡았을 때만 호출된다(레일 터치로는 이동하지 않는다).
  void _startPanAt(Offset global, Size size) {
    final Offset local = _toLocal(global);
    final double fraction = _fractionAt(global, size);
    _anchorValue = widget.position;
    _anchorFraction = fraction;
    setState(() {
      _dragging = true;
      _railVisible = true;
      _unitOverride = -1;
      _target = _anchorValue;
      _dragY = widget.axis == Axis.vertical ? local.dy : local.dx;
    });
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

  Widget _buildHorizontal(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double trackStart = 6;
        _screenWidth = MediaQuery.sizeOf(context).width;
        final double trackLength =
            (constraints.maxWidth - 12).clamp(1.0, double.infinity);
        final double position =
            (_dragging ? _target : widget.position).clamp(0.0, 1.0);
        final double handleX = _dragging
            ? _dragY
            : trackStart + widget.position.clamp(0.0, 1.0) * trackLength;
        final double center = position;
        final double from = (center - _viewSpan / 2).clamp(0.0, 1.0);
        final double to = (center + _viewSpan / 2).clamp(0.0, 1.0);
        final int unit = _unitAt(center);
        final List<ScrubberMark> marks = widget.ticksFor(unit, from, to);
        final double handleLength =
            (constraints.maxHeight * 0.72).clamp(120.0, 180.0).toDouble();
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
                        Theme.of(context)
                            .colorScheme
                            .surface
                            .withValues(alpha: 0.10),
                        Theme.of(context)
                            .colorScheme
                            .surface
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
                child: Stack(children: <Widget>[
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
                ]),
              ),
            ),
            if (_dragging)
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(children: <Widget>[
                    for (int i = 0; i < marks.length && i < 72; i++)
                      Positioned(
                        left: trackStart +
                            (0.5 + (marks[i].fraction - center) / _viewSpan) *
                                trackLength,
                        bottom: 8,
                        child: Container(
                          width: 1.5,
                          height: i % 4 == 0 ? 22 : 12,
                          color: Colors.white60,
                        ),
                      ),
                  ]),
                ),
              ),
            Positioned(
              left: trackStart,
              right: trackStart,
              bottom: 8,
              height: 40,
              child: GestureDetector(
                // 레일 터치는 스크롤을 막지 않으면서 핸들만 보여준다.
                behavior: HitTestBehavior.translucent,
                onTapDown: (TapDownDetails _) => _showRailSoon(),
                child: const SizedBox.expand(),
              ),
            ),
            if (_dragging || _railVisible)
              Positioned(
                left: (handleX - 28).clamp(0.0, constraints.maxWidth - 56),
                bottom: 8,
                child: HoldDragHandle(
                  holdDelay: kScrubberHold,
                  onDoubleTap: _cycleUnit,
                  onStart: (Offset p) => _startPanAt(p, size),
                  onUpdate: (Offset p) => _updatePanAt(p, size),
                  onEnd: _endPan,
                  child: SizedBox(
                    width: 56,
                    height: handleLength,
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: <Widget>[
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
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => widget.onStep(-1),
                                  child: const Icon(Icons.keyboard_arrow_left,
                                      size: 17, color: Colors.white70),
                                ),
                              ),
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => widget.onStep(1),
                                  child: const Icon(Icons.keyboard_arrow_right,
                                      size: 17, color: Colors.white70),
                                ),
                              ),
                            ],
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
                        horizontal: 8, vertical: 4),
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
            if (_dragging)
              Positioned(
                left: 12,
                bottom: 8,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: kScrubberChipShadow,
                      ),
                      child: Text('단위 · ${widget.unitLabels[unit]}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11)),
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
        final double trackHeight =
            (constraints.maxHeight - 12).clamp(1.0, double.infinity);
        final double position =
            (_dragging ? _target : widget.position).clamp(0.0, 1.0);
        final double handleY = _dragging
            ? _dragY
            : trackTop + widget.position.clamp(0.0, 1.0) * trackHeight;
        final double center = position;
        final double from = (center - _viewSpan / 2).clamp(0.0, 1.0);
        final double to = (center + _viewSpan / 2).clamp(0.0, 1.0);
        final int unit = _unitAt(center);
        final List<ScrubberMark> dynamicTicks =
            widget.ticksFor(unit, from, to);
        final double handleWidth =
            (MediaQuery.sizeOf(context).width * 0.34).clamp(140.0, 190.0);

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
                        Theme.of(context)
                            .colorScheme
                            .surface
                            .withValues(alpha: 0.10),
                        Theme.of(context)
                            .colorScheme
                            .surface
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
                          top: trackTop +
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
              right: 10,
              top: trackTop,
              bottom: trackTop,
              width: 40,
              child: GestureDetector(
                // 레일 터치는 스크롤을 막지 않으면서 핸들만 보여준다.
                behavior: HitTestBehavior.translucent,
                onTapDown: (TapDownDetails _) => _showRailSoon(),
                child: const SizedBox.expand(),
              ),
            ),
            if (_dragging || _railVisible)
              Positioned(
                right: 8,
                top: (handleY - 28).clamp(0.0, constraints.maxHeight - 56),
                child: HoldDragHandle(
                  holdDelay: kScrubberHold,
                  onDoubleTap: _cycleUnit,
                  onStart: (Offset p) => _startPanAt(p, constraints.biggest),
                  onUpdate: (Offset p) =>
                      _updatePanAt(p, constraints.biggest),
                  onEnd: _endPan,
                  child: SizedBox(
                    width: handleWidth,
                    height: 56,
                    child: Stack(
                      alignment: Alignment.centerRight,
                      children: <Widget>[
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
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => widget.onStep(-1),
                                  child: const Center(
                                    child: Icon(Icons.keyboard_arrow_up,
                                        size: 17, color: Colors.white70),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => widget.onStep(1),
                                  child: const Center(
                                    child: Icon(Icons.keyboard_arrow_down,
                                        size: 17, color: Colors.white70),
                                  ),
                                ),
                              ),
                            ],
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
                        horizontal: 8, vertical: 4),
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
            if (_dragging)
              Positioned(
                right: 50,
                bottom: 12,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
