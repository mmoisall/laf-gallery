import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/archive_cache.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 섹션 헤더(_SectionHeader)만 골라낸다. 굵은 글씨(w700)가 헤더 표식이다.
Finder _header(String label) => find.byWidgetPredicate(
  (Widget w) =>
      w is Text && w.data == label && w.style?.fontWeight == FontWeight.w700,
);

/// 설정 화면은 세로로 길어 기본 800x600 창에는 다 그려지지 않는다.
///
/// 900dp 이상은 두 단으로 나뉘므로(별도 테스트), 여기서는 한 단 폭(700)에서
/// 섹션 순서를 확인한다.
Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(700, 4500);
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

  testWidgets('섹션 헤더가 정해진 순서로 하나씩 있다', (WidgetTester tester) async {
    await _pump(tester);

    const List<String> order = <String>[
      '화면',
      '탭 구성',
      '탐색기(갤러리모드)',
      '리딩(리더)',
      '미리보기',
      '히스토리',
      '캐시',
      '정보',
    ];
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

  testWidgets('예전 섹션 이름은 더 이상 쓰지 않는다', (WidgetTester tester) async {
    await _pump(tester);

    for (final String old in <String>[
      '목록 보기(공통)',
      '탐색기 정보 라벨',
      '사진 라벨 · 스크러버',
      '리더 기본값',
    ]) {
      expect(_header(old), findsNothing, reason: '남아 있는 옛 헤더: $old');
    }
  });

  testWidgets('기존 설정 항목이 하나도 빠지지 않는다', (WidgetTester tester) async {
    await _pump(tester);

    // 화면.
    expect(find.text('테마'), findsOneWidget);

    // 탭 구성.
    expect(find.text('마지막에 보던 탭으로 시작'), findsOneWidget);
    expect(find.text('시작 탭'), findsOneWidget);

    // 탐색기(갤러리모드).
    expect(find.text('기본 화면'), findsOneWidget);
    expect(find.text('폴더·파일 영역 구분'), findsOneWidget);
    expect(find.text('목록 보기'), findsOneWidget);
    expect(find.text('목록 열 개수'), findsOneWidget);
    expect(find.text('갤러리 행/열 개수'), findsOneWidget);
    // '갤러리 배치'는 공용 '목록 보기'(entryViewMode/엇갈림 방식)로 통합되어 사라졌다.
    expect(find.text('갤러리 배치'), findsNothing);
    // 스크롤 방향은 갤러리/목록 두 줄이 그대로 남아 있다.
    expect(find.text('스크롤 방향'), findsNWidgets(2));
    expect(find.text('사진 정렬'), findsOneWidget);
    expect(find.text('12·24열에서 사진 탭'), findsOneWidget);
    expect(find.text('밝은 배경이면 색 반전'), findsOneWidget);
    expect(find.text('폴더 라벨 숨김 열'), findsOneWidget);
    expect(find.text('책파일 라벨 숨김 열'), findsOneWidget);
    expect(find.text('지원되는 파일 라벨 숨김 열'), findsOneWidget);
    expect(find.text('지원되지 않는 파일 라벨 숨김 열'), findsOneWidget);
    expect(find.text('사진 라벨'), findsOneWidget);
    expect(find.text('라벨 사라짐 시간'), findsOneWidget);
    expect(find.text('사진 갤러리 라벨 표시 시작 열'), findsOneWidget);
    expect(find.text('스크러버 표시 시간'), findsOneWidget);
    expect(find.text('가장자리 감도 구간'), findsOneWidget);
    expect(find.text('최저 감도'), findsOneWidget);

    // 리딩(리더) / 미리보기.
    expect(find.text('기본 2페이지 보기'), findsOneWidget);
    expect(find.text('여백 자르기 기본 켜기'), findsOneWidget);
    expect(find.text('미리보기 장수'), findsOneWidget);

    // 히스토리 / 캐시 / 정보.
    expect(find.text('그 외 파일도 기록'), findsOneWidget);
    expect(find.text('압축파일 캐시 보관'), findsOneWidget);
    expect(find.text('LAF Gallery'), findsOneWidget);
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
  testWidgets('항목 개수와 갤러리모드 묶음이 유지된다', (WidgetTester tester) async {
    await _pump(tester);

    // 슬라이더: 갤러리 보기/열 수, 라벨 옵션(글자 크기 포함), 스크러버 3종,
    // 폴더별 설정 기억 개수, 미리보기 장수.
    expect(find.byType(Slider), findsNWidgets(15));
    // 스위치 항목 7개(밝은 배경 반전·폴더/파일 구분·2페이지·여백 자르기·기록·마지막 탭·미리보기 흐름).
    expect(find.byType(SwitchListTile, skipOffstage: false), findsNWidgets(10));

    // 갤러리모드에 관한 항목은 한 섹션 안에 모여 있다:
    // '탐색기(갤러리모드)' 헤더 아래에 목록 보기·라벨·스크러버가 모두 온다.
    final double galleryTop = tester.getTopLeft(_header('탐색기(갤러리모드)')).dy;
    final double readerTop = tester.getTopLeft(_header('리딩(리더)')).dy;
    for (final String item in <String>[
      '목록 보기',
      '사진 정렬',
      '사진 라벨',
      '스크러버 표시 시간',
      '가장자리 감도 구간',
      '폴더·파일 영역 구분',
      '최저 감도',
    ]) {
      final double y = tester.getTopLeft(find.text(item)).dy;
      expect(y, greaterThan(galleryTop), reason: '$item 위치');
      expect(y, lessThan(readerTop), reason: '$item 위치');
    }
  });
}
