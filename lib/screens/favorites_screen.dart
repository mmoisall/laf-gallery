import 'package:flutter/material.dart';

import '../data/favorites_store.dart';
import '../data/settings_store.dart';
import '../widgets/entry_view.dart';
import '../widgets/shell_insets.dart';
import 'open_file.dart';

/// 즐겨찾기한 폴더/파일 목록. 그리드/스태거드/자세히/간결 보기와 핀치 줌을 지원한다.
class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final double strip = ShellInsets.stripOf(context);
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(kToolbarHeight + strip),
        child: Padding(
          padding: EdgeInsets.only(top: strip),
          child: AppBar(title: const Text('즐겨찾기')),
        ),
      ),
      body: ListenableBuilder(
        listenable: FavoritesStore.instance,
        builder: (BuildContext context, _) {
          final List<FavoriteEntry> entries = FavoritesStore.instance.entries;
          return EntryView(
            mode: SettingsStore.instance.entryViewMode,
            columns: SettingsStore.instance.entryColumns,
            scrollPadding: EdgeInsets.only(top: strip),
            onZoomIn: SettingsStore.instance.zoomInEntries,
            onZoomOut: SettingsStore.instance.zoomOutEntries,
            empty: const Center(child: Text('즐겨찾기가 비어 있습니다')),
            items: <EntryItem>[
              for (final FavoriteEntry e in entries)
                EntryItem(
                  id: e.id,
                  title: e.name,
                  subtitle: e.isFolder ? e.location : null,
                  group: e.location.isEmpty ? null : ancestorLabel(e.location),
                  thumb: Icon(
                    e.isFolder
                        ? Icons.folder_outlined
                        : Icons.insert_drive_file_outlined,
                    size: 40,
                  ),
                  trailing: IconButton(
                    tooltip: '즐겨찾기 해제',
                    icon: const Icon(Icons.star, size: 20),
                    onPressed: () => FavoritesStore.instance.remove(e.id),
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
}
