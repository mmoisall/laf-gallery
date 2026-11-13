import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/gallery_label_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(700, 1200),
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await SettingsStore.init();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    const MaterialApp(home: GalleryLabelSettingsScreen()),
  );
  await tester.pump();
}

void main() {
  testWidgets('그리드·라벨·스크롤 탭으로 나뉜다', (WidgetTester tester) async {
    await _pump(tester);

    expect(find.text('갤러리 열 개수'), findsOneWidget);

    await tester.tap(find.text('라벨').first);
    await tester.pump();
    expect(find.text('밝은 배경이면 색 반전'), findsOneWidget);
    expect(find.text('탭마다 라벨 크기 따로'), findsOneWidget);

    await tester.tap(find.text('스크롤').first);
    await tester.pump();
    expect(find.text('스크롤 방향'), findsOneWidget);
    expect(find.text('감도 곡선'), findsOneWidget);
  });

  testWidgets('좁은 폭에서도 세 탭이 넘치지 않는다', (WidgetTester tester) async {
    await _pump(tester, size: const Size(309, 800));
    for (final String tab in <String>['그리드', '라벨', '스크롤']) {
      await tester.tap(find.text(tab).first);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });
}
