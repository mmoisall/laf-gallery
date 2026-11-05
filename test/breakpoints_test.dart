import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/widgets/breakpoints.dart';

void main() {
  test('창 폭 구간 경계', () {
    expect(windowClassOf(0), WindowClass.compact);
    expect(windowClassOf(599.9), WindowClass.compact);
    expect(windowClassOf(600), WindowClass.medium);
    expect(windowClassOf(899.9), WindowClass.medium);
    expect(windowClassOf(900), WindowClass.expanded);
    expect(windowClassOf(1600), WindowClass.expanded);
  });

  test('홈 카드 열 수: compact 2, medium 3, expanded 4', () {
    expect(homeColumnsFor(WindowClass.compact), 2);
    expect(homeColumnsFor(WindowClass.medium), 3);
    expect(homeColumnsFor(WindowClass.expanded), 4);
  });

  test('갤러리 기본 4열은 구간에 따라 4/5/6열로 확장한다', () {
    expect(galleryColumnsFor(WindowClass.compact), 4);
    expect(galleryColumnsFor(WindowClass.medium), 5);
    expect(galleryColumnsFor(WindowClass.expanded), 6);
  });

  test('사용자가 고른 밀도(4열 외)는 그대로 둔다', () {
    for (final int configured in <int>[1, 2, 3, 5, 7, 12, 24]) {
      for (final WindowClass windowClass in WindowClass.values) {
        expect(
          galleryColumnsFor(windowClass, configured: configured),
          configured,
        );
      }
    }
  });
}
