import 'package:flutter/material.dart';

import '../data/albums_store.dart';
import '../data/app_text.dart';
import '../data/archive_cache.dart';
import '../data/gallery_request.dart';
import '../data/home_cards.dart';
import '../data/settings_store.dart';
import '../data/local_fs.dart';
import '../data/usb_storage.dart';
import '../data/network_store.dart';
import '../data/thumb_disk_cache.dart';
import '../widgets/breakpoints.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'albums_screen.dart';
import 'network_servers_screen.dart';
import 'settings_screen.dart';

/// 홈 대시보드.
///
/// 왼쪽은 내 미디어(전체 갤러리·라이브러리), 오른쪽은 연결
/// (로컬·네트워크·USB·클라우드). 라이브러리는 이 탭 안에서 목록으로 열리고,
/// 폴더를 고르면 탐색기 탭(갤러리모드)이 그 폴더를 연다.
class HomeScreen extends StatelessWidget {
  /// 탐색기 탭(갤러리모드)으로 열기 요청을 보낸다.
  final ValueChanged<GalleryRequest> onOpenInExplorer;

  const HomeScreen({super.key, required this.onOpenInExplorer});

  /// 클라우드 폴더 추가: 두 가지 방법을 고르게 한다.
  ///
  /// ① 문서 공급자(드라이브·Nextcloud 등 설치된 앱) — 시스템 파일 선택기로 폴더 등록
  /// ② WebDAV 서버 추가 — URL·계정으로 직접 연결(앱이 없어도 됨)
  Future<void> _addCloudFolder(
    BuildContext context,
    ValueChanged<GalleryRequest> onOpenInExplorer,
  ) async {
    final String? mode = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('클라우드 연결 방법'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: Text(tr('문서 공급자 폴더 추가')),
              subtitle: Text(tr('드라이브·Nextcloud 앱이 설치돼 있어야 목록에 뜹니다')),
              onTap: () => Navigator.of(sheet).pop('provider'),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_sync_outlined),
              title: Text(tr('WebDAV 서버 추가')),
              subtitle: Text(tr('URL·계정만 있으면 바로 연결(Nextcloud·NAS 등)')),
              onTap: () => Navigator.of(sheet).pop('webdav'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (mode == null || !context.mounted) return;
    if (mode == 'webdav') {
      _pushHere(
        context,
        NetworkServersScreen(
          onOpenServer: (SavedServer s) =>
              onOpenInExplorer(GalleryRequest.network(s.id)),
        ),
      );
      return;
    }
    final LocalEntry? picked = await SafFsSource.open();
    if (picked == null) return; // 취소
    SettingsStore.instance.setFsSource(
      'saf',
      uri: picked.id,
      name: picked.name,
    );
    if (!context.mounted) return;
    onOpenInExplorer(const GalleryRequest.folder());
    _toast(
      context,
      tr('{name} 폴더를 클라우드 저장공간으로 열었습니다').replaceAll('{name}', picked.name),
    );
  }

  /// USB/외부 저장소 열기: 없으면 안내, 하나면 바로, 여럿이면 고르게 한다.
  Future<void> _openUsb(
    BuildContext context,
    ValueChanged<GalleryRequest> onOpenInExplorer,
  ) async {
    // SAF 폴더 모드에서는 경로(/storage/…)로 열 수 없다. 토스트로 안내하고
    // 원하면 '내 기기(전체 파일 접근)' 모드로 바로 바꿔 준다.
    if (SettingsStore.instance.fsMode != 'direct') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('USB/외부 저장소는 "내 기기(전체 파일 접근)" 모드에서 열 수 있습니다')),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: tr('모드 바꾸기'),
            onPressed: () {
              SettingsStore.instance.setFsSource('direct');
              _toast(context, tr('파일 접근 모드를 "내 기기"로 바꿨습니다'));
            },
          ),
        ),
      );
      return;
    }
    // 저장소 접근 권한(전체 파일 접근)을 먼저 확보한다.
    final bool allowed = await ensureStorageAccess();
    if (!context.mounted) return;
    if (!allowed) {
      _toast(context, tr('저장소 접근 권한이 필요합니다'));
      return;
    }
    final List<String> volumes = await usbStoragePaths();
    if (!context.mounted) return;
    if (volumes.isEmpty) {
      _toast(context, tr('USB/외부 저장소를 찾을 수 없습니다'));
      return;
    }
    if (volumes.length == 1) {
      onOpenInExplorer(GalleryRequest.folder(volumes.first));
      return;
    }
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('열 저장소 선택'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            for (final String path in volumes)
              ListTile(
                leading: const Icon(Icons.usb),
                title: Text(_volumeName(path)),
                subtitle: Text(
                  path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.of(sheet).pop(path),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    onOpenInExplorer(GalleryRequest.folder(picked));
  }

  /// 경로에서 볼륨 이름만 뽑는다.
  String _volumeName(String path) {
    final int i = path.lastIndexOf('/');
    return i < 0 || i == path.length - 1 ? path : path.substring(i + 1);
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 홈 탭 안에 화면을 쌓는다(뒤로가기로 돌아온다).
  void _pushHere(BuildContext context, Widget screen) {
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      stack.push(screen);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final SettingsStore settings = SettingsStore.instance;
    final double strip = ShellInsets.stripOf(context);
    final int columns = homeColumnsFor(
      windowClassOf(MediaQuery.sizeOf(context).width),
    );
    final List<_HomeItem> media = <_HomeItem>[
      _HomeItem(
        id: HomeCardId.mainGallery,
        icon: Icons.photo_library_outlined,
        label: tr('메인갤러리'),
        subtitle: tr('기기 사진 전체'),
        accent: const Color(0xFF5B8DEF),
        // 예전처럼 MediaStore 기반 기기 사진 갤러리를 연다.
        onTap: () => onOpenInExplorer(const GalleryRequest.devicePhotos()),
      ),
      _HomeItem(
        id: HomeCardId.mediaExplorer,
        icon: Icons.perm_media_outlined,
        label: tr('미디어 탐색기'),
        subtitle: tr('탐색기에서 미디어만'),
        accent: const Color(0xFF2DB7A3),
        // 저장소를 폴더로 훑으면서 사진·동영상만 걸러 보여 준다.
        onTap: () => onOpenInExplorer(const GalleryRequest.deviceMedia()),
      ),
      _HomeItem(
        id: HomeCardId.albums,
        icon: Icons.photo_album_outlined,
        label: tr('앨범'),
        subtitle: tr('등록한 사진 폴더'),
        accent: const Color(0xFFB06CFF),
        onTap: () => _pushHere(context, const AlbumsScreen()),
      ),
      _HomeItem(
        id: HomeCardId.library,
        icon: Icons.folder_zip,
        label: tr('라이브러리'),
        subtitle: tr('zip · 7z · cbz 폴더'),
        accent: const Color(0xFFF2A93B),
        onTap: () =>
            _pushHere(context, const AlbumsScreen(kind: CollectionKind.book)),
      ),
    ];
    final List<_HomeItem> connect = <_HomeItem>[
      _HomeItem(
        id: HomeCardId.local,
        icon: Icons.folder_outlined,
        label: tr('로컬'),
        subtitle: tr('내장 · 외부 저장소'),
        accent: const Color(0xFF57C785),
        onTap: () => onOpenInExplorer(const GalleryRequest.folder()),
      ),
      _HomeItem(
        id: HomeCardId.network,
        icon: Icons.dns_outlined,
        label: tr('네트워크'),
        subtitle: 'SMB · FTP · WebDAV',
        accent: const Color(0xFF58A6FF),
        onTap: () => _pushHere(
          context,
          NetworkServersScreen(
            onOpenServer: (SavedServer s) =>
                onOpenInExplorer(GalleryRequest.network(s.id)),
          ),
        ),
      ),
      _HomeItem(
        id: HomeCardId.usb,
        icon: Icons.usb,
        label: 'USB',
        subtitle: tr('OTG · 외부 저장소'),
        accent: const Color(0xFFF07A45),
        onTap: () => _openUsb(context, onOpenInExplorer),
      ),
      _HomeItem(
        id: HomeCardId.cloud,
        icon: Icons.cloud_outlined,
        label: tr('클라우드'),
        subtitle: tr('드라이브 · Nextcloud 등'),
        accent: const Color(0xFF9B8CFF),
        onTap: () => _addCloudFolder(context, onOpenInExplorer),
      ),
    ];
    final List<_HomeItem> visibleMedia = _orderHomeItems(media, settings);
    final List<_HomeItem> visibleConnect = _orderHomeItems(connect, settings);
    // 360dp는 한 단, 그 이상은 두 섹션을 나란히 둔다. 각 섹션은 2열 타일.
    final bool wide = columns >= 3;
    final Widget sections = wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (visibleMedia.isNotEmpty)
                Expanded(
                  child: _section(
                    context,
                    title: tr('내 미디어'),
                    items: visibleMedia,
                  ),
                ),
              if (visibleMedia.isNotEmpty && visibleConnect.isNotEmpty)
                const SizedBox(width: 14),
              if (visibleConnect.isNotEmpty)
                Expanded(
                  child: _section(
                    context,
                    title: tr('연결'),
                    items: visibleConnect,
                  ),
                ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (visibleMedia.isNotEmpty)
                _section(context, title: tr('내 미디어'), items: visibleMedia),
              if (visibleMedia.isNotEmpty && visibleConnect.isNotEmpty)
                const SizedBox(height: 14),
              if (visibleConnect.isNotEmpty)
                _section(context, title: tr('연결'), items: visibleConnect),
            ],
          );
    final bool showCache = !settings.hiddenHomeCards.contains(HomeCardId.cache);
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(kToolbarHeight + strip),
        child: Padding(
          padding: EdgeInsets.only(top: strip),
          child: AppBar(
            title: Text(tr('홈')),
            actions: <Widget>[
              IconButton(
                tooltip: tr('설정'),
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => _pushHere(context, const SettingsScreen()),
              ),
            ],
          ),
        ),
      ),
      body: SingleChildScrollView(
        // 앱바가 셸 탭 바 여백을 이미 포함하므로 본문에서 다시 더하지 않는다.
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kHomeMaxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                sections,
                if (showCache) ...<Widget>[
                  const SizedBox(height: 14),
                  _CacheCard(
                    onTap: () => _pushHere(context, const SettingsScreen()),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static List<_HomeItem> _orderHomeItems(
    List<_HomeItem> source,
    SettingsStore settings,
  ) {
    final Map<String, _HomeItem> byId = <String, _HomeItem>{
      for (final _HomeItem item in source) item.id: item,
    };
    return <_HomeItem>[
      for (final String id in settings.homeOrder)
        if (!settings.hiddenHomeCards.contains(id) && byId[id] != null)
          byId[id]!,
    ];
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required List<_HomeItem> items,
  }) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.42),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 5),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              const double gap = 8;
              final double width = (constraints.maxWidth - gap) / 2;
              return Wrap(
                spacing: gap,
                runSpacing: 2,
                children: <Widget>[
                  for (final _HomeItem item in items)
                    SizedBox(
                      width: width.clamp(0.0, double.infinity),
                      child: _tile(context, item),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, _HomeItem item) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: item.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: item.accent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(item.icon, size: 21, color: item.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.25,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CacheCard extends StatefulWidget {
  final VoidCallback onTap;

  const _CacheCard({required this.onTap});

  @override
  State<_CacheCard> createState() => _CacheCardState();
}

class _CacheCardState extends State<_CacheCard> {
  late final Future<int> _usage;

  @override
  void initState() {
    super.initState();
    _usage = _load();
  }

  Future<int> _load() async {
    int total = 0;
    try {
      total += await ArchiveCache.instance.sizeBytes();
    } catch (_) {
      // 캐시 폴더를 아직 만들지 못한 경우 0으로 표시한다.
    }
    total += ThumbDiskCache.instance.totalBytes;
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    const Color accent = Color(0xFF2DB7A3);
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.42)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.sd_storage_outlined,
                  size: 21,
                  color: accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('캐시'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr('아카이브 · 썸네일'),
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FutureBuilder<int>(
                future: _usage,
                builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
                  final int bytes = snapshot.data ?? 0;
                  return Text(
                    _formatBytes(bytes),
                    key: const Key('home_cache_usage'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  );
                },
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    const List<String> units = <String>['KB', 'MB', 'GB', 'TB'];
    double value = bytes / 1024;
    int unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final String digits = value >= 10
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return '$digits ${units[unit]}';
  }
}

class _HomeItem {
  final String id;
  final IconData icon;
  final String label;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  const _HomeItem({
    required this.id,
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });
}
