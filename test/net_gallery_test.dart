import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/aspect_store.dart';
import 'package:laf_gallery/data/gallery_request.dart';
import 'package:laf_gallery/data/thumb_disk_cache.dart';
import 'package:laf_gallery/data/local_fs.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/explorer_tab_root.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:laf_gallery/widgets.dart' show ScrollChromeController;
import 'package:laf_gallery/widgets/entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 1x1 투명 PNG.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
);

/// 지정한 크기의 단색 PNG(실제로 디코드 가능).
Future<Uint8List> _pngOfSize(int w, int h) async {
  final ui.PictureRecorder rec = ui.PictureRecorder();
  final Canvas canvas = Canvas(rec);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFF336699),
  );
  final ui.Image img = await rec.endRecording().toImage(w, h);
  final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
/// 네트워크 소스 흉내(목록은 즉시, 파일은 실제 임시 파일로).
class _FakeNetSource implements LocalFsSource {
  _FakeNetSource(this.tree, this.cacheDir);

  final Map<String, List<LocalEntry>> tree;
  final Directory cacheDir;
  final List<String> lists = <String>[];
  final List<String> reads = <String>[];

  /// 앞부분(헤더)만 읽은 기록.
  final List<String> rangeReads = <String>[];

  static Uint8List? _tallPng;

  @override
  String get kind => 'net';

  @override
  String get rootLabel => 'NAS';

  @override
  Future<List<LocalEntry>> list(String id) async {
    lists.add(id);
    return tree[id] ?? <LocalEntry>[];
  }

  @override
  Future<String> readToCache(String id, String name) async {
    reads.add(id);
    final File f = File('${cacheDir.path}${Platform.pathSeparator}$name');
    if (!f.existsSync()) f.writeAsBytesSync(_png);
    return f.path;
  }

  @override
  Future<void> rename(String id, bool isDir, String newName) async {}

  @override
  Future<void> delete(String id, bool isDir) async {}

  @override
  /// 앞부분만 주는 흉내: 2x6 PNG를 만들어 [offset]부터 [length]만큼 돌려준다.
  @override
  Future<Uint8List?> readRange(String id, int offset, int length) async {
    rangeReads.add(id);
    final Uint8List all = _tallPng ??= await _pngOfSize(2, 6);
    if (offset >= all.length) return Uint8List(0);
    final int end = (offset + length).clamp(0, all.length);
    return Uint8List.sublistView(all, offset, end);
  }
  @override
  Future<Uint8List?> thumbBytes(String id, {int size = 400}) async => null;
  @override
  Future<void> move(String id, bool isDir, String destDirId) async {
    throw UnsupportedError('move');
  }

  @override
  Future<void> copy(String id, bool isDir, String destDirId) async {
    throw UnsupportedError('copy');
  }
  Future<void> createDir(String parentId, String name) async {}

  @override
  Future<List<LocalEntry>> search(String rootId, String query,
          {int limit = 300}) async =>
      <LocalEntry>[];

  @override
  void dispose() {}
}

void main() {
  late Directory cacheDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{'fsMode': 'direct'});
    await SettingsStore.init();
    SettingsStore.instance.setFsSource('direct');
    cacheDir = Directory.systemTemp.createTempSync('laf_net');
  });

  tearDown(() {
    ThumbDiskCache.debugDirOverride = null;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    try {
      if (cacheDir.existsSync()) cacheDir.deleteSync(recursive: true);
    } on FileSystemException {
      // 임시 폴더는 OS가 정리한다.
    }
  });

  testWidgets('네트워크 소스를 주면 그 목록을 갤러리모드 타일로 보여준다',
      (WidgetTester tester) async {
    final _FakeNetSource src = _FakeNetSource(<String, List<LocalEntry>>{
      '': <LocalEntry>[
        const LocalEntry(name: 'sub', id: 'sub', isDir: true),
        const LocalEntry(name: 'a.png', id: 'sub/a.png', isDir: false),
      ],
    }, cacheDir);

    await tester.pumpWidget(
      MaterialApp(
        home: GalleryModeScreen(
          chrome: ScrollChromeController(),
          source: src,
          startPath: '',
        ),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(find.text('sub'), findsOneWidget);
    expect(find.text('a.png'), findsOneWidget);
    expect(src.lists, contains(''));

    // 폴더를 누르면 그 폴더를 다시 조회한다.
    await tester.tap(find.text('sub'));
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(src.lists, contains('sub'));
  });

  testWidgets('네트워크 사진도 실제 비율로 스태거드 배치된다', (WidgetTester tester) async {
    await AspectStore.init();
    // 지난번에 잰 비율(세로로 긴 2:1)이 저장돼 있는 상태.
    AspectStore.instance.put('a.png', 2.0);
    SettingsStore.instance.setEntryViewMode(EntryViewMode.staggered);

    final _FakeNetSource src = _FakeNetSource(<String, List<LocalEntry>>{
      '': <LocalEntry>[
        const LocalEntry(name: 'a.png', id: 'a.png', isDir: false),
        const LocalEntry(name: 'b.png', id: 'b.png', isDir: false),
      ],
    }, cacheDir);

    await tester.pumpWidget(
      MaterialApp(
        home: GalleryModeScreen(
          chrome: ScrollChromeController(),
          source: src,
          startPath: '',
        ),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    final EntryView view = tester.widget<EntryView>(find.byType(EntryView));
    final EntryItem item = view.items.firstWhere(
      (EntryItem i) => i.title == 'a.png',
    );
    expect(
      item.aspect,
      closeTo(2.0, 0.01),
      reason: '네트워크 항목도 저장해 둔 비율로 배치돼야 한다',
    );
  });
  testWidgets('같은 네트워크 파일은 디스크 캐시에서 다시 쓴다(재다운로드 없음)',
      (WidgetTester tester) async {
    ThumbDiskCache.debugDirOverride =
        Directory('${cacheDir.path}${Platform.pathSeparator}thumbs');
    await ThumbDiskCache.init();
    // 상한을 크게 두어 이 테스트에서는 지워지지 않게 한다.
    ThumbDiskCache.instance.maxBytes = 10 * 1024 * 1024;

    final _FakeNetSource src = _FakeNetSource(<String, List<LocalEntry>>{
      '': <LocalEntry>[
        const LocalEntry(name: 'a.png', id: 'a.png', isDir: false),
      ],
    }, cacheDir);

    Future<void> openOnce() async {
      await tester.pumpWidget(
        MaterialApp(
          home: GalleryModeScreen(
            chrome: ScrollChromeController(),
            source: src,
            startPath: '',
          ),
        ),
      );
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
    }

    await openOnce();
    expect(src.reads.length, 1, reason: '처음에는 한 번 받는다');

    // 화면을 새로 열어도(방문 기록 없음) 디스크 캐시에서 꺼내 쓴다.
    await openOnce();
    expect(
      src.reads.length,
      1,
      reason: '디스크 캐시가 있으면 다시 내려받지 않는다',
    );
  });
  testWidgets('네트워크 사진은 앞부분만 받아 비율을 잡는다(전체 다운로드 없음)',
      (WidgetTester tester) async {
    await AspectStore.init();
    ThumbDiskCache.debugDirOverride =
        Directory('${cacheDir.path}${Platform.pathSeparator}thumbs');
    await ThumbDiskCache.init();
    SettingsStore.instance.setEntryViewMode(EntryViewMode.staggered);

    final _FakeNetSource src = _FakeNetSource(<String, List<LocalEntry>>{
      '': <LocalEntry>[
        const LocalEntry(
          name: 'tall.png',
          id: 'tall.png',
          isDir: false,
          size: 999999,
        ),
      ],
    }, cacheDir);

    await tester.pumpWidget(
      MaterialApp(
        home: GalleryModeScreen(
          chrome: ScrollChromeController(),
          source: src,
          startPath: '',
        ),
      ),
    );
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }

    expect(
      src.rangeReads,
      contains('tall.png'),
      reason: '앞부분(헤더)만 읽어 비율을 잡는다',
    );
    final EntryView view = tester.widget<EntryView>(find.byType(EntryView));
    final EntryItem item = view.items.firstWhere(
      (EntryItem i) => i.title == 'tall.png',
    );
    expect(item.aspect, closeTo(3.0, 0.05), reason: '2x6 그림이면 3.0' );
  });
  testWidgets('네트워크 폴더는 보일 때 1단계 목록에서 첫 사진을 표지로 쓴다',
      (WidgetTester tester) async {
    final _FakeNetSource src = _FakeNetSource(<String, List<LocalEntry>>{
      '': <LocalEntry>[
        const LocalEntry(name: 'sub', id: 'sub', isDir: true),
      ],
      'sub': <LocalEntry>[
        const LocalEntry(name: 'note.txt', id: 'sub/note.txt', isDir: false),
        const LocalEntry(name: 'pic.png', id: 'sub/pic.png', isDir: false),
      ],
    }, cacheDir);

    await tester.pumpWidget(
      MaterialApp(
        home: GalleryModeScreen(
          chrome: ScrollChromeController(),
          source: src,
          startPath: '',
        ),
      ),
    );
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }

    expect(
      src.lists,
      contains('sub'),
      reason: '표지를 찾으려고 그 폴더를 한 번 조회한다',
    );
    expect(
      src.reads,
      contains('sub/pic.png'),
      reason: '첫 사진을 표지로 받는다(글자 파일은 건너뛴다)',
    );
    expect(find.text('sub'), findsOneWidget);
  });
  testWidgets('네트워크는 미디어 전용 폴더 확인을 하지 않는다(원격 조회 최소화)',
      (WidgetTester tester) async {
    final _FakeNetSource src = _FakeNetSource(<String, List<LocalEntry>>{
      '': <LocalEntry>[
        const LocalEntry(name: 'sub', id: 'sub', isDir: true),
        const LocalEntry(name: 'a.png', id: 'a.png', isDir: false),
      ],
      'sub': <LocalEntry>[
        const LocalEntry(name: 'note.txt', id: 'sub/note.txt', isDir: false),
      ],
    }, cacheDir);

    // 폴더 미리보기처럼 미디어 전용으로 열어도 하위 폴더를 뒤지지 않는다.
    await tester.pumpWidget(
      MaterialApp(
        home: GalleryModeScreen(
          chrome: ScrollChromeController(),
          source: src,
          startPath: '',
          mediaOnly: true,
        ),
      ),
    );
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }

    // 현재 폴더 + 보이는 폴더의 표지 확인(1단계)까지만 조회한다(하위로 더 들어가지 않음).
    expect(
      src.lists,
      <String>['', 'sub'],
      reason: '깊은 스캔 없이 표지 확인 1단계만 한다',
    );
    expect(find.text('sub'), findsOneWidget, reason: '감춤 없이 그대로 보인다');
  });
  testWidgets('네트워크 항목을 누르면 리딩모드가 지연 경로로 열린다',
      (WidgetTester tester) async {
    final _FakeNetSource src = _FakeNetSource(<String, List<LocalEntry>>{
      '': <LocalEntry>[
        const LocalEntry(name: 'a.png', id: 'a.png', isDir: false),
        const LocalEntry(name: 'b.png', id: 'b.png', isDir: false),
      ],
    }, cacheDir);

    await tester.pumpWidget(
      MaterialApp(
        home: GalleryModeScreen(
          chrome: ScrollChromeController(),
          source: src,
          startPath: '',
        ),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    await tester.tap(find.text('a.png'));
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }

    final ReadingModeScreen reader =
        tester.widget<ReadingModeScreen>(find.byType(ReadingModeScreen));
    expect(reader.items.length, 2);
    // 네트워크 항목은 미리 내려받지 않고 필요할 때 해석한다.
    expect(reader.items.every((ReadingItem it) => it.resolvePath != null), isTrue);
  });

  test('GalleryRequest.network는 서버 id를 담는다', () {
    const GalleryRequest r = GalleryRequest.network('abc');
    expect(r.scope, GalleryScope.network);
    expect(r.path, 'abc');
  });

  testWidgets('탐색기에서 없는 네트워크 서버 요청이면 안내 화면을 보여준다',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{'fsMode': 'direct'});
    await SettingsStore.init();
    SettingsStore.instance.setFsSource('direct');
    await NetworkStore.init();

    await tester.pumpWidget(
      MaterialApp(
        home: ExplorerTabRoot(
          chrome: ScrollChromeController(),
          initial: const GalleryRequest.network('없는서버'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    // 소스가 없으니 네트워크를 건드리지 않고 안내만 보여준다.
    expect(find.byType(GalleryModeScreen), findsNothing);
    expect(find.textContaining('네트워크'), findsWidgets);
  });
}
