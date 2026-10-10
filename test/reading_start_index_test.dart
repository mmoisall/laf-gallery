import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:laf_gallery/data/aspect_store.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  /// 단색 PNG(실제로 디코드 가능한 이미지).
  Future<Uint8List> makePng(
    WidgetTester tester, {
    int width = 4,
    int height = 4,
  }) async {
    final Uint8List? bytes = await tester.runAsync<Uint8List?>(() async {
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(recorder);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..color = const ui.Color(0xFF3366FF),
      );
      final ui.Image image =
          await recorder.endRecording().toImage(width, height);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    });
    return bytes ?? Uint8List(0);
  }

  late Directory dir;

  setUp(() async {
    await AspectStore.init();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await ReadingSettingsStore.init();
    dir = Directory.systemTemp.createTempSync('laf_start');
  });

  tearDown(() {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('지연 경로 항목(기기 사진)도 누른 항목부터 리딩모드가 열린다',
      (WidgetTester tester) async {
    final List<String> resolved = <String>[];
    final List<ReadingItem> items = <ReadingItem>[
      for (int i = 0; i < 5; i++)
        ReadingItem.lazy(
          '사진 $i',
          ReadingItemKind.image,
          () async {
            resolved.add('사진 $i');
            return null; // 파일이 없어도 인덱스 계산은 이름 기준으로 이뤄져야 한다.
          },
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(items: items, start: 3, title: '기기 사진'),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 정보 구역은 툴바가 보일 때 나오므로 화면을 탭해 펼친다.
    await tester.tapAt(const Offset(200, 300));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('4 / 5'), findsWidgets);
  });

  testWidgets('위치가 어긋나도 startId로 누른 항목을 연다', (WidgetTester tester) async {
    final List<ReadingItem> items = <ReadingItem>[
      for (int i = 0; i < 5; i++)
        ReadingItem.lazy(
          '사진', // 이름이 같아도(기기 사진 제목이 없는 경우) id로 구분한다.
          ReadingItemKind.image,
          () async => null,
          id: 'asset-$i',
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(
          items: items,
          start: 0, // 일부러 엉뚱한 위치를 준다.
          startId: 'asset-3',
          title: '기기 사진',
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tapAt(const Offset(200, 300));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('4 / 5'), findsWidgets);
  });

  testWidgets('전역 설정을 저장하면 새 콘텐츠에도 적용된다', (WidgetTester tester) async {
    await ReadingSettingsStore.instance
        .saveGlobal(const ReadingSettings(fit: ReadingFit.fitHeight));
    final ReadingItem item = ReadingItem.image('a', '/tmp/none.png');
    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(items: <ReadingItem>[item], title: 'a'),
      ),
    );
    await tester.pump();
    await tester.pump();

    final ReadingModeScreenState state =
        tester.state<ReadingModeScreenState>(find.byType(ReadingModeScreen));
    expect(state.settings.fit, ReadingFit.fitHeight);
  });

  /// 여러 프레임을 돌려 비율 측정/재조정이 끝나게 한다.
  Future<void> settle(WidgetTester tester) async {
    // 비율 측정은 실제 파일 IO라 넉넉히 기다린다(추정값으로 잡힌 위치가
    // 나중에 보정되는지까지 확인해야 한다).
    for (int i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  }

  /// 지정한 크기의 사진 파일들을 만들고 경로를 돌려준다.
  Future<List<String>> writeSized(
    WidgetTester tester,
    List<List<int>> sizes,
  ) async {
    final List<String> paths = <String>[];
    for (int i = 0; i < sizes.length; i++) {
      final Uint8List bytes =
          await makePng(tester, width: sizes[i][0], height: sizes[i][1]);
      final String p = '${dir.path}${Platform.pathSeparator}s$i.png';
      File(p).writeAsBytesSync(bytes);
      paths.add(p);
    }
    return paths;
  }

  Future<ReadingModeScreenState> pumpReader(
    WidgetTester tester,
    List<String> paths, {
    required ReadingSettings settings,
    int start = 0,
    String title = '읽기',
  }) async {
    await ReadingSettingsStore.instance.saveGlobal(settings);
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(
          items: <ReadingItem>[
            for (int i = 0; i < paths.length; i++)
              ReadingItem.image('img$i', paths[i]),
          ],
          start: start,
          title: title,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return tester.state<ReadingModeScreenState>(
      find.byType(ReadingModeScreen),
    );
  }

  testWidgets('스크롤 모드에서도 시작 항목 자리로 이동한다', (WidgetTester tester) async {
    final List<String> paths = await writeSized(
      tester,
      <List<int>>[for (int i = 0; i < 5; i++) <int>[4, 4]],
    );
    final ReadingModeScreenState state = await pumpReader(
      tester,
      paths,
      settings: const ReadingSettings(
        axis: ReadingAxis.vertical,
        flow: ReadingFlow.scroll,
      ),
      start: 3,
      title: '웹툰',
    );
    expect(state.settings.flow, ReadingFlow.scroll);

    final ListView list =
        tester.widget<ListView>(find.byKey(const Key('rd_scroller')));
    final ScrollController controller = list.controller!;
    await settle(tester);

    // 정사각 사진 3장(담기 = 1000x1000)을 지나친 자리.
    expect(controller.hasClients, isTrue);
    expect(controller.offset, closeTo(3000, 1));
    expect(state.imageIndex, 3);
  });

  testWidgets('비율이 제각각인 사진도 누른 항목 자리에 정확히 선다',
      (WidgetTester tester) async {
    // 담기 기준 항목 높이: 1000, 250, 1600 -> 3번째 항목은 2850에서 시작한다.
    final List<String> paths = await writeSized(tester, <List<int>>[
      <int>[40, 40],
      <int>[40, 10],
      <int>[10, 40],
      <int>[60, 30],
      <int>[30, 60],
    ]);
    final ReadingModeScreenState state = await pumpReader(
      tester,
      paths,
      settings: const ReadingSettings(
        axis: ReadingAxis.vertical,
        flow: ReadingFlow.scroll,
        fit: ReadingFit.contain,
      ),
      start: 3,
    );
    final ListView list =
        tester.widget<ListView>(find.byKey(const Key('rd_scroller')));
    final ScrollController controller = list.controller!;
    await settle(tester);

    expect(controller.offset, closeTo(2850, 1));
    expect(state.imageIndex, 3);
  });

  testWidgets('맞춤을 바꿔도 보던 항목 자리를 지킨다', (WidgetTester tester) async {
    final List<String> paths = await writeSized(tester, <List<int>>[
      <int>[40, 40],
      <int>[40, 10],
      <int>[10, 40],
      <int>[60, 30],
      <int>[30, 60],
    ]);
    final ReadingModeScreenState state = await pumpReader(
      tester,
      paths,
      settings: const ReadingSettings(
        axis: ReadingAxis.vertical,
        flow: ReadingFlow.scroll,
        fit: ReadingFit.contain,
      ),
      start: 3,
    );
    final ListView list =
        tester.widget<ListView>(find.byKey(const Key('rd_scroller')));
    final ScrollController controller = list.controller!;
    await settle(tester);
    expect(controller.offset, closeTo(2850, 1));

    // 맞춤을 담기 -> 좌우로 바꾼다(항목 크기가 커진다).
    await tester.tapAt(const Offset(500, 800));
    await tester.pump();
    await tester.tap(find.byKey(const Key('rd_fit')));
    await settle(tester);

    // 좌우 맞춤: 1000 + 250 + 4000 = 5250 지점에서 4번째 항목이 시작한다.
    expect(controller.offset, closeTo(5250, 1));
    expect(state.imageIndex, 3);
  });

  testWidgets('지연 경로(네트워크) 항목은 앞쪽 비율을 미리 받지 않는다',
      (WidgetTester tester) async {
    final List<String> paths = await writeSized(
      tester,
      <List<int>>[for (int i = 0; i < 60; i++) <int>[40, 40]],
    );
    final List<String> resolved = <String>[];
    final List<ReadingItem> items = <ReadingItem>[
      for (int i = 0; i < paths.length; i++)
        ReadingItem.lazy(
          'img$i',
          ReadingItemKind.image,
          () async {
            resolved.add('img$i');
            return paths[i];
          },
          id: 'img$i',
        ),
    ];
    await ReadingSettingsStore.instance.saveGlobal(const ReadingSettings(
      axis: ReadingAxis.vertical,
      flow: ReadingFlow.scroll,
    ));
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(items: items, start: 40, title: '넷'),
      ),
    );
    await tester.pump();
    await tester.pump();
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    // 가까운 몇 개만 미리 받고(상한), 아주 먼 앞쪽은 받지 않는다.
    expect(resolved, isNotEmpty, reason: '진입 위치 근처는 미리 재야 밀리지 않는다');
    expect(
      resolved.length,
      lessThanOrEqualTo(40),
      reason: '지연 경로를 통째로 받아오면 안 된다',
    );
    // 첫 프레임에 화면에 걸린 항목은 자연히 풀린다(그 뒤 점프로 벗어난다).
    expect(
      resolved.length,
      lessThan(60),
      reason: '전부(60개) 받아오지는 않는다',
    );
  });

  testWidgets('비율을 이미 알고 있으면(재방문) 기다리지 않고 바로 정확한 자리에 선다',
      (WidgetTester tester) async {
    final List<String> paths = await writeSized(tester, <List<int>>[
      for (int i = 0; i < 5; i++) <int>[4, 4],
    ]);
    // 앱을 다시 켠 상황: 지난번에 잰 비율이 저장돼 있다.
    for (final String p in paths) {
      AspectStore.instance.put(p, 1.0);
    }
    await AspectStore.instance.flush();
    await AspectStore.init();

    final ReadingModeScreenState state = await pumpReader(
      tester,
      paths,
      settings: const ReadingSettings(
        axis: ReadingAxis.vertical,
        flow: ReadingFlow.scroll,
      ),
      start: 3,
      title: '웹툰',
    );
    final ListView list =
        tester.widget<ListView>(find.byKey(const Key('rd_scroller')));
    final ScrollController controller = list.controller!;
    // 파일을 다시 읽지 않으므로 몇 프레임 안에 정확한 위치여야 한다.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    expect(
      controller.offset,
      closeTo(3000, 1),
      reason: '저장된 비율로 바로 정확한 자리에 서야 한다',
    );
    expect(state.imageIndex, 3);
  });
  testWidgets('항목이 많아도 먼 시작 위치로 정확히 이동한다', (WidgetTester tester) async {
    // 크기가 다른 사진 40장(5장 묶음 x 8).
    const List<List<int>> unit = <List<int>>[
      <int>[40, 40],
      <int>[40, 10],
      <int>[10, 40],
      <int>[60, 30],
      <int>[30, 60],
    ];
    final List<List<int>> sizes = <List<int>>[
      for (int i = 0; i < 40; i++) unit[i % 5],
    ];
    final List<String> paths = await writeSized(tester, sizes);
    // 실제 기기에서는 한 번 본 항목의 비율이 저장돼 있다(AspectStore).
    // 여기서도 같은 상태를 만들어 두어야 위치가 흔들리지 않는다.
    for (int i = 0; i < paths.length; i++) {
      final List<int> s = sizes[i];
      AspectStore.instance.put(paths[i], s[1] / s[0]);
    }
    await AspectStore.instance.flush();
    await AspectStore.init();
    final ReadingModeScreenState state = await pumpReader(
      tester,
      paths,
      settings: const ReadingSettings(
        axis: ReadingAxis.vertical,
        flow: ReadingFlow.scroll,
        fit: ReadingFit.contain,
      ),
      start: 30,
    );
    final ListView list =
        tester.widget<ListView>(find.byKey(const Key('rd_scroller')));
    final ScrollController controller = list.controller!;
    // 비율 측정은 실제 파일 IO라 끝나는 시점이 흔들린다. 멈출 때까지 돌린다.
    double last = -1;
    for (int i = 0; i < 80; i++) {
      await settle(tester);
      if ((controller.offset - last).abs() < 0.5) break;
      last = controller.offset;
    }

    // 담기 기준 항목 높이: 1000, 250, 1600, 500, 1600 -> 묶음 합 4950.
    // 30번째 앞에는 6묶음 = 29700.
    expect(controller.offset, closeTo(29700, 1));
    expect(state.imageIndex, 30);
  });

  /// 정보/툴바가 보이게 한다(탭으로 크롬을 켠다).
  Future<void> showInfo(WidgetTester tester) async {
    for (int i = 0; i < 3; i++) {
      if (find.byKey(const Key('rd_info_name')).evaluate().isNotEmpty) return;
      await tester.tapAt(const Offset(500, 400));
      await tester.pump();
    }
  }

  testWidgets('정보 이름이 지금 보는 항목을 따라간다', (WidgetTester tester) async {
    final List<String> paths = await writeSized(
      tester,
      <List<int>>[for (int i = 0; i < 10; i++) <int>[40, 40]],
    );
    final ReadingModeScreenState state = await pumpReader(
      tester,
      paths,
      settings: const ReadingSettings(
        axis: ReadingAxis.vertical,
        flow: ReadingFlow.scroll,
        fit: ReadingFit.contain,
      ),
      start: 3,
    );
    await settle(tester);
    expect(state.imageIndex, 3);
    await showInfo(tester);
    expect(find.byKey(const Key('rd_info_name')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('rd_info_name'))).data,
      'img3',
    );

    // 한 항목 위로 스크롤하면 이름도 따라 바뀐다.
    await tester.drag(
      find.byKey(const Key('rd_scroller')),
      const Offset(0, -1200),
    );
    await settle(tester);
    expect(state.imageIndex, 4);
    await showInfo(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('rd_info_name'))).data,
      'img4',
    );
  });
}
