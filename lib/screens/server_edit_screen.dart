import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/network_store.dart';
import '../data/remote_client.dart';

Future<SavedServer?> showServerEditor(
  BuildContext context, {
  SavedServer? existing,
}) {
  return showDialog<SavedServer>(
    context: context,
    builder: (_) => _ServerEditorDialog(existing: existing),
  );
}

class _ServerEditorDialog extends StatefulWidget {
  final SavedServer? existing;

  const _ServerEditorDialog({this.existing});

  @override
  State<_ServerEditorDialog> createState() => _ServerEditorDialogState();
}

class _ServerEditorDialogState extends State<_ServerEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _user;
  late final TextEditingController _pass;
  late final TextEditingController _root;
  late String _protocol;
  late bool _smbSeal;
  late int _smbVersion;

  @override
  void initState() {
    super.initState();
    final SavedServer? e = widget.existing;
    _protocol = e?.protocol ?? 'ftp';
    _smbSeal = e?.smbSeal ?? true;
    _smbVersion = e?.smbVersion ?? 1;
    _name = TextEditingController(text: e?.name ?? '');
    _host = TextEditingController(text: e?.host ?? '');
    _port = TextEditingController(
        text: (e == null || e.port == 0) ? '' : '${e.port}');
    _user = TextEditingController(text: e?.user ?? '');
    _pass = TextEditingController(text: e?.pass ?? '');
    _root = TextEditingController(text: e?.root ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _pass.dispose();
    _root.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _name.text.trim().isEmpty
        ? _host.text.trim()
        : _name.text.trim();
    final SavedServer server = SavedServer(
      id: widget.existing?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      protocol: _protocol,
      host: _host.text.trim(),
      // WebDAV는 주소에 포트가 들어가므로 저장하지 않는다.
      port: _protocol == 'webdav' ? 0 : (int.tryParse(_port.text.trim()) ?? 0),
      user: _user.text,
      pass: _pass.text,
      root: _root.text.trim(),
      smbSeal: _smbSeal,
      smbVersion: _smbVersion,
    );
    Navigator.of(context).pop(server);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? tr('서버 추가') : tr('서버 편집')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SegmentedButton<String>(
              segments: const <ButtonSegment<String>>[
                ButtonSegment<String>(value: 'ftp', label: Text('FTP')),
                ButtonSegment<String>(value: 'smb', label: Text('SMB')),
                ButtonSegment<String>(value: 'webdav', label: Text('WebDAV')),
              ],
              selected: <String>{_protocol},
              onSelectionChanged: (Set<String> v) =>
                  setState(() => _protocol = v.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: tr('이름 (표시용)')),
            ),
            TextField(
              controller: _host,
              decoration: InputDecoration(
                labelText: _protocol == 'webdav'
                    ? tr('URL (예: https://server/dav)')
                    : tr('호스트 (IP/도메인)'),
                hintText:
                    _protocol == 'webdav' ? 'https://server/dav' : '192.168.0.10',
              ),
              keyboardType: TextInputType.url,
            ),
            // WebDAV는 주소에 포트가 들어가고, URL 경로가 곧 시작 경로다.
            if (_protocol != 'webdav')
              TextField(
                controller: _port,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: _protocol == 'smb'
                      ? tr('포트 (기본 445)')
                      : tr('포트 (기본 21)'),
                  hintText: _protocol == 'smb' ? '445' : '21',
                ),
              ),
            TextField(
              controller: _user,
              decoration: InputDecoration(
                  labelText: tr('사용자'), hintText: 'anonymous'),
            ),
            TextField(
              controller: _pass,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('비밀번호')),
            ),
            if (_protocol != 'webdav')
              TextField(
                controller: _root,
                decoration: InputDecoration(
                    labelText: tr('시작 경로'),
                    hintText: tr('FTP: /  · SMB: 공유이름(비우면 공유 목록)')),
              ),
            if (_protocol == 'smb') ...<Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('SMB3 암호화 (seal)')),
                subtitle: Text(tr('서버가 암호화를 요구하면 켜세요')),
                value: _smbSeal,
                onChanged: (bool v) => setState(() => _smbSeal = v),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('SMB 최대 버전')),
                subtitle: Text(kSmbVersions[_smbVersion]),
                trailing: DropdownButton<int>(
                  value: _smbVersion,
                  onChanged: (int? v) {
                    if (v != null) setState(() => _smbVersion = v);
                  },
                  items: <DropdownMenuItem<int>>[
                    for (int i = 0; i < kSmbVersions.length; i++)
                      DropdownMenuItem<int>(
                        value: i,
                        child: Text(kSmbVersions[i]),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('취소')),
        ),
        FilledButton(onPressed: _save, child: Text(tr('저장'))),
      ],
    );
  }
}
