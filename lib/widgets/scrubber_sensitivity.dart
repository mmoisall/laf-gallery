/// Returns the scrubber sensitivity for a normalized screen coordinate.
///
/// The outer edge bands clamp to the configured minimum and 100%; sensitivity
/// interpolates linearly between them. A zero-width edge band uses the full
/// screen width for that linear interpolation.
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
  if (zone == 0) return minimum + (1 - minimum) * t;
  final double middle = (t - zone) / (1 - 2 * zone);
  return minimum + (1 - minimum) * middle;
}
