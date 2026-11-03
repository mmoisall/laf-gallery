import 'dart:io';

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/history_store.dart';
import '../data/path_utils.dart';
import '../widgets/shell_insets.dart';
import 'book_preview_screen.dart';
import 'folder_preview_screen.dart';
import 'open_file.dart';

/// 최근 열람 기록과 보던 위치를 보여주고 이어보기를 제공한다.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final double strip = ShellInsets.stripOf(context);
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(kToolbarHeight + strip),
        child: Padding(
          padding: EdgeInsets.only(top: strip),
          child: AppBar(
            title: Text(tr('히스토리')),
            actions: <Widget>[
              ListenableBuilder(
                listenable: HistoryStore.instance,
                builder: (BuildContext context, _) => IconButton(
                  tooltip: tr('기록 비우기'),
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: HistoryStore.instance.entries.isEmpty
                      ? null
                      : () => HistoryStore.instance.clear(),
                ),
              ),
            ],
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: HistoryStore.instance,
        builder: (BuildContext context, _) {
          final List<HistoryEntry> entries = HistoryStore.instance.entries;
          if (entries.isEmpty) {
            return Center(child: Text(tr('아직 열람 기록이 없습니다')));
          }
          return ListView.separated(
            padding: EdgeInsets.only(top: strip + 4, bottom: 24),
            itemCount: entries.length,
            separatorBuilder: (BuildContext _, int _) =>
                const Divider(height: 1),
            itemBuilder: (BuildContext context, int i) {
              final HistoryEntry e = entries[i];
              return _HistoryTile(
                entry: e,
                onOpen: () => _resume(context, e),
                onDelete: () => HistoryStore.instance.remove(e.id),
              );
            },
          );
        },
      ),
    );
  }

  /// 기록을 눌렀을 때 그 위치로 이어서 연다.
  /// 폴더 기록이 가리키는 마지막 항목의 파일 경로(없으면 null).
  ///
  /// 폴더 기록의 썸네일 자리에는 '보던 파일의 경로'가 들어 있다.
  static String? _mediaPathOf(HistoryEntry e, String folder) {
    final String? thumb = e.thumb;
    if (thumb == null || thumb.isEmpty) return null;
    if (thumb == folder) return null;
    // 그 폴더 안의 파일일 때만 쓴다(표지 캐시 경로 등은 제외).
    if (!thumb.startsWith(folder)) return null;
    return thumb;
  }

  static void _resume(BuildContext context, HistoryEntry e) {
    switch (e.kind) {
      case HistoryKind.book:
        // 갤모드·책 클릭과 같은 화면(처음부터 / 이어보기 / 갤러리모드로 열기).
        showBookPreview(context, path: e.id, name: e.name);
      case HistoryKind.folder:
        const String prefix = 'folder:';
        if (!e.id.startsWith(prefix)) {
          _toast(context, tr('폴더 위치를 알 수 없습니다'));
          return;
        }
        final String path = e.id.substring(prefix.length);
        if (path.isEmpty || (!path.contains('/') && !path.contains('\\'))) {
          _toast(context, tr('폴더 위치를 알 수 없습니다'));
          return;
        }
        // 갤모드·책 클릭과 같은 흐름: 보던 항목을 가운데에 두고 미리보기를 띄운다.
        showFolderPreview(
          context,
          path: path,
          name: e.name,
          focusPath: _mediaPathOf(e, path),
        );
      case HistoryKind.image:
      case HistoryKind.video:
        // 사진·동영상도 폴더 미리보기로(그 항목을 가운데에).
        final String parent = parentOf(e.id);
        if (parent.isEmpty) {
          openLocalFile(context, e.id);
          return;
        }
        showFolderPreview(
          context,
          path: parent,
          name: e.location.isEmpty ? parent : e.location,
          focusPath: e.id,
        );
      case HistoryKind.text:
      case HistoryKind.other:
        openLocalFile(context, e.id);
    }
  }

  static void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 기록 한 건(썸네일 + 이름 + 종류/진행도 + 보던 위치).
class _HistoryTile extends StatelessWidget {
  final HistoryEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  const _HistoryTile({
    required this.entry,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool hasFraction = entry.pageCount > 0;
    final String fraction =
        '${entry.lastPage} / ${entry.pageCount} · ${(entry.progress * 100).round()}%';
    return InkWell(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ListTile(
            leading: _Thumb(entry: entry),
            title: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SizedBox(height: 2),
                Text(
                  hasFraction
                      ? '${_kindLabel(entry.kind)} · $fraction'
                      : _kindLabel(entry.kind),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                if (entry.lastPage > 0)
                  Text(
                    tr('{n}페이지에서 계속').replaceAll('{n}', '${entry.lastPage}'),
                    style: TextStyle(color: scheme.primary, fontSize: 12),
                  ),
                Text(
                  _relativeTime(entry.viewedAt),
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            trailing: IconButton(
              tooltip: tr('기록에서 제거'),
              icon: const Icon(Icons.close, size: 20),
              onPressed: onDelete,
            ),
          ),
          if (hasFraction)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: entry.progress,
                  minHeight: 4,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 썸네일 파일이 있으면 사진으로, 없으면 종류 아이콘으로 보여준다.
class _Thumb extends StatelessWidget {
  final HistoryEntry entry;

  const _Thumb({required this.entry});

  @override
  Widget build(BuildContext context) {
    final String? thumb = entry.thumb;
    final Widget child = thumb != null &&
            thumb.isNotEmpty &&
            File(thumb).existsSync()
        ? Image.file(
            File(thumb),
            fit: BoxFit.cover,
            errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
                _icon(context),
          )
        : _icon(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(width: 48, height: 48, child: child),
    );
  }

  Widget _icon(BuildContext context) => Center(
        child: Icon(
          _kindIcon(entry.kind),
          size: 28,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
}

String _kindLabel(HistoryKind kind) => switch (kind) {
      HistoryKind.folder => tr('폴더'),
      HistoryKind.book => tr('책'),
      HistoryKind.image => tr('이미지'),
      HistoryKind.video => tr('동영상'),
      HistoryKind.text => tr('텍스트'),
      HistoryKind.other => tr('기타'),
    };

IconData _kindIcon(HistoryKind kind) => switch (kind) {
      HistoryKind.folder => Icons.folder_outlined,
      HistoryKind.book => Icons.menu_book_outlined,
      HistoryKind.image => Icons.image_outlined,
      HistoryKind.video => Icons.movie_outlined,
      HistoryKind.text => Icons.description_outlined,
      HistoryKind.other => Icons.insert_drive_file_outlined,
    };

/// 본 시각을 간단히 표기한다(방금/오늘/어제/M월 D일).
String _relativeTime(DateTime t) {
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime day = DateTime(t.year, t.month, t.day);
  final int diff = today.difference(day).inDays;
  if (diff <= 0) {
    if (now.difference(t).inMinutes < 1) return tr('방금');
    return tr('오늘');
  }
  if (diff == 1) return tr('어제');
  return tr('{m}월 {d}일')
      .replaceAll('{m}', '${t.month}')
      .replaceAll('{d}', '${t.day}');
}
