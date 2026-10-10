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

    test('curve 종류: 제곱/세제곱 램프', () {
      double at(double f, ScrubberCurve c) => scrubberSensitivityAt(
        coordinateFraction: f,
        edgeZoneFraction: zone,
        minSensitivityFraction: minimum,
        curve: c,
      );
      final double k = 0.5;
      final double f = zone + (1 - 2 * zone) * k;
      expect(
        at(f, ScrubberCurve.quadratic),
        closeTo(minimum + (1 - minimum) * k * k, 1e-12),
      );
      expect(
        at(f, ScrubberCurve.cubic),
        closeTo(minimum + (1 - minimum) * k * k * k, 1e-12),
      );
      // 같은 위치에서 감도가 낮을수록 더 곱게(미세하게) 움직인다:
      // 지수 < 세제곱 < 제곱.
      expect(
        at(f, ScrubberCurve.exponential),
        lessThan(at(f, ScrubberCurve.cubic)),
      );
      expect(
        at(f, ScrubberCurve.cubic),
        lessThan(at(f, ScrubberCurve.quadratic)),
      );
      // 양 끝 구간은 곡선과 무관하게 고정.
      expect(at(0, ScrubberCurve.cubic), minimum);
      expect(at(1, ScrubberCurve.cubic), 1);
    });

    test('가장자리 구간 무시: 고정 구간 없이 전체 폭에 곡선을 편다', () {
      // 무시하면 0에서도 최저값 고정이 아니라 곡선 시작값을 쓴다(0 → minimum).
      expect(
        scrubberSensitivityAt(
          coordinateFraction: 0,
          edgeZoneFraction: zone,
          minSensitivityFraction: minimum,
          ignoreEdgeZone: true,
        ),
        minimum,
      );
      // 예전에는 zone 지점이 최저값 고정이었지만, 무시하면 이미 올라와 있다.
      expect(
        scrubberSensitivityAt(
          coordinateFraction: zone,
          edgeZoneFraction: zone,
          minSensitivityFraction: minimum,
          ignoreEdgeZone: true,
        ),
        greaterThan(minimum),
      );
      // 1.0은 그대로 100%.
      expect(
        scrubberSensitivityAt(
          coordinateFraction: 1,
          edgeZoneFraction: zone,
          minSensitivityFraction: minimum,
          ignoreEdgeZone: true,
        ),
        1,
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

  group('scrubberProgressDelta', () {
    test('축에 수직인 이동은 진행도를 바꾸지 않는다', () {
      // 세로 스크롤에서 좌우로만 움직인 경우(alongDelta = 0).
      expect(
        scrubberProgressDelta(
          alongDelta: 0,
          railExtent: 1000,
          sensitivity: 0.9,
        ),
        0,
      );
      for (final double s in <double>[0.0001, 0.5, 1]) {
        expect(
          scrubberProgressDelta(
            alongDelta: 0,
            railExtent: 1000,
            sensitivity: s,
          ),
          0,
        );
      }
    });

    test('감도 100%에서 레일 끝에서 끝까지 = 진행도 1(화면 끝에서 끝)', () {
      const double rail = 1600;
      expect(
        scrubberProgressDelta(
          alongDelta: rail,
          railExtent: rail,
          sensitivity: 1,
        ),
        closeTo(1, 1e-12),
      );
      // 절반 이동이면 절반 진행.
      expect(
        scrubberProgressDelta(
          alongDelta: rail / 2,
          railExtent: rail,
          sensitivity: 1,
        ),
        closeTo(0.5, 1e-12),
      );
    });

    test('감도가 낮으면 같은 이동이 그 비율만큼만 진행된다', () {
      const double rail = 1600;
      expect(
        scrubberProgressDelta(
          alongDelta: rail,
          railExtent: rail,
          sensitivity: 0.01,
        ),
        closeTo(0.01, 1e-12),
      );
      // 작은 이동은 훨씬 더 곱게.
      expect(
        scrubberProgressDelta(
          alongDelta: 16,
          railExtent: rail,
          sensitivity: 0.01,
        ),
        closeTo(0.0001, 1e-12),
      );
    });

    test('비정상 입력에서도 폭발하지 않는다', () {
      expect(
        scrubberProgressDelta(
          alongDelta: 10,
          railExtent: 0,
          sensitivity: 1,
        ),
        closeTo(10, 1e-12),
      );
      expect(
        scrubberProgressDelta(
          alongDelta: double.nan,
          railExtent: 1000,
          sensitivity: 1,
        ),
        0,
      );
    });
  });
}
