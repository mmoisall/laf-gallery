import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/explorer_tab_root.dart';
import 'package:laf_gallery/screens/home_screen.dart';
import 'package:laf_gallery/widgets/tab_stack.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // 기본 언어가 '시스템 따름'이므로, 테스트 환경(en_US)에서 영어로 그려지지 않게 한국어로 고정한다.
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('ko');
  });

  Future<void> boot(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryStore.init();
    await SettingsStore.init();
    await NetworkStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LafGalleryApp());
    await tester.pump();
  }

  TabStack stackOf(WidgetTester tester) {
    // 탭 스택 스코프는 홈 화면보다 위에 있다.
    final BuildContext ctx = tester.element(find.byType(HomeScreen));
    return TabStackScope.maybeOf(ctx)!;
  }

  testWidgets('하드웨어 앞으로가기 키가 탭 스택을 앞으로 보낸다',
      (WidgetTester tester) async {
    await boot(tester);
    final TabStack stack = stackOf(tester);

    stack.push(const SizedBox(key: Key('pushed')));
    await tester.pump();
    expect(stack.index, 1);
    expect(stack.canPop, isTrue);

    // 뒤로 간 상태에서 앞으로가기 키(브라우저 앞으로)를 누른다.
    stack.pop();
    await tester.pump();
    expect(stack.index, 0);
    expect(stack.canForward, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.browserForward);
    await tester.pump();
    expect(stack.index, 1);
  });

  testWidgets('화면이 앞으로가기를 가로채면 그 화면이 처리한다',
      (WidgetTester tester) async {
    await boot(tester);
    final TabStack stack = stackOf(tester);

    stack.push(const SizedBox(key: Key('pushed')));
    await tester.pump();
    stack.pop();
    await tester.pump();

    int handled = 0;
    stack.interceptForward = () {
      handled++;
      return true;
    };
    await tester.sendKeyEvent(LogicalKeyboardKey.browserForward);
    await tester.pump();

    expect(handled, 1);
    expect(stack.index, 0); // 화면이 처리했으므로 스택은 안 움직인다.
    stack.interceptForward = null;
  });

  testWidgets('Alt+→ 도 앞으로가기로 동작한다', (WidgetTester tester) async {
    await boot(tester);
    final TabStack stack = stackOf(tester);

    stack.push(const SizedBox(key: Key('pushed')));
    await tester.pump();
    stack.pop();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(stack.index, 1);
  });

  // 탭 바 버튼(라벨 텍스트를 감싼 InkWell).
  Finder tabButton(String label) => find.ancestor(
        of: find.text(label),
        matching: find.byType(InkWell),
      );

  Future<void> doubleTap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('탭 버튼 더블클릭이 겹친 화면을 닫고 기본화면으로 돌아간다',
      (WidgetTester tester) async {
    await boot(tester);

    // 탐색기 탭을 한 번 열어 그 탭의 스택을 만들어 둔다.
    await tester.tap(tabButton('탐색기'));
    await tester.pumpAndSettle();
    final TabStack explorer = TabStackScope.maybeOf(
      tester.element(find.byType(ExplorerTabRoot)),
    )!;
    // 다시 홈 탭으로 돌아온다(이제 탭 바가 보인다).
    await tester.tap(tabButton('홈'));
    await tester.pumpAndSettle();

    // 홈에 있는 동안 탐색기 탭에는 화면이 겹쳐 있다.
    explorer.push(const SizedBox(key: Key('pushed')));
    await tester.pump();
    expect(explorer.index, 1);

    // 탐색기 탭 버튼을 더블클릭하면 그 탭으로 넘어가며 기본화면이 된다.
    await doubleTap(tester, tabButton('탐색기'));
    expect(explorer.index, 0);
    expect(explorer.canPop, isFalse);
  });

  testWidgets('스택이 비어 있을 때 탭 더블클릭은 아무 일도 하지 않는다',
      (WidgetTester tester) async {
    await boot(tester);
    final TabStack stack = stackOf(tester);
    expect(stack.isAtRoot, isTrue);

    await doubleTap(tester, tabButton('홈'));

    expect(stack.index, 0);
    expect(stack.canPop, isFalse);
  });
}
