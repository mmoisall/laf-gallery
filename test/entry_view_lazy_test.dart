import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<EntryItem> _items(int n, {double aspect = 1}) => <EntryItem>[
      for (int i = 0; i < n; i++)
        EntryItem(
          id: 'item-$i',
          title: '이름 $i',
          aspect: aspect,
          onTap: () {},
        ),
    ];

Future<void> _pump(
  WidgetTester tester, {
  required List<EntryItem> items,
  EntryViewMode mode = EntryViewMode.grid,
  double tileRadius = 6,
  int Function(EntryItem, double)? onThumb,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EntryView(
          items: items,
          mode: mode,
          columns: 4,
          tileRadius: tileRadius,
          thumbBuilder: (EntryItem item, double extent) {
            onThumb?.call(item, extent);
            return Container(color: const Color(0xFF222222));
          },
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
  });

  testWidgets('항목이 수천 개여도 화면에 보이는 타일만 만든다(그리드)', (WidgetTester tester) async {
    int built = 0;
    await _pump(
      tester,
      items: _items(3000),
      onThumb: (EntryItem _, double _) => built++,
    );
    expect(built, greaterThan(0));
    // 한 화면에 들어가는 정도만 만들어야 한다(예전에는 3000개를 한 번에 만들었다).
    expect(built, lessThan(200));
  });

  testWidgets('스태거드도 띠 단위로 지연 생성한다', (WidgetTester tester) async {
    int built = 0;
    await _pump(
      tester,
      items: _items(3000, aspect: 1.4),
      mode: EntryViewMode.staggered,
      onThumb: (EntryItem _, double _) => built++,
    );
    expect(built, greaterThan(0));
    expect(built, lessThan(300));
  });

  testWidgets('자세히·간결 목록도 지연 생성한다', (WidgetTester tester) async {
    for (final EntryViewMode mode in <EntryViewMode>[
      EntryViewMode.detail,
      EntryViewMode.compact,
    ]) {
      await _pump(tester, items: _items(3000), mode: mode);
      // 화면 밖 행은 만들어지지 않는다.
      expect(find.text('이름 2999'), findsNothing, reason: '$mode');
      expect(find.byType(ListTile).evaluate().length, lessThan(60));
    }
  });

  testWidgets('tileRadius 0이면 타일에 라운딩을 씌우지 않는다', (WidgetTester tester) async {
    await _pump(tester, items: _items(4), tileRadius: 0);
    // 타일 자체에는 ClipRRect가 없어야 한다(사진이 각지게 나온다).
    expect(find.byType(ClipRRect), findsNothing);
    await _pump(tester, items: _items(4));
    expect(find.byType(ClipRRect), findsWidgets);
  });

  testWidgets('타일 이름 라벨은 전체갤 표준(그림자 3, 9px)을 따른다',
      (WidgetTester tester) async {
    await _pump(tester, items: _items(1));
    final Text label = tester.widget<Text>(find.text('이름 0'));
    expect(label.style?.shadows, isNotNull);
    expect(label.style!.shadows!.length, 1);
    expect(label.style!.shadows!.first.blurRadius, 3);
    expect(label.style?.fontSize, 9);
    expect(label.style?.fontWeight, FontWeight.w600);
  });

  testWidgets('showLabel=false면 이름 라벨을 아예 그리지 않는다', (WidgetTester tester) async {
    await _pump(
      tester,
      items: <EntryItem>[
        const EntryItem(id: 'a', title: '숨긴 이름', showLabel: false),
        const EntryItem(id: 'b', title: '보이는 이름'),
      ],
    );
    expect(find.text('숨긴 이름'), findsNothing);
    expect(find.text('보이는 이름'), findsOneWidget);
  });
}
