import 'package:flutter/material.dart';

import '../data/albums_store.dart';
import '../widgets/tab_stack.dart';
import 'album_folders_screen.dart';

/// 앨범(사진 폴더) / 라이브러리(책 폴더)의 최상위 화면.
///
/// 등록된 폴더/그룹을 폴더처럼 보여주고, 가운데 + 버튼으로 등록·그룹·일괄
/// 등록을 연다. 홈 탭 안에 push된다.
class AlbumsScreen extends StatefulWidget {
  final CollectionKind kind;

  const AlbumsScreen({super.key, this.kind = CollectionKind.photo});

  @override
  State<AlbumsScreen> createState() => _AlbumsScreenState();
}

class _AlbumsScreenState extends State<AlbumsScreen> {
  late final AlbumsStore _store = AlbumsStore.forKind(widget.kind);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => popTab(context),
        ),
        title: Text(collectionTitle(widget.kind)),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddMenu,
        child: const Icon(Icons.add),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: ListenableBuilder(
        listenable: _store,
        builder: (BuildContext context, Widget? _) {
          final List<AlbumNode> items = _store.items;
          if (items.isEmpty) return _emptyView();
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: items.length,
            itemBuilder: (BuildContext context, int i) => _tile(items[i]),
          );
        },
      ),
    );
  }

  Widget _emptyView() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.photo_album_outlined,
              size: 56, color: scheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(
            widget.kind == CollectionKind.book
                ? '등록된 라이브러리가 없습니다'
                : '등록된 앨범이 없습니다',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _tile(AlbumNode node) {
    final bool isGroup = node is AlbumGroup;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(isGroup ? Icons.folder_special : Icons.folder,
          color: scheme.primary),
      title: Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: node is AlbumGroup
          ? Text('그룹 · ${node.children.length}개')
          : null,
      trailing: PopupMenuButton<String>(
        onSelected: (String value) => _onMenu(node, value),
        itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
          const PopupMenuItem<String>(value: 'rename', child: Text('이름 변경')),
          const PopupMenuItem<String>(value: 'delete', child: Text('삭제')),
          if (isGroup)
            const PopupMenuItem<String>(value: 'add', child: Text('폴더 추가')),
        ],
      ),
      onTap: () {
        if (node is AlbumGroup) {
          pushIntoTab(
            context,
            AlbumsGroupScreen(kind: widget.kind, groupId: node.id),
          );
        } else if (node is AlbumFolder) {
          openAlbumFolder(context, widget.kind, id: node.albumId, name: node.name);
        }
      },
    );
  }

  Future<void> _onMenu(AlbumNode node, String value) async {
    switch (value) {
      case 'rename':
        final String? name = await _askName(
          '이름 변경',
          initial: node.name,
        );
        if (name != null && name.isNotEmpty) {
          await _store.rename(node.id, name);
        }
      case 'delete':
        await _store.remove(node.id);
      case 'add':
        if (node is AlbumGroup) {
          pushIntoTab(
            context,
            AlbumFoldersScreen(
              kind: widget.kind,
              selectMode: true,
              groupId: node.id,
              alreadyIn: node.children
                  .map((AlbumFolder f) => f.albumId)
                  .toSet(),
            ),
          );
        }
    }
  }

  void _showAddMenu() {
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('폴더 등록하기'),
              onTap: () {
                Navigator.of(ctx).pop();
                pushIntoTab(
                  context,
                  AlbumFoldersScreen(kind: widget.kind),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_special_outlined),
              title: const Text('그룹 만들기'),
              onTap: () {
                Navigator.of(ctx).pop();
                _createGroup();
              },
            ),
            ListTile(
              leading: const Icon(Icons.library_add_outlined),
              title: const Text('모든 폴더 등록하기'),
              onTap: () {
                Navigator.of(ctx).pop();
                _registerAll();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createGroup() async {
    final String? name = await _askName('그룹 만들기');
    if (name == null || name.isEmpty) return;
    await _store.addGroup(AlbumGroup(id: AlbumsStore.newGroupId(), name: name));
  }

  Future<void> _registerAll() async {
    try {
      final List<FolderCandidate> list =
          await loadFolderCandidates(widget.kind);
      await _store.addFolders(<AlbumFolder>[
        for (final FolderCandidate c in list)
          AlbumFolder(albumId: c.id, name: c.name),
      ]);
      if (mounted) _toast('모든 폴더를 등록했습니다');
    } on PhotoPermissionDenied {
      if (mounted) _toast('사진 접근 권한이 필요합니다');
    } catch (e) {
      if (mounted) _toast(e is StateError ? e.message : '$e');
    }
  }

  Future<String?> _askName(String title, {String initial = ''}) {
    final TextEditingController ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '이름'),
          onSubmitted: (String v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('확인'),
          ),
        ],
      ),
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 그룹 안의 폴더 목록 화면.
class AlbumsGroupScreen extends StatefulWidget {
  final CollectionKind kind;
  final String groupId;

  const AlbumsGroupScreen({
    super.key,
    required this.kind,
    required this.groupId,
  });

  @override
  State<AlbumsGroupScreen> createState() => _AlbumsGroupScreenState();
}

class _AlbumsGroupScreenState extends State<AlbumsGroupScreen> {
  late final AlbumsStore _store = AlbumsStore.forKind(widget.kind);

  AlbumGroup? get _group {
    for (final AlbumNode n in _store.items) {
      if (n is AlbumGroup && n.id == widget.groupId) return n;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => popTab(context),
        ),
        title: Text(_group?.name ?? '그룹'),
        actions: <Widget>[
          IconButton(
            tooltip: '폴더 추가',
            icon: const Icon(Icons.add),
            onPressed: _addFolders,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _store,
        builder: (BuildContext context, Widget? _) {
          final AlbumGroup? g = _group;
          if (g == null) {
            return const Center(child: Text('그룹을 찾을 수 없습니다'));
          }
          if (g.children.isEmpty) {
            return const Center(child: Text('그룹에 폴더가 없습니다'));
          }
          return ListView.builder(
            itemCount: g.children.length,
            itemBuilder: (BuildContext context, int i) {
              final AlbumFolder f = g.children[i];
              return ListTile(
                leading: const Icon(Icons.folder),
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: PopupMenuButton<String>(
                  onSelected: (String value) async {
                    if (value == 'remove') {
                      await _store.removeFromGroup(widget.groupId, f.albumId);
                    }
                  },
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<String>>[
                    const PopupMenuItem<String>(
                      value: 'remove',
                      child: Text('그룹에서 빼기'),
                    ),
                  ],
                ),
                onTap: () => openAlbumFolder(context, widget.kind,
                    id: f.albumId, name: f.name),
              );
            },
          );
        },
      ),
    );
  }

  void _addFolders() {
    final AlbumGroup? g = _group;
    if (g == null) return;
    pushIntoTab(
      context,
      AlbumFoldersScreen(
        kind: widget.kind,
        selectMode: true,
        groupId: widget.groupId,
        alreadyIn: g.children.map((AlbumFolder f) => f.albumId).toSet(),
      ),
    );
  }
}
