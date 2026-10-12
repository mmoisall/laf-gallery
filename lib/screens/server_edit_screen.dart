import 'package:flutter/material.dart';
import 'package:googleapis_auth/auth_io.dart';

import '../data/app_text.dart';
import '../data/gdrive_auth.dart';
import '../data/network_store.dart';
import '../data/remote_client.dart';
import '../data/settings_store.dart';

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
  late final TextEditingController _clientId;
  late final TextEditingController _clientSecret;
  late String _protocol;
  late bool _smbSeal;
  late int _smbVersion;

  /// Google Drive: 지금 리프레시 토큰으로 연결되어 있는가.
  late bool _connected;

  /// 연결된 계정 표시(이메일). 연결 전이면 ''.
  late String _account;

  /// 인증 진행 중(버튼 잠금 + 진행 표시).
  bool _connecting = false;

  bool get _isGdrive => _protocol == 'gdrive';

  @override
  void initState() {
    super.initState();
    final SavedServer? e = widget.existing;
    final SettingsStore settings = SettingsStore.instance;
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
    _clientId = TextEditingController(text: settings.gdriveClientId);
    _clientSecret = TextEditingController(text: settings.gdriveClientSecret);
    _connected = settings.gdriveConnected;
    _account = settings.gdriveAccount;
  }

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _pass.dispose();
    _root.dispose();
    _clientId.dispose();
    _clientSecret.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// 루프백 인증으로 Google 계정을 연결한다(브라우저가 뜬다).
  Future<void> _connectDrive() async {
    final String id = _clientId.text.trim();
    final String secret = _clientSecret.text.trim();
    if (id.isEmpty) {
      _toast(tr('클라이언트 ID를 입력하세요'));
      return;
    }
    setState(() => _connecting = true);
    try {
      final AuthClient client = await GDriveAuth.connect(
        clientId: id,
        clientSecret: secret,
      );
      // 연결 확인용으로만 쓴다 — 앱은 다시 필요할 때 토큰으로 새로 만든다.
      client.close();
      if (!mounted) return;
      final SettingsStore settings = SettingsStore.instance;
      setState(() {
        _connecting = false;
        _connected = true;
        _account = settings.gdriveAccount;
      });
      _toast(_account.isEmpty
          ? tr('Google Drive에 연결되었습니다')
          : tr('연결됨: {name}').replaceAll('{name}', _account));
    } catch (e) {
      if (!mounted) return;
      setState(() => _connecting = false);
      _toast('${tr('연결 실패: ')}$e');
    }
  }

  Future<void> _disconnectDrive() async {
    await GDriveAuth.disconnect();
    if (!mounted) return;
    setState(() {
      _connected = false;
      _account = '';
    });
    _toast(tr('Google Drive 연결을 해제했습니다'));
  }

  void _save() {
    if (_isGdrive) {
      if (!_connected) {
        _toast(tr('Google 계정을 먼저 연결하세요'));
        return;
      }
      final SettingsStore settings = SettingsStore.instance;
      if (_clientId.text.trim() != settings.gdriveClientId ||
          _clientSecret.text.trim() != settings.gdriveClientSecret) {
        _toast(tr('클라이언트 ID/시크릿이 바뀌었습니다. [연결]을 다시 눌러 주세요'));
        return;
      }
    }
    final String fallback = _isGdrive ? 'Google Drive' : _host.text.trim();
    final String name =
        _name.text.trim().isEmpty ? fallback : _name.text.trim();
    final SavedServer server = SavedServer(
      id: widget.existing?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      protocol: _protocol,
      // WebDAV/Google Drive는 주소가 없다(host는 표식, gdrive는 고정 문자열).
      host: _isGdrive ? 'gdrive' : _host.text.trim(),
      // WebDAV는 주소에 포트가 들어가므로 저장하지 않는다.
      port: _protocol == 'webdav' ? 0 : (int.tryParse(_port.text.trim()) ?? 0),
      user: _isGdrive ? '' : _user.text,
      pass: _isGdrive ? '' : _pass.text,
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
            // 항목이 4개라 좁은 화면(휴대폰)에서 넘칠 수 있어 가로 스크롤로 둔다.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<String>(
                segments: const <ButtonSegment<String>>[
                  ButtonSegment<String>(value: 'ftp', label: Text('FTP')),
                  ButtonSegment<String>(value: 'smb', label: Text('SMB')),
                  ButtonSegment<String>(value: 'webdav', label: Text('WebDAV')),
                  ButtonSegment<String>(
                      value: 'gdrive', label: Text('Google Drive')),
                ],
                selected: <String>{_protocol},
                onSelectionChanged: (Set<String> v) =>
                    setState(() => _protocol = v.first),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: tr('이름 (표시용)')),
            ),
            if (_isGdrive) ...<Widget>[
              TextField(
                controller: _clientId,
                decoration: InputDecoration(
                  labelText: tr('클라이언트 ID'),
                  hintText: 'xxxx.apps.googleusercontent.com',
                ),
              ),
              TextField(
                controller: _clientSecret,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('클라이언트 시크릿')),
              ),
              TextField(
                controller: _root,
                decoration: InputDecoration(
                  labelText: tr('시작 폴더 ID (비우면 내 드라이브)'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr('클라우드 콘솔에서 OAuth 클라이언트 종류 "데스크톱 앱"을 만들어 ID/시크릿을 넣으세요. "Google Drive API"를 사용 설정해야 합니다.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Icon(
                    _connected ? Icons.check_circle : Icons.link_off,
                    size: 18,
                    color: _connected
                        ? Colors.green
                        : Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      !_connected
                          ? tr('연결되지 않음')
                          : (_account.isEmpty
                              ? tr('연결됨')
                              : tr('연결됨: {name}')
                                  .replaceAll('{name}', _account)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: _connecting ? null : _connectDrive,
                    icon: const Icon(Icons.login),
                    label: Text(tr('연결')),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: (!_connected || _connecting)
                        ? null
                        : _disconnectDrive,
                    icon: const Icon(Icons.logout),
                    label: Text(tr('연결 해제')),
                  ),
                  if (_connecting) ...<Widget>[
                    const SizedBox(width: 8),
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
            ] else ...<Widget>[
              TextField(
                controller: _host,
                decoration: InputDecoration(
                  labelText: _protocol == 'webdav'
                      ? tr('URL (예: https://server/dav)')
                      : tr('호스트 (IP/도메인)'),
                  hintText: _protocol == 'webdav'
                      ? 'https://server/dav'
                      : '192.168.0.10',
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
