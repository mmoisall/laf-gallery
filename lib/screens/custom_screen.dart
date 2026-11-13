import 'dart:async';

import 'package:flutter/material.dart';

import '../data/albums_store.dart';
import '../data/app_text.dart';
import '../data/book_document.dart';
import '../data/custom_tab_store.dart';
import '../data/favorites_store.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'albums_screen.dart';
import 'book_preview_screen.dart';
import 'favorites_screen.dart';
import 'folder_preview_screen.dart';
import 'history_screen.dart';
import 'open_file.dart';

/// 사용자가 직접 꾸미는 Custom 탭.
///
/// 다른 화면의 표시 설정을 모아 둔 곳이 아니라, 이 탭에 놓을 바로가기와
/// 기본 화면을 추가·정렬·삭제하는 개인 대시보드다.
class CustomScreen extends StatefulWidget {
  const CustomScreen({super.key});

  @override
  State<CustomScreen> createState() => _CustomScreenState();
}

class _CustomScreenState extends State<CustomScreen> {
  bool _editing = false;

  @override
  Widget build(BuildContext context) {
    final double strip = ShellInsets.stripOf(context);
    final CustomTabStore store = CustomTabStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, _) => Scaffold(
        appBar: PreferredSize(
          preferredSize: Size.fromHeight(kToolbarHeight + strip),
          child: Padding(
            padding: EdgeInsets.only(top: strip),
            child: AppBar(
              title: Text(tr('커스텀')),
              actions: <Widget>[
                if (!store.isEmpty)
                  IconButton(
                    tooltip: _editing ? tr('완료') : tr('편집'),
                    icon: Icon(_editing ? Icons.done : Icons.edit_outlined),
                    onPressed: () => setState(() => _editing = !_editing),
                  ),
                IconButton(
                  tooltip: tr('항목 추가'),
                  icon: const Icon(Icons.add),
                  onPressed: () => _showAddSheet(context),
                ),
              ],
            ),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: store.isEmpty
                ? _empty(context)
                : (_editing
                      ? _editList(context, store)
                      : _grid(context, store)),
          ),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.dashboard_customize_outlined,
              size: 56,
              color: scheme.primary,
            ),
            const SizedBox(height: 14),
            Text(
              tr('나만의 커스텀 탭'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              tr('자주 쓰는 화면이나 즐겨찾기 바로가기를 추가해 보세요.'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () => _showAddSheet(context),
              icon: const Icon(Icons.add),
              label: Text(tr('항목 추가')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(BuildContext context, CustomTabStore store) {
    final List<CustomTabItem> items = store.items;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final int columns = c.maxWidth >= 600 ? 3 : 2;
        const double gap = 12;
        final double width = (c.maxWidth - 32 - gap * (columns - 1)) / columns;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: <Widget>[
            Text(
              tr('내가 고른 바로가기'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                for (final CustomTabItem item in items)
                  SizedBox(
                    width: width,
                    child: _CustomTile(
                      item: item,
                      onTap: () => _open(context, item),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _editList(BuildContext context, CustomTabStore store) {
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
      itemCount: store.items.length,
      onReorderItem: (int oldIndex, int newIndex) =>
          store.reorder(oldIndex, newIndex),
      itemBuilder: (BuildContext context, int i) {
        final CustomTabItem item = store.items[i];
        return Material(
          key: ValueKey<String>(item.id),
          color: Colors.transparent,
          child: ListTile(
            leading: Icon(_icon(item)),
            title: Text(_title(item)),
            subtitle: _subtitle(item).isEmpty ? null : Text(_subtitle(item)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: tr('삭제'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => store.remove(item.id),
                ),
                ReorderableDragStartListener(
                  index: i,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showAddSheet(BuildContext context) async {
    final CustomTabStore store = CustomTabStore.instance;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheet) {
        final List<CustomTabItem> builtins = <CustomTabItem>[
          for (final CustomTabKind kind in <CustomTabKind>[
            CustomTabKind.favorites,
            CustomTabKind.history,
            CustomTabKind.albums,
            CustomTabKind.library,
          ])
            CustomTabItem.builtin(kind),
        ].where((CustomTabItem e) => !store.contains(e.id)).toList();
        final List<FavoriteEntry> shortcuts = FavoritesStore.instance.entries
            .where((FavoriteEntry e) => e.kind == FavoriteKind.shortcut)
            .toList();
        return SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Text(
                  tr('항목 추가'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (builtins.isNotEmpty) ...<Widget>[
                Text(
                  tr('기본 화면'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                for (final CustomTabItem item in builtins)
                  ListTile(
                    leading: Icon(_icon(item)),
                    title: Text(_title(item)),
                    subtitle: Text(_subtitle(item)),
                    onTap: () {
                      store.add(item);
                      Navigator.of(sheet).pop();
                    },
                  ),
              ],
              if (shortcuts.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  tr('즐겨찾기 바로가기'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                for (final FavoriteEntry e in shortcuts)
                  if (!store.contains('shortcut:${e.path}'))
                    ListTile(
                      leading: Icon(
                        e.isFolder
                            ? Icons.folder_outlined
                            : Icons.insert_drive_file_outlined,
                      ),
                      title: Text(e.name),
                      subtitle: Text(
                        e.path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        store.add(
                          CustomTabItem(
                            id: 'shortcut:${e.path}',
                            kind: CustomTabKind.shortcut,
                            title: e.name,
                            subtitle: e.isFolder ? tr('폴더') : tr('파일'),
                            path: e.path,
                            isFolder: e.isFolder,
                          ),
                        );
                        Navigator.of(sheet).pop();
                      },
                    ),
              ],
              if (builtins.isEmpty && shortcuts.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    tr('추가할 수 있는 항목이 없습니다. 즐겨찾기에서 폴더나 파일을 먼저 추가하세요.'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _open(BuildContext context, CustomTabItem item) {
    switch (item.kind) {
      case CustomTabKind.favorites:
        pushIntoTab(context, const FavoritesScreen());
      case CustomTabKind.history:
        pushIntoTab(context, const HistoryScreen());
      case CustomTabKind.albums:
        pushIntoTab(context, const AlbumsScreen());
      case CustomTabKind.library:
        pushIntoTab(context, const AlbumsScreen(kind: CollectionKind.book));
      case CustomTabKind.network:
        break;
      case CustomTabKind.shortcut:
        final String path = item.path;
        if (path.isEmpty) return;
        if (item.isFolder) {
          showFolderPreview(context, path: path, name: item.title);
        } else if (isBookPath(path)) {
          showBookPreview(context, path: path, name: item.title);
        } else {
          unawaited(openLocalFile(context, path));
        }
    }
  }

  static String _title(CustomTabItem item) =>
      item.kind == CustomTabKind.shortcut ? item.title : tr(item.title);

  static String _subtitle(CustomTabItem item) =>
      item.kind == CustomTabKind.shortcut ? item.subtitle : tr(item.subtitle);

  static IconData _icon(CustomTabItem item) => switch (item.kind) {
    CustomTabKind.favorites => Icons.star_outline,
    CustomTabKind.history => Icons.history,
    CustomTabKind.albums => Icons.photo_library_outlined,
    CustomTabKind.library => Icons.folder_zip,
    CustomTabKind.network => Icons.dns_outlined,
    CustomTabKind.shortcut =>
      item.isFolder ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
  };
}

class _CustomTile extends StatelessWidget {
  final CustomTabItem item;
  final VoidCallback onTap;

  const _CustomTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                _CustomScreenState._icon(item),
                size: 28,
                color: scheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                _CustomScreenState._title(item),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                _CustomScreenState._subtitle(item),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
