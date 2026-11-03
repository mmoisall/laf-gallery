import 'dart:math' as math;

/// 감도 곡선 종류(가장자리에서 바깥으로 갈 때 감도가 어떻게 열리는가).
enum ScrubberCurve {
  /// 지수(기하) 보간: min^(1-k). 가장자리 근처가 가장 곱고 부드럽게 가속.
  exponential,

  /// 선형 램프에 k^2 가속: 지수보다 완만한 초반.
  quadratic,

  /// 선형 램프에 k^3 가속: 초반이 더뎌 미세 조정에 유리.
  cubic,
}

/// [coordinateFraction] 위치의 스크러버 감도를 돌려준다.
///
/// 양 끝 구간([edgeZoneFraction])은 각각 최저 감도와 100%로 고정되고, 그
/// 사이는 [curve]에 따라 보간된다. [ignoreEdgeZone]이 true면 양 끝 고정 구간을
/// 쓰지 않고 화면 전체 폭에 곡선을 편다(가장자리에서도 빠르게 이동).
double scrubberSensitivityAt({
  required double coordinateFraction,
  required double edgeZoneFraction,
  required double minSensitivityFraction,
  ScrubberCurve curve = ScrubberCurve.exponential,
  bool ignoreEdgeZone = false,
}) {
  final double t = coordinateFraction.isFinite
      ? coordinateFraction.clamp(0.0, 1.0)
      : 0.0;
  final double zone = ignoreEdgeZone
      ? 0.0
      : (edgeZoneFraction.isFinite
            ? edgeZoneFraction.clamp(0.0, 0.45)
            : 0.15);
  final double minimum = minSensitivityFraction.isFinite
      ? minSensitivityFraction.clamp(0.0001, 1.0)
      : 0.0001;

  if (zone > 0 && t <= zone) return minimum;
  if (zone > 0 && t >= 1 - zone) return 1.0;
  if (minimum >= 1) return 1.0;

  final double k = zone == 0
      ? t
      : ((t - zone) / (1 - 2 * zone)).clamp(0.0, 1.0);

  switch (curve) {
    case ScrubberCurve.exponential:
      // 지수(기하) 보간: minimum^(1-k) * 1^k.
      return minimum * math.pow(1 / minimum, k).toDouble();
    case ScrubberCurve.quadratic:
      return minimum + (1 - minimum) * k * k;
    case ScrubberCurve.cubic:
      return minimum + (1 - minimum) * k * k * k;
  }
}

/// 한 번의 손가락 이동이 진행도(target)를 얼마나 옮기는지.
///
/// [alongDelta]는 스크롤 **축 방향** 이동량(px)이다. 축에 수직인 이동(예: 세로
/// 스크롤에서 좌우)은 [alongDelta]가 0이므로 진행도가 **전혀 변하지 않는다**
/// (화면은 그대로, 감도만 바뀐다).
///
/// [railExtent]는 스크러버 레일의 길이(px, 화면의 세로/가로 크기)다. 진행도는
/// 0~1 비율이므로, **레일을 끝에서 끝까지 당기면 진행도 1**이 된다(감도 100%일 때).
/// 감도가 낮으면 같은 이동이 그 비율만큼만 진행된다.
double scrubberProgressDelta({
  required double alongDelta,
  required double railExtent,
  required double sensitivity,
}) {
  if (!alongDelta.isFinite || alongDelta == 0) return 0;
  final double extent = railExtent.isFinite && railExtent > 0
      ? railExtent
      : 1.0;
  final double sens = sensitivity.isFinite ? sensitivity : 1.0;
  return (alongDelta / extent) * sens;
}
