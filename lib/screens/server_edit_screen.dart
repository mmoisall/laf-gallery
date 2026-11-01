import 'package:flutter/material.dart';
import 'package:googleapis_auth/auth_io.dart';

import '../data/app_text.dart';
import '../data/mega_client.dart';
import '../data/mega_link.dart';
import '../data/signing_info.dart';
import '../data/gdrive_auth.dart';
import '../data/gdrive_signin.dart';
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
  late final TextEditingController _link;
  late final TextEditingController _serverClientId;
  late final TextEditingController _clientId;
  late final TextEditingController _clientSecret;
  late String _protocol;
  late bool _smbSeal;
  late int _smbVersion;

  /// Google Drive: 지금 연결되어 있는가(네이티브 또는 루프백).
  late bool _connected;

  /// 네이티브(계정 선택창)로 연결돼 있는가.
  late bool _native;

  /// 연결된 계정 표시(이메일). 연결 전이면 ''.
  late String _account;

  /// 인증 진행 중(버튼 잠금 + 진행 표시).
  bool _connecting = false;

  bool get _isGdrive => _protocol == 'gdrive';

  bool get _isMega => _protocol == 'mega';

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
    _link = TextEditingController(text: e?.link ?? '');
    _serverClientId =
        TextEditingController(text: settings.gdriveServerClientId);
    _clientId = TextEditingController(text: settings.gdriveClientId);
    _clientSecret = TextEditingController(text: settings.gdriveClientSecret);
    _connected = settings.gdriveConnected;
    _native = settings.gdriveNative;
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
    _link.dispose();
    _serverClientId.dispose();
    _clientId.dispose();
    _clientSecret.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// 네이티브 계정 선택창(google_sign_in)으로 연결한다.
  ///
  /// 웹 애플리케이션 OAuth 클라이언트 ID(serverClientId)가 필요하다.
  Future<void> _connectDriveNative() async {
    final String serverId = _serverClientId.text.trim();
    if (serverId.isEmpty) {
      _toast(tr('웹 애플리케이션 클라이언트 ID를 입력하세요'));
      return;
    }
    setState(() => _connecting = true);
    try {
      // 이미 네이티브로 로그인돼 있으면 플러그인이 재로그인을 막으므로
      // 먼저 로그아웃해 계정 선택창을 새로 띄운다(계정 바꾸기 포함).
      if (_native) await GDriveSignIn.disconnect();
      final AuthClient client =
          await GDriveSignIn.connect(serverClientId: serverId);
      // 연결 확인용으로만 쓴다 — 앱은 다시 필요할 때 토큰으로 새로 만든다.
      client.close();
      if (!mounted) return;
      final SettingsStore settings = SettingsStore.instance;
      setState(() {
        _connecting = false;
        _native = settings.gdriveNative;
        _connected = settings.gdriveConnected;
        _account = settings.gdriveAccount;
      });
      _toast(_account.isEmpty
          ? tr('Google Drive에 연결되었습니다')
          : tr('연결됨: {name}').replaceAll('{name}', _account));
    } catch (e) {
      if (!mounted) return;
      final SettingsStore settings = SettingsStore.instance;
      setState(() {
        _connecting = false;
        _native = settings.gdriveNative;
        _connected = settings.gdriveConnected;
        _account = settings.gdriveAccount;
      });
      _toast(_connectFailureText(e));
    }
  }

  /// 연결 실패를 원인별 안내로 바꾼다(모르는 오류는 원문 그대로).
  String _connectFailureText(Object error) {
    final String hint = gdriveNativeFailureMessage(
      classifyGDriveNativeFailure(error),
    );
    return hint.isEmpty ? '${tr('연결 실패: ')}$error' : tr(hint);
  }

  /// 루프백(브라우저) 인증으로 Google 계정을 연결한다(고급 폴백).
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
        _native = settings.gdriveNative;
        _connected = settings.gdriveConnected;
        _account = settings.gdriveAccount;
      });
      _toast(_account.isEmpty
          ? tr('Google Drive에 연결되었습니다')
          : tr('연결됨: {name}').replaceAll('{name}', _account));
    } catch (e) {
      if (!mounted) return;
      final SettingsStore settings = SettingsStore.instance;
      setState(() {
        _connecting = false;
        _native = settings.gdriveNative;
        _connected = settings.gdriveConnected;
        _account = settings.gdriveAccount;
      });
      _toast(_connectFailureText(e));
    }
  }

  Future<void> _disconnectDrive() async {
    await GDriveAuth.disconnectPreferred();
    if (!mounted) return;
    setState(() {
      _connected = false;
      _native = false;
      _account = '';
    });
    _toast(tr('Google Drive 연결을 해제했습니다'));
  }

  /// 2단계 인증 코드를 묻는 다이얼로그(MEGA 로그인 중 필요할 때).
  Future<String?> _askMfaCode() async {
    final TextEditingController controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: Text(tr('MEGA 2단계 인증')),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('인증 앱의 6자리 코드'),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(tr('취소')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              child: Text(tr('확인')),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  /// MEGA 로그인 또는 공유 링크를 실제로 열어 확인한다.
  Future<void> _checkMega() async {
    final String mail = _user.text.trim();
    final String linkText = _link.text.trim();
    if (linkText.isEmpty) {
      if (mail.isEmpty || _pass.text.isEmpty) {
        _toast(tr('MEGA 이메일과 비밀번호를 입력하세요'));
        return;
      }
    } else {
      try {
        MegaLink.parse(linkText);
      } catch (e) {
        _toast('$e');
        return;
      }
    }
    setState(() => _connecting = true);
    MegaRemoteClient? client;
    try {
      client = MegaRemoteClient(
        email: mail,
        password: _pass.text,
        root: _root.text.trim(),
        link: linkText,
        mfaPrompt: _askMfaCode,
      );
      await client.connect();
      final int count = (await client.list(client.rootPath)).length;
      if (!mounted) return;
      setState(() => _connecting = false);
      _toast(linkText.isEmpty
          ? tr('MEGA 연결 확인됨')
          : tr('MEGA 링크 확인됨 ({n}개 항목)')
              .replaceAll('{n}', '$count'));
    } catch (e) {
      if (!mounted) return;
      setState(() => _connecting = false);
      _toast('${tr('연결 실패: ')}$e');
    } finally {
      await client?.dispose();
    }
  }

  void _save() {
    if (_isGdrive) {
      if (!_connected) {
        _toast(tr('Google 계정을 먼저 연결하세요'));
        return;
      }
      final SettingsStore settings = SettingsStore.instance;
      if (_native) {
        if (_serverClientId.text.trim() != settings.gdriveServerClientId) {
          _toast(tr('웹 클라이언트 ID가 바뀌었습니다. [Google 계정으로 연결]을 다시 눌러 주세요'));
          return;
        }
      } else if (_clientId.text.trim() != settings.gdriveClientId ||
          _clientSecret.text.trim() != settings.gdriveClientSecret) {
        _toast(tr('클라이언트 ID/시크릿이 바뀌었습니다. [연결]을 다시 눌러 주세요'));
        return;
      }
    }
    if (_isMega) {
      final String linkText = _link.text.trim();
      if (linkText.isEmpty) {
        if (_user.text.trim().isEmpty || _pass.text.isEmpty) {
          _toast(tr('MEGA 이메일과 비밀번호를 입력하세요'));
          return;
        }
      } else {
        try {
          MegaLink.parse(linkText);
        } catch (e) {
          _toast('$e');
          return;
        }
      }
    }
    final String fallback = _isGdrive
        ? 'Google Drive'
        : _isMega
            ? 'MEGA'
            : _host.text.trim();
    final String name =
        _name.text.trim().isEmpty ? fallback : _name.text.trim();
    final SavedServer server = SavedServer(
      id: widget.existing?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      protocol: _protocol,
      // WebDAV/Google Drive/MEGA는 주소가 없다(host는 표식).
      host: _isGdrive ? 'gdrive' : (_isMega ? 'mega' : _host.text.trim()),
      // WebDAV는 주소에 포트가 들어가므로 저장하지 않는다.
      port: (_protocol == 'webdav' || _isGdrive || _isMega)
          ? 0
          : (int.tryParse(_port.text.trim()) ?? 0),
      user: _isMega ? _user.text.trim() : (_isGdrive ? '' : _user.text),
      pass: _isGdrive ? '' : _pass.text,
      root: _root.text.trim(),
      smbSeal: _smbSeal,
      smbVersion: _smbVersion,
      link: _isMega ? _link.text.trim() : '',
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
                  ButtonSegment<String>(value: 'mega', label: Text('MEGA')),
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
                controller: _serverClientId,
                decoration: InputDecoration(
                  labelText: tr('웹 애플리케이션 OAuth 클라이언트 ID (serverClientId)'),
                  hintText: 'xxxx.apps.googleusercontent.com',
                ),
              ),
              TextField(
                controller: _root,
                decoration: InputDecoration(
                  labelText: tr('시작 폴더 ID (비우면 내 드라이브)'),
                ),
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
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: _connecting ? null : _connectDriveNative,
                    icon: const Icon(Icons.account_circle),
                    label: Text(tr('Google 계정으로 연결')),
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
              const SizedBox(height: 8),
              Text(
                tr('클라우드 콘솔 준비: ① "API 및 서비스 > 라이브러리"에서 "Google Drive API" 사용 설정 ② "OAuth 동의 화면" 작성 + 테스트 사용자에 연결할 내 계정 추가 ③ "사용자 인증 정보 > OAuth 클라이언트 ID" 2종 만들기 — Android(패키지 com.laf.laf_gallery + 서명 SHA-1)와 웹 애플리케이션(그 ID를 위 serverClientId에 붙여넣기).'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                tr('연결하려는 계정이 "테스트 사용자"에 없으면 Google이 로그인을 막습니다(앱 심사 전 상태).'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Container(
                key: const Key('gdrive_console_values'),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('Android OAuth 클라이언트에 넣을 값(길게 눌러 복사)'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      '${tr('패키지 이름')}: $kAppPackageName',
                      style: const TextStyle(fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      'SHA-1: $kReleaseSigningSha1',
                      style: const TextStyle(fontSize: 11),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr('디버그 빌드용 SHA-1: {v}')
                          .replaceAll('{v}', kDebugSigningSha1),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Play 스토어로 설치했다면 Play Console > 앱 서명 관리의 SHA-1도 함께 등록해야 합니다.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: Text(tr('고급: 브라우저(루프백) 방식')),
                subtitle: Text(
                  tr('데스크톱 앱 OAuth 클라이언트가 있으면 이 방식도 쓸 수 있습니다'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                children: <Widget>[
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
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _connecting ? null : _connectDrive,
                      icon: const Icon(Icons.login),
                      label: Text(tr('연결')),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr('클라우드 콘솔에서 OAuth 클라이언트 종류 "데스크톱 앱"을 만들어 ID/시크릿을 넣으세요. "Google Drive API"를 사용 설정해야 합니다.'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ] else if (_isMega) ...<Widget>[
              TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: tr('공유 링크 (선택)'),
                  hintText: 'https://mega.nz/folder/...',
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr('링크를 넣으면 로그인 없이 그 폴더/파일을 엽니다. 비우면 아래 계정으로 로그인합니다.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _user,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: tr('MEGA 이메일'),
                  hintText: 'me@example.com',
                ),
              ),
              TextField(
                controller: _pass,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('MEGA 비밀번호')),
              ),
              TextField(
                controller: _root,
                decoration: InputDecoration(
                  labelText: tr('시작 폴더 핸들 (선택)'),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: _connecting ? null : _checkMega,
                    icon: const Icon(Icons.verified_outlined),
                    label: Text(tr('연결 확인')),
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
              const SizedBox(height: 4),
              Text(
                tr('MEGA는 읽기 전용입니다(폴더 탐색·다운로드·썸네일). 2단계 인증을 쓰면 [연결 확인] 때 코드를 묻습니다. 비밀번호는 서버 항목에 평문으로 저장됩니다.'),
                style: Theme.of(context).textTheme.bodySmall,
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
