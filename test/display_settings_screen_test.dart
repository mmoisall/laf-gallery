import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/custom_tab_store.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/custom_screen.dart';
import 'package:laf_gallery/screens/display_settings_screen.dart';
import 'package:laf_gallery/screens/settings_screen.dart';
import 'package:laf_gallery/widgets/shell_insets.dart';
import 'package:shared_preferences/shared_preferences.dart';

Finder _header(String label) => find.byWidgetPredicate(
  (Widget w) =>
      w is Text && w.data == label && w.style?.fontWeight == FontWeight.w700,
);

Future<void> _initStores([
  Map<String, Object> prefs = const <String, Object>{},
]) async {
  SharedPreferences.setMockInitialValues(prefs);
  await LibraryStore.init();
  await SettingsStore.init();
  await NetworkStore.init();
  await HistoryStore.init();
  await FavoritesStore.init();
  await CustomTabStore.init();
}

Future<void> _pumpCustom(
  WidgetTester tester, {
  Size size = const Size(700, 9000),
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: const DisplaySettingsScreen(),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale(
      'ko',
    );
  });

  test('기존 4탭 저장값에 Custom이 기본으로 붙는다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'tabOrder': <String>['home', 'explorer', 'history', 'favorites'],
    });
    await SettingsStore.init();
    final SettingsStore s = SettingsStore.instance;
    expect(s.tabOrder, <String>[
      'home',
      'explorer',
      'history',
      'favorites',
      'custom',
    ]);
    expect(s.visibleTabs, contains(AppTab.custom));
    expect(s.hiddenTabs, isNot(contains(AppTab.custom)));
  });

  test('기본 탭 순서는 Home·Explorer·History·Favorites·Custom이다', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    expect(SettingsStore.instance.visibleTabs, AppTab.all);
  });

  testWidgets('모든 표시 설정 섹션이 순서대로 있다', (WidgetTester tester) async {
    await _initStores();
    await _pumpCustom(tester);

    const List<String> order = <String>[
      '화면',
      '탭 구성',
      '탐색기(갤러리모드)',
      '폴더별 설정',
      '리딩(리더)',
      '동영상',
      '미리보기',
    ];
    for (final String label in order) {
      expect(_header(label), findsOneWidget, reason: '섹션 헤더 누락: $label');
    }
    final List<double> ys = <double>[
      for (final String label in order) tester.getTopLeft(_header(label)).dy,
    ];
    for (int i = 1; i < ys.length; i++) {
      expect(ys[i], greaterThan(ys[i - 1]), reason: '${order[i]} 순서');
    }

    // 기존 표시 설정 항목이 옮겨 왔다.
    for (final String item in <String>[
      '테마',
      '마지막에 보던 탭으로 시작',
      '기본 화면',
      '갤러리 열 개수',
      '사진 라벨',
      '스크러버 표시 시간',
      '폴더별 설정 기억 개수',
      '기본 2페이지 보기',
      '미리보기 장수',
    ]) {
      expect(find.text(item), findsOneWidget, reason: '항목 누락: $item');
    }
  });

  testWidgets('커스텀 탭이 기본으로 보이고 전환된다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();

    expect(find.text('커스텀'), findsOneWidget);
    await tester.tap(find.text('커스텀'));
    await tester.pumpAndSettle();

    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 4);
    expect(find.byType(CustomScreen), findsOneWidget);
  });

  testWidgets('바꾼 값이 저장되고 새 저장소에서 복원된다', (WidgetTester tester) async {
    await _initStores();
    await _pumpCustom(tester);

    // 테마(화면 섹션)와 리더 기본값(리딩 섹션)을 화면에서 바꾼다.
    await tester.tap(find.text('테마'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다크'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기본 2페이지 보기'));
    await tester.pump();

    expect(SettingsStore.instance.themeMode, ThemeMode.dark);
    expect(SettingsStore.instance.readerTwoPage, isTrue);

    // 저장은 비동기로 끝난다.
    await tester.pumpAndSettle();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('themeMode'), ThemeMode.dark.index);
    expect(prefs.getBool('readerTwoPage'), isTrue);

    // 앱을 다시 시작한 것처럼 저장소를 새로 읽는다.
    await SettingsStore.init();
    expect(SettingsStore.instance.themeMode, ThemeMode.dark);
    expect(SettingsStore.instance.readerTwoPage, isTrue);

    await _pumpCustom(tester);
    expect(find.text('다크'), findsWidgets);
    expect(find.text('기본 2페이지 보기'), findsOneWidget);
    expect(SettingsStore.instance.readerTwoPage, isTrue);
  });

  testWidgets('Settings 링크로 CustomScreen에 들어간다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();

    await tester.tap(find.text('커스텀 탭'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomScreen), findsOneWidget);
  });

  testWidgets('숨긴 탭도 목록에 남아 다시 켤 수 있다', (WidgetTester tester) async {
    await _initStores(<String, Object>{
      'tabOrder': <String>[
        'home',
        'explorer',
        'history',
        'favorites',
        'custom',
      ],
      'hiddenTabs': <String>['history'],
    });
    await _pumpCustom(tester);

    expect(find.text('숨김'), findsOneWidget);
    final Finder row = find.widgetWithText(ListTile, '히스토리');
    expect(row, findsOneWidget);
    final Finder toggle = find.descendant(
      of: row,
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pump();
    expect(SettingsStore.instance.hiddenTabs, isNot(contains('history')));
    expect(SettingsStore.instance.visibleTabs, contains('history'));
  });

  testWidgets('모바일 폭·글자 배율·테마에서 넘치지 않는다', (WidgetTester tester) async {
    await _initStores();
    const List<Size> sizes = <Size>[
      Size(309, 549),
      Size(360, 640),
      Size(390, 844),
      Size(540, 960),
      Size(720, 1280),
    ];
    for (final Size size in sizes) {
      for (final double scale in <double>[1, 1.15]) {
        for (final Brightness brightness in Brightness.values) {
          await _pumpCustom(
            tester,
            size: size,
            textScale: scale,
            brightness: brightness,
          );
          // 목록 끝까지 밀어 모든 섹션을 만든다.
          final Finder list = find.byType(ListView).first;
          for (int i = 0; i < 30; i++) {
            await tester.drag(list, const Offset(0, -500));
            await tester.pump();
          }
          expect(
            tester.takeException(),
            isNull,
            reason: '$size x$scale ${brightness.name}',
          );
        }
      }
    }
  });

  testWidgets('동영상 섹션 컨트롤이 저장·복원된다', (WidgetTester tester) async {
    await _initStores();
    await _pumpCustom(tester);

    for (final String key in <String>[
      'custom_video_speed',
      'custom_video_seek',
      'custom_video_hide',
      'custom_video_hold',
      'custom_video_resume',
      'custom_video_autoplay',
      'custom_video_loop',
      'custom_video_muted',
      'custom_video_fill',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: '키 누락: $key');
    }

    final Finder speed = find.descendant(
      of: find.byKey(const Key('custom_video_speed')),
      matching: find.byType(Slider),
    );
    await tester.drag(speed, const Offset(2000, 0));
    await tester.pump();
    expect(SettingsStore.instance.videoDefaultSpeed, 2.0);

    await tester.tap(find.byKey(const Key('custom_video_seek')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30초').last);
    await tester.pumpAndSettle();
    expect(SettingsStore.instance.videoSeekSeconds, 30);

    for (final String label in <String>[
      '길게 눌러 2배속',
      '이어보기',
      '다음 영상 자동 재생',
      '기본 반복',
      '기본 음소거',
      '화면 채우기',
    ]) {
      await tester.tap(find.text(label));
      await tester.pump();
    }
    final SettingsStore changed = SettingsStore.instance;
    expect(changed.videoHold2x, isFalse);
    expect(changed.videoResume, isFalse);
    expect(changed.videoAutoplayNext, isTrue);
    expect(changed.videoLoop, isTrue);
    expect(changed.videoMuted, isTrue);
    expect(changed.videoFill, isTrue);

    await tester.pumpAndSettle();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('videoDefaultSpeed'), 2.0);
    expect(prefs.getInt('videoSeekSeconds'), 30);
    expect(prefs.getBool('videoAutoplayNext'), isTrue);
    expect(prefs.getBool('videoHold2x'), isFalse);

    await SettingsStore.init();
    expect(SettingsStore.instance.videoDefaultSpeed, 2.0);
    expect(SettingsStore.instance.videoSeekSeconds, 30);
    expect(SettingsStore.instance.videoAutoplayNext, isTrue);
    expect(SettingsStore.instance.videoFill, isTrue);
  });

  testWidgets('미리보기 섹션에서 외부 열기 미리보기를 옵트인한다', (WidgetTester tester) async {
    await _initStores();
    await _pumpCustom(tester);

    final Finder optIn = find.byKey(const Key('custom_external_book_preview'));
    expect(optIn, findsOneWidget);
    expect(SettingsStore.instance.externalBookPreview, isFalse);

    await tester.tap(optIn);
    await tester.pump();

    expect(SettingsStore.instance.externalBookPreview, isTrue);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('externalBookPreview'), isTrue);
  });

  testWidgets('셸 탭 바 아래로 앱바를 내리고 중복 행·단위를 정리한다', (WidgetTester tester) async {
    await _initStores();
    tester.view.physicalSize = const Size(700, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: ShellInsets(stripHeight: 50, child: DisplaySettingsScreen()),
      ),
    );
    await tester.pump();

    expect(tester.getTopLeft(find.byType(AppBar)).dy, greaterThanOrEqualTo(50));
    expect(find.text('스크롤 방향'), findsOneWidget);
    expect(find.text('시스템 설정 따름'), findsNothing);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '갤러리 열 개수'),
        matching: find.text('4열'),
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('확장 폭 2단의 옵션 목록 폭을 720dp로 제한한다', (WidgetTester tester) async {
    await _initStores();
    await _pumpCustom(tester, size: const Size(1280, 800));

    expect(
      tester.getSize(find.byType(ListView).last).width,
      lessThanOrEqualTo(720),
    );
  });

  testWidgets('확장 폭 2단에서 섹션 전환과 스크롤이 넘치지 않는다', (WidgetTester tester) async {
    await _initStores();
    for (final double scale in <double>[1, 1.15]) {
      for (final Brightness brightness in Brightness.values) {
        await _pumpCustom(
          tester,
          size: const Size(1280, 800),
          textScale: scale,
          brightness: brightness,
        );
        // 왼쪽 목록으로 모든 섹션을 열어 본다.
        for (final String id in <String>[
          'screen',
          'tabs',
          'explorer',
          'folders',
          'reader',
          'video',
          'previews',
        ]) {
          await tester.tap(find.byKey(Key('display_section_$id')));
          await tester.pump();
          final Finder right = find.byType(ListView).last;
          for (int i = 0; i < 15; i++) {
            await tester.drag(right, const Offset(0, -500));
            await tester.pump();
          }
          expect(
            tester.takeException(),
            isNull,
            reason: '$id x$scale ${brightness.name}',
          );
        }
      }
    }
  });
}
