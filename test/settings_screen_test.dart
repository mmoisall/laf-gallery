import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/archive_cache.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/custom_screen.dart';
import 'package:laf_gallery/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 섹션 헤더(SettingsSectionHeader)만 골라낸다. 굵은 글씨(w700)가 헤더 표식이다.
Finder _header(String label) => find.byWidgetPredicate(
  (Widget w) =>
      w is Text && w.data == label && w.style?.fontWeight == FontWeight.w700,
);

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(700, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ArchiveCache.resetForTest();
    await SettingsStore.init();
  });

  testWidgets('시스템 설정 섹션이 정해진 순서로 하나씩 있다', (WidgetTester tester) async {
    await _pump(tester);

    const List<String> order = <String>['빠른 설정', '저장공간'];
    for (final String label in order) {
      expect(_header(label), findsOneWidget, reason: '섹션 헤더 누락: $label');
    }

    // 위에서 아래로 순서대로 배치된다.
    final List<double> ys = <double>[
      for (final String label in order) tester.getTopLeft(_header(label)).dy,
    ];
    for (int i = 1; i < ys.length; i++) {
      expect(
        ys[i],
        greaterThan(ys[i - 1]),
        reason: '${order[i - 1]} 다음에 ${order[i]}가 와야 한다',
      );
    }
  });

  testWidgets('표시 설정은 Settings에서 빠지고 커스텀 링크만 남는다', (WidgetTester tester) async {
    await _pump(tester);

    // 시스템/언어/네트워크/캐시/정보는 남는다.
    expect(find.text('언어'), findsOneWidget);
    expect(find.text('네트워크 동시 요청 수'), findsOneWidget);
    expect(find.text('압축파일 캐시 보관'), findsOneWidget);
    expect(find.text('그 외 파일도 기록'), findsOneWidget);
    expect(find.text('LAF Gallery'), findsOneWidget);

    // 표시 설정(테마/탭/갤러리/리더/미리보기)은 옮겨 갔다.
    for (final String moved in <String>[
      '테마',
      '탭 구성',
      '기본 화면',
      '갤러리 열 개수',
      '사진 라벨',
      '기본 2페이지 보기',
      '미리보기 장수',
      '폴더별 설정 기억 개수',
    ]) {
      expect(find.text(moved), findsNothing, reason: 'Settings에 남음: $moved');
    }

    expect(find.byKey(const Key('settings_open_custom')), findsOneWidget);
    expect(find.text('커스텀 구성 열기'), findsOneWidget);
  });

  testWidgets('커스텀 구성 링크로 CustomScreen을 연다', (WidgetTester tester) async {
    await _pump(tester);

    await tester.tap(find.byKey(const Key('settings_open_custom')));
    await tester.pumpAndSettle();

    expect(find.byType(CustomScreen), findsOneWidget);
    expect(find.text('커스텀 구성'), findsOneWidget);
    expect(find.text('테마'), findsOneWidget);
  });

  testWidgets('네트워크 캐시 사용량을 보여 주고 비울 수 있다', (WidgetTester tester) async {
    await _pump(tester);
    expect(find.byKey(const Key('settings_net_cache')), findsOneWidget);
    expect(find.text('네트워크 캐시'), findsOneWidget);

    // 비우기 → 확인 대화상자 → 실행 → 안내.
    await tester.tap(find.widgetWithText(TextButton, '비우기'));
    await tester.pumpAndSettle();
    expect(find.text('네트워크 캐시 비우기'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '비우기'));
    await tester.pumpAndSettle();
    expect(find.text('네트워크 캐시를 비웠습니다'), findsOneWidget);
  });

  testWidgets('남은 항목 개수가 맞는다', (WidgetTester tester) async {
    await _pump(tester);

    // 슬라이더: 네트워크 동시 요청 수 + 네트워크 캐시 상한.
    expect(find.byType(Slider), findsNWidgets(2));
    // 스위치: 그 외 파일도 기록 하나.
    expect(find.byType(Switch, skipOffstage: false), findsOneWidget);
  });
}
