import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/widgets.dart';

void main() {
  test('safeMaxScrollExtent is 0 without clients or content dimensions', () {
    final ScrollController controller = ScrollController();
    // 클라이언트가 붙기 전에도 예외 없이 0을 돌려줘야 한다(첫 레이아웃 크래시 방지).
    expect(safeMaxScrollExtent(controller), 0);
    controller.dispose();
  });

  test('thumbPixelSize grows for 1-2 column layouts only', () {
    // 1097 논리 폭, dpr 1.75 화면을 가정.
    const double width = 1097;
    const double dpr = 1.75;
    int sizeFor(int columns) => thumbPixelSize(
          logicalTileExtent: width / columns,
          devicePixelRatio: dpr,
          columns: columns,
        );

    expect(sizeFor(1), 2048); // 상한까지 크게
    expect(sizeFor(2), greaterThan(300));
    expect(sizeFor(3), 300);
    expect(sizeFor(24), 300);
    expect(sizeFor(1) > sizeFor(2), isTrue);
  });

  test('chrome hides scrolling down and returns scrolling up', () {
    final ScrollChromeController c = ScrollChromeController();
    expect(c.visible, isTrue);

    c.applyScroll(40, userDriven: true, atTop: false);
    expect(c.visible, isFalse);

    c.applyScroll(-40, userDriven: true, atTop: false);
    expect(c.visible, isTrue);
  });

  test('chrome ignores programmatic scrolls (scrubber jumps)', () {
    final ScrollChromeController c = ScrollChromeController();
    // 스크러버를 위로 크게 끌어도(아래로 점프) 크롬은 그대로여야 한다.
    c.applyScroll(5000, userDriven: false, atTop: false);
    expect(c.visible, isTrue);
    c.applyScroll(5000, userDriven: true, atTop: false);
    expect(c.visible, isFalse);
    c.applyScroll(-5000, userDriven: false, atTop: false);
    expect(c.visible, isFalse);
  });

  test('small scrolls do not toggle and top always shows', () {
    final ScrollChromeController c = ScrollChromeController();
    c.applyScroll(10, userDriven: true, atTop: false);
    expect(c.visible, isTrue);
    c.applyScroll(500, userDriven: true, atTop: false);
    expect(c.visible, isFalse);
    c.applyScroll(0, userDriven: true, atTop: true);
    expect(c.visible, isTrue);
  });

  test('show() forces the chrome back', () {
    final ScrollChromeController c = ScrollChromeController();
    c.applyScroll(500, userDriven: true, atTop: false);
    expect(c.visible, isFalse);
    c.show();
    expect(c.visible, isTrue);
  });
}
