import 'dart:math' as math;

/// Returns the scrubber sensitivity for a normalized screen coordinate.
///
/// The outer edge bands clamp to the configured minimum and 100%; in between,
/// sensitivity interpolates **exponentially** (geometrically) between them, so
/// the edge side is far finer than a linear ramp and it opens up quickly as the
/// finger moves away from the edge. A zero-width edge band uses the full screen
/// width for that interpolation.
double scrubberSensitivityAt({
  required double coordinateFraction,
  required double edgeZoneFraction,
  required double minSensitivityFraction,
}) {
  final double t = coordinateFraction.isFinite
      ? coordinateFraction.clamp(0.0, 1.0)
      : 0.0;
  final double zone = edgeZoneFraction.isFinite
      ? edgeZoneFraction.clamp(0.0, 0.45)
      : 0.15;
  final double minimum = minSensitivityFraction.isFinite
      ? minSensitivityFraction.clamp(0.0001, 1.0)
      : 0.0001;

  if (zone > 0 && t <= zone) return minimum;
  if (zone > 0 && t >= 1 - zone) return 1.0;
  if (minimum >= 1) return 1.0;
  final double k = zone == 0
      ? t
      : ((t - zone) / (1 - 2 * zone)).clamp(0.0, 1.0);
  // 지수(기하) 보간: minimum^(1-k) * 1^k. 가장자리에서 훨씬 곱고 바깥으로
  // 갈수록 급격히 열린다(선형이면 체감이 뭉툭하다).
  return minimum * math.pow(1 / minimum, k).toDouble();
}
