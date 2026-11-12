import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/external_open.dart';
import '../data/file_kinds.dart';

/// Ask which open mode a pinned home-screen shortcut should use.
///
/// The choice is stored inside that shortcut's intent, so two shortcuts for
/// the same file can open differently.
Future<PinnedOpenMode?> showShortcutModeDialog(
  BuildContext context, {
  required String name,
  required bool isFolder,
}) {
  final FileKind kind = isFolder ? FileKind.folder : fileKindOf(name);
  final List<PinnedOpenMode> modes = switch (kind) {
    FileKind.book => <PinnedOpenMode>[
      PinnedOpenMode.read,
      PinnedOpenMode.preview,
      PinnedOpenMode.gallery,
      PinnedOpenMode.external,
    ],
    FileKind.folder => <PinnedOpenMode>[
      PinnedOpenMode.gallery,
      PinnedOpenMode.preview,
    ],
    FileKind.image || FileKind.video => <PinnedOpenMode>[
      PinnedOpenMode.read,
      PinnedOpenMode.gallery,
      PinnedOpenMode.external,
    ],
    FileKind.text => <PinnedOpenMode>[
      PinnedOpenMode.read,
      PinnedOpenMode.external,
    ],
    FileKind.other => <PinnedOpenMode>[PinnedOpenMode.external],
  };
  final PinnedOpenMode initial = switch (kind) {
    FileKind.folder => PinnedOpenMode.gallery,
    FileKind.other => PinnedOpenMode.external,
    _ => PinnedOpenMode.read,
  };

  return showDialog<PinnedOpenMode>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: Text(tr('바로가기 설정')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final PinnedOpenMode mode in modes)
              ListTile(
                key: Key('shortcut_mode_${mode.name}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(_icon(mode)),
                title: Text(_label(mode)),
                selected: mode == initial,
                trailing: mode == initial
                    ? const Icon(Icons.check, size: 20)
                    : null,
                onTap: () => Navigator.of(ctx).pop(mode),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(tr('취소')),
        ),
      ],
    ),
  );
}

/// Show the per-shortcut mode dialog, then pin it.
///
/// Returns null when the user cancels, false when pinning fails, and true on
/// success.
Future<bool?> pinShortcutWithSettings(
  BuildContext context, {
  required String path,
  required String name,
  required bool isFolder,
}) async {
  final PinnedOpenMode? mode = await showShortcutModeDialog(
    context,
    name: name,
    isFolder: isFolder,
  );
  if (mode == null) return null;
  try {
    return await ExternalOpen.pinShortcut(
      filePath: path,
      label: name,
      target: mode == PinnedOpenMode.external ? 'external' : 'laf',
      mode: mode,
      mimeType: isFolder ? null : mimeTypeForName(name),
    );
  } catch (_) {
    return false;
  }
}

String _label(PinnedOpenMode mode) => switch (mode) {
  PinnedOpenMode.read => tr('리딩모드'),
  PinnedOpenMode.preview => tr('미리보기'),
  PinnedOpenMode.gallery => tr('갤러리모드'),
  PinnedOpenMode.external => tr('다른앱으로 열기'),
};

IconData _icon(PinnedOpenMode mode) => switch (mode) {
  PinnedOpenMode.read => Icons.menu_book_outlined,
  PinnedOpenMode.preview => Icons.preview_outlined,
  PinnedOpenMode.gallery => Icons.grid_view_outlined,
  PinnedOpenMode.external => Icons.open_in_new,
};
