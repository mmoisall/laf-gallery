import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/archive_utils.dart';
import '../data/external_open.dart';
import '../data/file_kinds.dart';
import '../data/history_store.dart';
import '../data/path_utils.dart';
import '../data/settings_store.dart';
import '../widgets.dart';
import '../widgets/tab_stack.dart';
import 'book_gallery_screen.dart';
import 'book_preview_screen.dart';
import 'folder_preview_screen.dart';
import 'gallery_mode_screen.dart';
import 'reading_mode_screen.dart';

/// 로컬 파일을 종류에 맞춰 연다.
///
/// - 사진 · 동영상 · 책파일(zip · cbz · rar · cbr · 7z · cb7 · pdf) · 텍스트
///   → 리딩모드(항목 하나짜리)
/// - 책파일을 [fromExternal]로 열면 기본은 리딩모드다. 설정에서 미리보기를
///   켠 경우에만 기존 책 미리보기 화면을 쓴다.
/// - 그 밖의 파일 → 연결프로그램
Future<void> openLocalFile(
  BuildContext context,
  String path, {
  bool fromExternal = false,
}) async {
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
      // 다른 앱에서 연 책은 기본 리딩모드. 미리보기는 설정에서 옵트인한
      // 경우에만 쓴다.
      if (fromExternal && !SettingsStore.instance.externalBookPreview) {
        await openBookReading(context, path: path, name: name);
      } else {
        await showBookPreview(context, path: path, name: name);
      }
    case FileKind.text:
      _openReadingMode(context, ReadingItem.text(name, path), name);
    case FileKind.folder:
    case FileKind.other:
      await openWithExternal(context, path, name);
  }
}

/// 책 파일을 리딩모드로 연다.
///
/// 기록이 있으면 [ask]가 참일 때 '이어보기 / 처음부터'를 물어본다.
/// [startPage]를 주면 그 페이지부터(0부터) 시작하고 묻지 않는다.
Future<void> openBookReading(
  BuildContext context, {
  required String path,
  required String name,
  bool ask = true,
  int? startPage,
}) async {
  final FileKind kind = fileKindOf(name);
  // 책은 항상 기록한다(읽던 위치는 리딩모드가 갱신).
  if (kind == FileKind.book) {
    HistoryStore.instance.record(
      id: path,
      name: name,
      kind: HistoryKind.book,
      location: path.length > name.length
          ? path.substring(0, path.length - name.length)
          : '',
    );
  }

  int page = startPage ?? 0;
  if (startPage == null && ask) {
    final HistoryEntry? e = HistoryStore.instance.byId(path);
    if (e != null && e.lastPage > 1) {
      final int? choice = await showDialog<int>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
          content: Text(
            e.pageCount > 0
                ? '${tr('보던 ')}${e.lastPage}${tr('페이지')} '
                    '(${e.lastPage} / ${e.pageCount} · '
                    '${(e.lastPage / e.pageCount * 100).round()}%)'
                : '${tr('보던 ')}${e.lastPage}${tr('페이지')}',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(0),
              child: Text(tr('처음부터')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(1),
              child: Text(tr('이어보기')),
            ),
          ],
        ),
      );
      if (choice == null) return; // 취소(바깥 탭).
      if (choice == 1) page = e.lastPage - 1;
    }
  }
  if (!context.mounted) return;
  _openReadingMode(
    context,
    ReadingItem.book(name, path),
    name,
    startPage: page,
  );
}

void _openReadingMode(
  BuildContext context,
  ReadingItem item,
  String title, {
  int? startPage,
}) {
  final Widget screen = ReadingModeScreen(
    items: <ReadingItem>[item],
    title: title,
    startPage: startPage,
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

/// 연결프로그램으로 넘긴다(안드로이드 기본 '연결 프로그램' 선택창).
Future<void> openWithExternal(
  BuildContext context,
  String path,
  String name,
) async {
  bool ok;
  try {
    // packageName을 주지 않으면 시스템 선택창(삼성 '연결 프로그램')이 뜬다.
    ok = await ExternalOpen.openWith(path, mimeType: mimeTypeForName(name));
  } catch (_) {
    ok = false;
  }
  if (!context.mounted) return;
  if (!ok) _toast(context, tr('이 파일을 열 수 있는 앱이 없습니다'));
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

/// 홈 화면 바로가기로 들어온 경로를 연다.
///
/// [mode]는 그 바로가기에서 고른 방식이다. 기본값은 기존 동작(책/미디어는
/// 리딩모드, 폴더는 갤러리모드)이다.
Future<void> openPinnedPath(
  BuildContext context,
  String path, {
  PinnedOpenMode mode = PinnedOpenMode.read,
}) async {
  if (path.isEmpty) return;
  final String name = baseName(path);
  final bool isFolder = Directory(path).existsSync();
  final FileKind kind = isFolder ? FileKind.folder : fileKindOf(name);

  if (mode == PinnedOpenMode.external) {
    await openWithExternal(context, path, name);
    return;
  }

  if (isFolder) {
    if (mode == PinnedOpenMode.preview) {
      await showFolderPreview(context, path: path, name: name);
      return;
    }
    pushIntoTab(
      context,
      GalleryModeScreen(
        chrome: ScrollChromeController(),
        startPath: path,
      ),
    );
    return;
  }

  if (mode == PinnedOpenMode.preview) {
    if (kind == FileKind.book) {
      await showBookPreview(context, path: path, name: name);
      return;
    }
    final String parent = parentOf(path);
    await showFolderPreview(
      context,
      path: parent,
      name: baseName(parent),
      focusPath: path,
    );
    return;
  }

  if (mode == PinnedOpenMode.gallery) {
    if (kind == FileKind.book) {
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) =>
                BookGalleryScreen(path: path, name: name),
          ),
        ),
      );
      return;
    }
    final String parent = parentOf(path);
    pushIntoTab(
      context,
      GalleryModeScreen(
        chrome: ScrollChromeController(),
        startPath: parent,
        highlightPath: path,
        mediaOnly: true,
      ),
    );
    return;
  }

  if (kind == FileKind.book) {
    await openBookReading(context, path: path, name: name);
    return;
  }
  await openLocalFile(context, path);
}
