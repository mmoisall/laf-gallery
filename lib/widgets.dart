import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// 첫 레이아웃 전에는 [ScrollPosition]이 콘텐츠 크기를 모르므로
/// `maxScrollExtent` 접근이 예외를 던진다. 그 경우 0을 돌려준다.
double safeMaxScrollExtent(ScrollController controller) {
  if (!controller.hasClients) return 0;
  final ScrollPosition position = controller.position;
  return position.hasContentDimensions ? position.maxScrollExtent : 0;
}

/// 미리보기 스트립을 손에서 뗀 뒤 관성으로 더 굴러가는 시간(초).
///
/// 뗀 속도(칸/초)에 곱해 더 갈 칸 수를 정한다.
const double kStripCoastSeconds = 0.30;

/// 밀도(열 수)에 맞는 썸네일 요청 크기(px).
///
/// 1~2열처럼 타일이 클 때는 화면 픽셀보다 크게 요청해 원본에 가깝게 보여주고,
/// 3열 이상은 기존 그리드 썸네일 크기를 쓴다.
int thumbPixelSize({
  required double logicalTileExtent,
  required double devicePixelRatio,
  required int columns,
  int baseTilePx = 300,
  int maxTilePx = 2048,
}) {
  if (columns > 2) return baseTilePx;
  final double px = logicalTileExtent * devicePixelRatio * 2;
  return px.round().clamp(baseTilePx, maxTilePx);
}

/// 스크롤 방향에 따라 상·하단 영역(앱바/하단바)을 감추고 보여준다.
///
/// 사용자가 직접 미는 스크롤(드래그·관성)만 반영하므로 스크러버 점프
/// (`jumpTo`)에는 영향을 받지 않는다.
class ScrollChromeController extends ChangeNotifier {
  static const double _threshold = 24;

  bool _visible = true;
  double _accum = 0;

  /// 탭 좌우 스와이프를 잠글지(스크러버를 잡고 있는 동안 등).
  bool _swipeBlocked = false;
  bool get swipeBlocked => _swipeBlocked;

  /// 탭 스와이프 잠금을 켜고 끈다.
  void setSwipeBlocked(bool v) {
    if (_swipeBlocked == v) return;
    _swipeBlocked = v;
    notifyListeners();
  }

  bool get visible => _visible;

  /// 사용자 스크롤 알림을 반영한다. 처리했으면 true.
  bool handle(ScrollNotification n) {
    if (n is ScrollEndNotification) {
      _accum = 0;
      return false;
    }
    if (n is! ScrollUpdateNotification) return false;
    applyScroll(
      n.scrollDelta ?? 0,
      userDriven: n.dragDetails != null,
      atTop: n.metrics.pixels <= 0,
    );
    return false;
  }

  /// 스크롤 델타를 반영한다.
  ///
  /// [userDriven]이 false면(=스크러버 점프 등 프로그램적 이동) 상태를 바꾸지
  /// 않고, [atTop]이면 항상 보이게 한다. 아래로 스크롤하면 감추고 위로
  /// 스크롤하면 다시 보여준다.
  void applyScroll(
    double delta, {
    required bool userDriven,
    required bool atTop,
  }) {
    if (!userDriven) return;
    if (atTop) {
      _accum = 0;
      if (!_visible) _set(true);
      return;
    }
    _accum += delta;
    if (_accum > _threshold && _visible) {
      _set(false);
    } else if (_accum < -_threshold && !_visible) {
      _set(true);
    }
  }

  void _set(bool v) {
    _visible = v;
    _accum = 0;
    notifyListeners();
  }

  /// 검색·선택 등 고정이 필요한 상태에서 강제로 보여준다.
  void show() {
    if (_visible) return;
    _set(true);
  }
}

class GradientThumb extends StatelessWidget {
  final int palette;
  final IconData icon;
  final String? label;
  final BorderRadius radius;
  final double? iconSize;

  const GradientThumb({
    super.key,
    required this.palette,
    this.icon = Icons.image_rounded,
    this.label,
    this.radius = const BorderRadius.all(Radius.circular(14)),
    this.iconSize,
  });

  @override
  Widget build(BuildContext context) {
    final List<Color> colors = paletteAt(palette);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Center(
            child: Icon(
              icon,
              color: Colors.white.withValues(alpha: 0.85),
              size: iconSize ?? 28,
            ),
          ),
          if (label != null)
            Positioned(
              left: 6,
              right: 6,
              bottom: 6,
              child: Text(
                label!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class KindBadge extends StatelessWidget {
  final String kind;

  const KindBadge({super.key, required this.kind});

  @override
  Widget build(BuildContext context) {
    final Color color = switch (kind.toLowerCase()) {
      'pdf' => const Color(0xFFE53935),
      'cbr' || 'rar' => const Color(0xFF8E24AA),
      'cbz' || 'zip' => const Color(0xFF1E88E5),
      _ => Colors.grey,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        kind.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? trailing;

  const SectionHeader({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// 두 손가락 스케일만 감지해 배율을 전달한다(한 손가락 스크롤/탭은 통과).
///
/// 두 번째 포인터가 내려오면 제스처를 가로채고, 이후 이동마다
/// 직전 두 포인터 거리에 대한 비율(<1 축소, >1 확대)을 [onScale]로 보낸다.
class TwoFingerPinchHost extends StatelessWidget {
  final Widget child;
  final ValueChanged<double> onScale;

  /// 빈 영역에서도 핀치를 받으려면 [HitTestBehavior.opaque]로 둔다.
  final HitTestBehavior behavior;

  const TwoFingerPinchHost({
    super.key,
    required this.child,
    required this.onScale,
    this.behavior = HitTestBehavior.deferToChild,
  });

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: behavior,
      gestures: <Type, GestureRecognizerFactory>{
        TwoFingerScaleRecognizer:
            GestureRecognizerFactoryWithHandlers<TwoFingerScaleRecognizer>(
          () => TwoFingerScaleRecognizer(debugOwner: this),
          (TwoFingerScaleRecognizer instance) {
            instance.onScale = onScale;
          },
        ),
      },
      child: child,
    );
  }
}

/// [TwoFingerPinchHost]가 쓰는 인식기. 두 포인터 이상일 때만 거리 비율을 낸다.
class TwoFingerScaleRecognizer extends OneSequenceGestureRecognizer {
  TwoFingerScaleRecognizer({super.debugOwner});

  final Map<int, Offset> _points = <int, Offset>{};
  double _previousDistance = 0;
  ValueChanged<double>? onScale;

  double _distance() {
    if (_points.length < 2) return 0;
    final Iterator<Offset> it = _points.values.iterator;
    it.moveNext();
    final Offset a = it.current;
    it.moveNext();
    return (a - it.current).distance;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    _points[event.pointer] = event.position;
    if (_points.length == 2) {
      _previousDistance = _distance();
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && _points.containsKey(event.pointer)) {
      _points[event.pointer] = event.position;
      final double distance = _distance();
      if (_points.length >= 2 && _previousDistance > 0 && distance > 0) {
        onScale?.call(distance / _previousDistance);
      }
      if (distance > 0) _previousDistance = distance;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _points.remove(event.pointer);
      if (_points.length < 2) _previousDistance = 0;
    }
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _points.clear();
    _previousDistance = 0;
  }

  @override
  String get debugDescription => 'two finger pinch';
}
