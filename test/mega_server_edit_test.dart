import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/server_edit_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// MEGA 폴더 링크 키(16바이트 → base64url 22자).
const String _key22 = 'AAAAAAAAAAAAAAAAAAAAAA';

Finder _megaSegment() => find.descendant(
      of: find.byType(SegmentedButton<String>),
      matching: find.text('MEGA'),
    );

/// 편집 다이얼로그를 열고, 저장 결과를 [onResult]로 받는다.
Future<void> _pumpEditor(
  WidgetTester tester,
  void Function(SavedServer?) onResult,
) async {
  // 다이얼로그가 세로로 길어 넓은 화면에서 연다(세그먼트 MEGA도 보이게).
  tester.view.physicalSize = const Size(1200, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async => onResult(await showServerEditor(context)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(_megaSegment());
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
  });

  testWidgets('MEGA: 공유 링크만으로 저장된다(로그인 없이)', (
    WidgetTester tester,
  ) async {
    SavedServer? saved;
    await _pumpEditor(tester, (SavedServer? s) => saved = s);

    // 링크/계정 두 갈래 입력이 모두 보인다.
    expect(find.text('공유 링크 (선택)'), findsOneWidget);
    expect(find.text('MEGA 이메일'), findsOneWidget);

    final String link = 'https://mega.nz/folder/AbCdEf12#$_key22';
    await tester.enterText(
      find.widgetWithText(TextField, '공유 링크 (선택)'),
      link,
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.protocol, 'mega');
    expect(saved!.host, 'mega');
    expect(saved!.link, link);
    expect(saved!.user, isEmpty, reason: '링크 모드는 계정이 필요 없다');
  });

  testWidgets('MEGA: 계정 모드는 이메일/비밀번호로 저장된다', (
    WidgetTester tester,
  ) async {
    SavedServer? saved;
    await _pumpEditor(tester, (SavedServer? s) => saved = s);

    await tester.enterText(
      find.widgetWithText(TextField, 'MEGA 이메일'),
      'me@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'MEGA 비밀번호'),
      'secret',
    );
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.protocol, 'mega');
    expect(saved!.link, isEmpty);
    expect(saved!.user, 'me@example.com');
    expect(saved!.pass, 'secret');
  });
}
