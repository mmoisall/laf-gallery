import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/app.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/library_store.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/home_screen.dart';
import 'package:laf_gallery/widgets/tab_stack.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
}
