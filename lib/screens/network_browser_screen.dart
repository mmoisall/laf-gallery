import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/archive_utils.dart';
import '../data/network_store.dart';
import '../data/remote_client.dart';
import 'open_file.dart';

class NetworkBrowserScreen extends StatefulWidget {
  final SavedServer server;

  const NetworkBrowserScreen({super.key, required this.server});

  @override
  State<NetworkBrowserScreen> createState() => _NetworkBrowserScreenState();
}

class _NetworkBrowserScreenState extends State<NetworkBrowserScreen> {
  late RemoteClient _client;
  final List<String> _history = <String>[];

  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _path = '';
  String? _selectedShare;
  List<RemoteEntry> _entries = <RemoteEntry>[];

  bool get _configEmptyShare =>
      widget.server.protocol == 'smb' &&
      (widget.server.root.trim().isEmpty || widget.server.root.trim() == '/');

  bool get _listingShares => _configEmptyShare && _selectedShare == null;

  @override
  void initState() {
    super.initState();
    _client = _build(widget.server.smbSeal);
    _connect();
  }

  RemoteClient _build(bool seal) => buildRemoteClient(
        protocol: widget.server.protocol,
        host: widget.server.host,
        port: widget.server.port,
        user: widget.server.user,
        pass: widget.server.pass,
        root: _selectedShare ?? widget.server.root,
        seal: seal,
        smbVersion: widget.server.smbVersion,
        link: widget.server.link,
      );

  @override
  void dispose() {
    _client.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    if (_listingShares) {
      await _loadShares(widget.server.smbSeal);
      return;
    }
    await _attempt(widget.server.smbSeal);
  }

  Future<void> _loadShares(bool seal) async {
    try {
      final RemoteClient old = _client;
      _client = _build(seal);
      try {
        await old.dispose();
      } catch (_) {}
      final List<RemoteEntry> list = await _client.listShares();
      _path = '';
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            '${tr('공유 목록을 가져오지 못했습니다.\n시작 경로에 공유이름을 직접 입력해 보세요.\n\n')}$e';
      });
    }
  }

  Future<void> _attempt(bool seal) async {
    try {
      final RemoteClient old = _client;
      _client = _build(seal);
      try {
        await old.dispose();
      } catch (_) {}
      await _client.connect();
      _path = _client.rootPath;
      final List<RemoteEntry> list = await _client.list(_path);
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      // SMB3 encryption may not be required by some servers — retry without it.
      if (widget.server.protocol == 'smb' && seal) {
        await _attempt(false);
        return;
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _openDir(RemoteEntry e) async {
    if (_listingShares) {
      setState(() {
        _selectedShare = e.name;
        _history.clear();
      });
      await _connect();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<RemoteEntry> list = await _client.list(e.path);
      if (!mounted) return;
      setState(() {
        _history.add(_path);
        _path = e.path;
        _entries = list;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$err';
      });
    }
  }

  void _up() {
    if (_history.isEmpty) return;
    final String prev = _history.removeLast();
    setState(() {
      _path = prev;
      _loading = true;
    });
    _client.list(prev).then((List<RemoteEntry> list) {
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    }).catchError((Object err) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$err';
      });
    });
  }

  void _backToList() {
    setState(() {
      _selectedShare = null;
      _history.clear();
      _path = '';
    });
    _connect();
  }

  Future<void> _openFile(RemoteEntry e) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final String local = await _client.download(e.path, e.name);
      if (!mounted) return;
      setState(() => _busy = false);
      await openLocalFile(context, local);
    } catch (err) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(context, '${tr('열기 실패: ')}$err');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(widget.server.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            Text(
                _listingShares
                    ? '${widget.server.protocol.toUpperCase()} · ${tr('공유 목록')}'
                    : '${widget.server.protocol.toUpperCase()} · ${_path.isEmpty ? (_selectedShare ?? widget.server.root) : _path}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
        leading: (_history.isNotEmpty ||
                (_configEmptyShare && _selectedShare != null))
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (_history.isNotEmpty) {
                    _up();
                  } else {
                    _backToList();
                  }
                },
              )
            : null,
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _connect,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _ErrorView(message: _error!, onRetry: _connect)
              : _entries.isEmpty
                  ? Center(child: Text(tr('항목이 없습니다')))
                  : ListView.separated(
                      itemCount: _entries.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, indent: 16),
                      itemBuilder: (BuildContext context, int i) {
                        final RemoteEntry e = _entries[i];
                        return ListTile(
                          leading: Icon(
                            e.isDir
                                ? Icons.folder_rounded
                                : _fileIcon(e.name),
                            color: e.isDir ? const Color(0xFFFFB300) : null,
                          ),
                          title: Text(e.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: e.isDir
                              ? null
                              : Text(_fmtSize(e.size)),
                          trailing: e.isDir
                              ? const Icon(Icons.chevron_right)
                              : const Icon(Icons.download_outlined),
                          onTap: _busy
                              ? null
                              : () => e.isDir
                                  ? _openDir(e)
                                  : _openFile(e),
                        );
                      },
                    ),
      bottomNavigationBar:
          _busy ? const LinearProgressIndicator(minHeight: 3) : null,
    );
  }

  static IconData _fileIcon(String name) {
    final String e = lowerExtension(name);
    if (e == '.pdf') return Icons.picture_as_pdf;
    if (<String>['.zip', '.cbz', '.rar', '.cbr'].contains(e)) {
      return Icons.folder_zip;
    }
    if (<String>['.jpg', '.jpeg', '.png', '.gif', '.webp']
        .contains(e)) {
      return Icons.image_outlined;
    }
    if (<String>['.mp4', '.mkv', '.mov', '.avi'].contains(e)) {
      return Icons.videocam_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  static String _fmtSize(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.cloud_off, size: 48),
            const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(tr('다시 시도')),
            ),
          ],
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}
