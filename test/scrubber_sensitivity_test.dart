import 'dart:math' as math;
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

    test('middle band is exponential between its endpoints', () {
      // 가운데(0.5)는 기하평균: minimum^(1/2). 선형이면 (minimum+1)/2가 나온다.
      final double middle = scrubberSensitivityAt(
        coordinateFraction: 0.5,
        edgeZoneFraction: zone,
        minSensitivityFraction: minimum,
      );
      expect(middle, closeTo(math.sqrt(minimum), 1e-12));
      expect(
        middle,
        lessThan((minimum + 1) / 2),
        reason: '지수 보간은 선형보다 가장자리 쪽이 훨씬 곱다',
      );
      // 1/4 지점은 4제곱근: 훨씬 더 곱다.
      final double quarter = scrubberSensitivityAt(
        coordinateFraction: zone + (1 - 2 * zone) * 0.25,
        edgeZoneFraction: zone,
        minSensitivityFraction: minimum,
      );
      expect(quarter, closeTo(math.pow(minimum, 0.75), 1e-12));
      // 단조 증가.
      expect(
        scrubberSensitivityAt(
          coordinateFraction: zone + (1 - 2 * zone) * 0.75,
          edgeZoneFraction: zone,
          minSensitivityFraction: minimum,
        ),
        greaterThan(middle),
      );
      final double value = scrubberSensitivityAt(
        coordinateFraction: 0.5,
        edgeZoneFraction: zone,
        minSensitivityFraction: minimum,
      );
      expect(value, closeTo(math.sqrt(minimum), 1e-12));
    });

    test('zero edge width uses a full-width exponential curve', () {
      expect(
        scrubberSensitivityAt(
          coordinateFraction: 0.5,
          edgeZoneFraction: 0,
          minSensitivityFraction: minimum,
        ),
        closeTo(math.sqrt(minimum), 1e-12),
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
