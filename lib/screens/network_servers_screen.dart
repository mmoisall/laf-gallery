import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/network_store.dart';
import 'network_browser_screen.dart';
import 'server_edit_screen.dart';

/// 저장된 SMB/FTP/WebDAV 서버 목록을 보여주는 화면.
class NetworkServersScreen extends StatefulWidget {
  /// 서버를 갤러리모드로 열 때 부른다. 없으면 목록형 브라우저를 띄운다.
  final ValueChanged<SavedServer>? onOpenServer;

  const NetworkServersScreen({super.key, this.onOpenServer});

  @override
  State<NetworkServersScreen> createState() => _NetworkServersScreenState();
}

class _NetworkServersScreenState extends State<NetworkServersScreen> {
  void _openServer(BuildContext context, SavedServer s) {
    final ValueChanged<SavedServer>? open = widget.onOpenServer;
    if (open != null) {
      open(s);
      return;
    }
    _browseServer(context, s);
  }

  /// 예전 목록형 브라우저(보조 동작).
  void _browseServer(BuildContext context, SavedServer s) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NetworkBrowserScreen(server: s),
      ),
    );
  }

  Future<void> _addServer() async {
    final SavedServer? created = await showServerEditor(context);
    if (created != null) {
      setState(() => NetworkStore.instance.add(created));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<SavedServer> servers = NetworkStore.instance.servers;
    return Scaffold(
      appBar: AppBar(title: Text(tr('네트워크'))),
      body: servers.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.dns_outlined,
                    size: 48,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 12),
                  Text(tr('연결된 서버가 없습니다')),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _addServer,
                    icon: const Icon(Icons.add),
                    label: Text(tr('서버 추가')),
                  ),
                ],
              ),
            )
          : ListView(
              children: <Widget>[
                for (final SavedServer s in servers)
                  _ServerTile(
                    server: s,
                    onOpen: () => _openServer(context, s),
                    onBrowse: () => _browseServer(context, s),
                    onEdit: () async {
                      final SavedServer? edited =
                          await showServerEditor(context, existing: s);
                      if (edited != null) {
                        setState(() => NetworkStore.instance.update(edited));
                      }
                    },
                    onDelete: () =>
                        setState(() => NetworkStore.instance.remove(s.id)),
                  ),
                ListTile(
                  leading: const Icon(Icons.add_circle_outline),
                  title: Text(tr('서버 추가')),
                  subtitle: Text(tr('SMB / FTP / WebDAV 연결')),
                  onTap: _addServer,
                ),
              ],
            ),
    );
  }
}

class _ServerTile extends StatelessWidget {
  final SavedServer server;
  final VoidCallback onOpen;
  final VoidCallback onBrowse;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _ServerTile({
    required this.server,
    required this.onOpen,
    required this.onBrowse,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final String p = server.protocol;
    final IconData icon = p == 'smb'
        ? Icons.lan_outlined
        : p == 'webdav'
            ? Icons.cloud_sync_outlined
            : Icons.cloud_outlined;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: const Color(0xFF1E88E5).withValues(alpha: 0.15),
        child: Icon(
          icon,
          color: const Color(0xFF1E88E5),
        ),
      ),
      title: Text(server.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${server.protocol.toUpperCase()} · ${server.host}${server.port == 0 ? '' : ':${server.port}'}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (String v) {
          if (v == 'open') onOpen();
          if (v == 'browse') onBrowse();
          if (v == 'edit') onEdit();
          if (v == 'delete') onDelete();
        },
        itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
          PopupMenuItem<String>(value: 'open', child: Text(tr('연결'))),
          PopupMenuItem<String>(
              value: 'browse', child: Text(tr('목록으로 보기'))),
          PopupMenuItem<String>(value: 'edit', child: Text(tr('편집'))),
          PopupMenuItem<String>(value: 'delete', child: Text(tr('삭제'))),
        ],
      ),
      onTap: onOpen,
    );
  }
}
