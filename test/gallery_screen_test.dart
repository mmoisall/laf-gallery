import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/screens/gallery_screen.dart';

void main() {
  test('photo labels begin showing at the configured minimum density', () {
    expect(photoLabelsVisibleAtColumns(5, 6), isFalse);
    expect(photoLabelsVisibleAtColumns(6, 6), isTrue);
    expect(photoLabelsVisibleAtColumns(7, 6), isTrue);
  });

  test('zero minimum shows photo labels at every density', () {
    expect(photoLabelsVisibleAtColumns(1, 0), isTrue);
    expect(photoLabelsVisibleAtColumns(24, 0), isTrue);
  });
}
