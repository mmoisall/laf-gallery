import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/external_open.dart';
import 'package:laf_gallery/widgets/shortcut_settings_dialog.dart';

Future<void> _pump(
  WidgetTester tester, {
  required String name,
  required bool isFolder,
  required void Function(PinnedOpenMode?) onResult,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                final PinnedOpenMode? mode = await showShortcutModeDialog(
                  context,
                  name: name,
                  isFolder: isFolder,
                );
                onResult(mode);
              },
              child: const Text('바로가기'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('바로가기'));
  await tester.pump();
}

void main() {
  testWidgets('책은 리딩/미리보기/갤러리/외부 모드를 각각 고를 수 있다', (WidgetTester tester) async {
    PinnedOpenMode? result;
    await _pump(
      tester,
      name: 'book.cbz',
      isFolder: false,
      onResult: (PinnedOpenMode? value) => result = value,
    );

    for (final PinnedOpenMode mode in PinnedOpenMode.values) {
      expect(find.byKey(Key('shortcut_mode_${mode.name}')), findsOneWidget);
    }

    await tester.tap(find.byKey(const Key('shortcut_mode_preview')));
    await tester.pump();
    expect(result, PinnedOpenMode.preview);
  });

  testWidgets('폴더는 갤러리/미리보기 모드만 제공한다', (WidgetTester tester) async {
    PinnedOpenMode? result;
    await _pump(
      tester,
      name: 'folder',
      isFolder: true,
      onResult: (PinnedOpenMode? value) => result = value,
    );

    expect(find.byKey(const Key('shortcut_mode_read')), findsNothing);
    expect(find.byKey(const Key('shortcut_mode_gallery')), findsOneWidget);
    expect(find.byKey(const Key('shortcut_mode_preview')), findsOneWidget);

    await tester.tap(find.byKey(const Key('shortcut_mode_preview')));
    await tester.pump();
    expect(result, PinnedOpenMode.preview);
  });
}
