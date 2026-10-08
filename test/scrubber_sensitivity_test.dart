import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/widgets/scrubber_sensitivity.dart';

void main() {
  group('scrubberSensitivityAt', () {
    const double minimum = 0.0001; // 0.01%
    const double zone = 0.15;

    test('edge bands hold the configured minimum and 100 percent', () {
      expect(
        scrubberSensitivityAt(
          coordinateFraction: 0,
          edgeZoneFraction: zone,
          minSensitivityFraction: minimum,
        ),
        minimum,
      );
      expect(
        scrubberSensitivityAt(
          coordinateFraction: zone,
          edgeZoneFraction: zone,
          minSensitivityFraction: minimum,
        ),
        minimum,
      );
      expect(
        scrubberSensitivityAt(
          coordinateFraction: 1 - zone,
          edgeZoneFraction: zone,
          minSensitivityFraction: minimum,
        ),
        1,
      );
      expect(
        scrubberSensitivityAt(
          coordinateFraction: 1,
          edgeZoneFraction: zone,
          minSensitivityFraction: minimum,
        ),
        1,
      );
    });

    test('middle band is linear between its endpoints', () {
      final double value = scrubberSensitivityAt(
        coordinateFraction: 0.5,
        edgeZoneFraction: zone,
        minSensitivityFraction: minimum,
      );
      expect(value, closeTo((minimum + 1) / 2, 1e-12));
    });

    test('zero edge width uses a full-width linear curve', () {
      expect(
        scrubberSensitivityAt(
          coordinateFraction: 0.5,
          edgeZoneFraction: 0,
          minSensitivityFraction: minimum,
        ),
        closeTo((minimum + 1) / 2, 1e-12),
      );
    });

    test('out-of-range coordinates and settings are clamped', () {
      expect(
        scrubberSensitivityAt(
          coordinateFraction: -2,
          edgeZoneFraction: 90,
          minSensitivityFraction: -1,
        ),
        0.0001,
      );
      expect(
        scrubberSensitivityAt(
          coordinateFraction: 2,
          edgeZoneFraction: 90,
          minSensitivityFraction: 4,
        ),
        1,
      );
    });
  });
}
