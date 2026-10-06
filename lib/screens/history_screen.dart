import 'package:flutter/material.dart';

import '../data/history_store.dart';
import '../data/settings_store.dart';
import '../widgets/entry_view.dart';
import '../widgets/shell_insets.dart';
import 'open_file.dart';

/// 최근 열람한 파일/폴더와 읽기 진행도를 보여준다.
/// 그리드/스태거드/자세히/간결 보기와 핀치 줌을 지원한다.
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
            title: const Text('히스토리'),
            actions: <Widget>[
              ListenableBuilder(
                listenable: HistoryStore.instance,
                builder: (BuildContext context, _) => IconButton(
                  tooltip: '기록 비우기',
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
          return EntryView(
            mode: SettingsStore.instance.entryViewMode,
            columns: SettingsStore.instance.entryColumns,
            onZoomIn: SettingsStore.instance.zoomInEntries,
            onZoomOut: SettingsStore.instance.zoomOutEntries,
            empty: const Center(child: Text('아직 열람 기록이 없습니다')),
            items: <EntryItem>[
              for (final HistoryEntry e in entries)
                EntryItem(
                  id: e.id,
                  title: e.name,
                  subtitle: _subtitle(e),
                  group: e.location.isEmpty ? null : ancestorLabel(e.location),
                  thumb: Icon(
                    e.isFolder
                        ? Icons.folder_outlined
                        : Icons.insert_drive_file_outlined,
                    size: 40,
                  ),
                  trailing: IconButton(
                    tooltip: '기록에서 제거',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => HistoryStore.instance.remove(e.id),
                  ),
                  onTap: () {
                    if (e.isFolder) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('폴더: ${e.location}')),
                      );
                      return;
                    }
                    openLocalFile(context, e.id);
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  String? _subtitle(HistoryEntry e) {
    final String progress =
        e.progress > 0 ? '${(e.progress * 100).floor()}%' : '';
    final String where = e.location;
    if (progress.isEmpty && where.isEmpty) return null;
    if (progress.isEmpty) return where;
    if (where.isEmpty) return progress;
    return '$progress · $where';
  }
}
