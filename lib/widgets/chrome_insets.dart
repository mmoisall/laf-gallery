import 'package:flutter/material.dart';

import 'shell_insets.dart';

/// 본문을 실제로 가리는 위/아래 바의 높이(본문 로컬 좌표 기준).
///
/// 화면마다 상수를 더해 계산하면 셸 탭 바·상태 표시줄·앱바가 겹쳐 이중으로
/// 빠지거나 모자란다. 그래서 레이아웃이 끝난 뒤 바와 본문의 실제 사각형으로
/// 잰 값을 쓴다.
@immutable
class ChromeInsets {
  final double top;
  final double bottom;

  const ChromeInsets(this.top, this.bottom);

  static const ChromeInsets zero = ChromeInsets(0, 0);

  bool get isZero => top <= 0 && bottom <= 0;

  EdgeInsets get padding => EdgeInsets.only(top: top, bottom: bottom);

  /// 화면 밖으로 사라진 바가 있어도 값이 음수로 뒤집히지 않게 한다.
  ChromeInsets clamped() => ChromeInsets(
    top.clamp(0.0, double.infinity).toDouble(),
    bottom.clamp(0.0, double.infinity).toDouble(),
  );

  bool almostEquals(ChromeInsets other) =>
      (top - other.top).abs() < 0.5 && (bottom - other.bottom).abs() < 0.5;

  @override
  String toString() =>
      'ChromeInsets(top: ${top.toStringAsFixed(1)}, '
      'bottom: ${bottom.toStringAsFixed(1)})';
}

/// 첫 프레임에 쓸 근사값(셸 탭 바 + 상태 표시줄 + 앱바/하단바).
///
/// 측정값이 나오기 전 한 프레임만 쓰인다.
ChromeInsets estimateChromeInsets(
  BuildContext context, {
  required double topBarHeight,
  required double bottomBarHeight,
}) {
  final MediaQueryData mq = MediaQuery.of(context);
  return ChromeInsets(
    ShellInsets.stripOf(context) + mq.padding.top + topBarHeight,
    mq.padding.bottom + bottomBarHeight,
  );
}

/// 바와 본문의 실제 사각형으로 가림 높이를 재는 도구.
///
/// [barKey]는 위 바(앱바 전체, 셸 탭 바 여백 포함), [bodyKey]는 스크롤 본문,
/// [bottomKey]는 하단 바에 단다. 숨김 애니메이션은 자식만 움직이므로
/// 크기는 그대로여서 스크롤 여백이 흔들리지 않는다.
class ChromeMetrics {
  final GlobalKey barKey = GlobalKey(debugLabel: 'chrome-bar');
  final GlobalKey bodyKey = GlobalKey(debugLabel: 'chrome-body');
  final GlobalKey bottomKey = GlobalKey(debugLabel: 'chrome-bottom');

  RenderBox? _box(GlobalKey key) {
    final RenderObject? object = key.currentContext?.findRenderObject();
    return object is RenderBox && object.hasSize ? object : null;
  }

  ChromeInsets measure(BuildContext context) {
    final RenderBox? body = _box(bodyKey);
    if (body == null) return ChromeInsets.zero;
    final Offset origin = body.localToGlobal(Offset.zero);
    final double screenHeight = MediaQuery.sizeOf(context).height;

    double top = 0;
    final RenderBox? bar = _box(barKey);
    if (bar != null) top = bar.size.height - origin.dy;

    double bottom = 0;
    final RenderBox? nav = _box(bottomKey);
    if (nav != null) {
      final double bodyBottom = origin.dy + body.size.height;
      bottom = nav.size.height - (screenHeight - bodyBottom);
    }
    return ChromeInsets(top, bottom).clamped();
  }
}

/// [ChromeMetrics]를 화면 상태에 붙이는 믹스인.
///
/// 빌드가 끝날 때마다 한 번만 예약해 측정하고, 값이 바뀌면 다시 그린다.
mixin ChromeInsetHost<T extends StatefulWidget> on State<T> {
  final ChromeMetrics chromeMetrics = ChromeMetrics();
  ChromeInsets chromeInsets = ChromeInsets.zero;

  bool _measureQueued = false;
  bool _seeded = false;

  /// 첫 프레임 근사값을 잡아 둔다(측정 전 한 프레임의 빈틈 방지).
  ///
  /// 한 번만 쓴다. 이후 값은 측정 결과가 덮어쓴다.
  void seedChromeInsets({
    required double topBarHeight,
    required double bottomBarHeight,
  }) {
    if (_seeded) return;
    _seeded = true;
    final ChromeInsets estimate = estimateChromeInsets(
      context,
      topBarHeight: topBarHeight,
      bottomBarHeight: bottomBarHeight,
    );
    if (!estimate.almostEquals(chromeInsets)) {
      chromeInsets = estimate;
    }
  }

  void scheduleChromeMeasure() {
    if (_measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _measureQueued = false;
      if (!mounted) return;
      final ChromeInsets next = chromeMetrics.measure(context);
      if (next.isZero || next.almostEquals(chromeInsets)) return;
      setState(() => chromeInsets = next);
    });
  }
}
