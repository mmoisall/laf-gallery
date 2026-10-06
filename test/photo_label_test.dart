import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/photos_repository.dart';

void main() {
  test('photoStamp formats yyyy-MM-dd HH:mm:ss', () {
    expect(
      photoStamp(DateTime(2026, 10, 3, 7, 5, 9)),
      '2026-10-03 07:05:09',
    );
  });

  test('compactStamp keeps smaller time units as the tile narrows', () {
    final DateTime d = DateTime(2026, 10, 3, 7, 5, 9);
    expect(compactStamp(d, 200), '2026-10-03 07:05:09');
    expect(compactStamp(d, 110), '10-03 07:05:09');
    expect(compactStamp(d, 70), '07:05:09');
    expect(compactStamp(d, 40), '05:09');
  });
}
