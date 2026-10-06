import 'package:flutter/material.dart';

import '../data/archive_utils.dart';
import '../data/external_open.dart';
import '../data/file_kinds.dart';
import '../data/history_store.dart';
import '../data/settings_store.dart';
import '../widgets/tab_stack.dart';
import 'reading_mode_screen.dart';

/// 로컬 파일을 종류에 맞춰 연다.
///
/// - 사진 · 동영상 · 책파일(zip · cbz · rar · cbr · 7z · cb7 · pdf) · 텍스트
///   → 리딩모드(항목 하나짜리)
/// - 그 밖의 파일 → 연결프로그램
Future<void> openLocalFile(BuildContext context, String path) async {
  final String name = baseName(path);
  final FileKind kind = fileKindOf(name);
  final HistoryKind hk = historyKindOf(kind);
  // 책은 항상 기록한다. 그 밖의 단일 파일은 '그 외 파일도 기록' 설정을 따른다.
  if (hk == HistoryKind.book || SettingsStore.instance.recordOtherFiles) {
    HistoryStore.instance.record(
      id: path,
      name: name,
      kind: hk,
      location: path.length > name.length
          ? path.substring(0, path.length - name.length)
          : '',
      thumb: hk == HistoryKind.image ? path : null,
    );
  }

  switch (kind) {
    case FileKind.image:
      _openReadingMode(context, ReadingItem.image(name, path), name);
    case FileKind.video:
      _openReadingMode(context, ReadingItem.video(name, path), name);
    case FileKind.book:
      _openReadingMode(context, ReadingItem.book(name, path), name);
    case FileKind.text:
      _openReadingMode(context, ReadingItem.text(name, path), name);
    case FileKind.folder:
    case FileKind.other:
      await openWithExternal(context, path, name);
  }
}

void _openReadingMode(BuildContext context, ReadingItem item, String title) {
  final Widget screen = ReadingModeScreen(
    items: <ReadingItem>[item],
    title: title,
  );
  final TabStack? stack = TabStackScope.maybeOf(context);
  if (stack != null) {
    stack.push(screen);
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => screen),
  );
}

/// 연결프로그램으로 넘긴다(없으면 안내).
Future<void> openWithExternal(
  BuildContext context,
  String path,
  String name,
) async {
  try {
    final List<OpenWithTarget> targets =
        await ExternalOpen.resolveOpeners(mimeTypeForName(name));
    if (!context.mounted) return;
    if (targets.isEmpty) {
      _toast(context, '이 파일을 열 수 있는 앱이 없습니다');
      return;
    }
    await ExternalOpen.openWith(
      path,
      mimeType: mimeTypeForName(name),
      packageName: targets.first.package,
    );
  } catch (e) {
    if (!context.mounted) return;
    _toast(context, '연결프로그램을 열지 못했습니다: $e');
  }
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}
