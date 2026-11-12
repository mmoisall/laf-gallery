import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/archive_cache.dart';
import '../data/folder_prefs_store.dart';
import '../data/settings_store.dart';
import '../data/thumb_disk_cache.dart';

/// 설정 화면 공통 섹션 제목.
class SettingsSectionHeader extends StatelessWidget {
  final String label;

  const SettingsSectionHeader(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 7),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 설정 항목을 감싸는 둥근 표면 카드.
class SettingsSurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? tint;

  const SettingsSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14),
    this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tint ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.42),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );
  }
}

/// 설정 상단의 2열 퀵 카드.
class SettingsQuickCard extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  const SettingsQuickCard({
    super.key,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget body = Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 20, color: accent),
              ),
              const Spacer(),
              if (trailing != null)
                trailing!
              else if (onTap != null)
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(22),
      child: onTap == null
          ? body
          : InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: onTap,
              child: body,
            ),
    );
  }
}

/// 제목·현재값·슬라이더·도움말로 이루어진 긴 조정바 한 줄.
class SettingsSliderRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String sliderLabel;
  final String? hint;
  final ValueChanged<double>? onChanged;

  const SettingsSliderRow({
    super.key,
    required this.icon,
    required this.title,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.sliderLabel,
    this.hint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, color: scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 14)),
              ),
              Text(
                valueText,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          // 조정바는 좌우 여백만 빼고 화면 폭을 꽉 채운다.
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 6,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              label: sliderLabel,
              onChanged: onChanged,
            ),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                hint!,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

/// 폴더별로 기억한 정렬·보기 설정을 지우는 줄.
class FolderPrefsRow extends StatefulWidget {
  const FolderPrefsRow({super.key});

  @override
  State<FolderPrefsRow> createState() => _FolderPrefsRowState();
}

class _FolderPrefsRowState extends State<FolderPrefsRow> {
  bool _busy = false;

  Future<void> _clear() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(tr('폴더별 설정 지우기')),
        content: Text(tr('기억해 둔 폴더별 정렬·보기 설정을 모두 지웁니다.')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('지우기')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    await FolderPrefsStore.instance.clearAll();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(tr('폴더별 설정을 지웠습니다'))));
  }

  @override
  Widget build(BuildContext context) {
    final int n = FolderPrefsStore.instance.count;
    return ListTile(
      key: const Key('custom_folder_prefs'),
      leading: const Icon(Icons.cleaning_services_outlined),
      title: Text(tr('폴더별 설정 지우기')),
      subtitle: Text(tr('저장된 폴더: {n}개').replaceAll('{n}', '$n')),
      trailing: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : TextButton(onPressed: _clear, child: Text(tr('지우기'))),
    );
  }
}

/// 네트워크 캐시 사용량을 보여 주고 비울 수 있게 한다.
class NetworkCacheRow extends StatefulWidget {
  const NetworkCacheRow({super.key});

  @override
  State<NetworkCacheRow> createState() => _NetworkCacheRowState();
}

class _NetworkCacheRowState extends State<NetworkCacheRow> {
  int _bytes = 0;
  int _count = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _bytes = ThumbDiskCache.instance.totalBytes;
      _count = ThumbDiskCache.instance.count;
    });
  }

  String get _mb => (_bytes / (1024 * 1024)).toStringAsFixed(1);

  Future<void> _clear() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(tr('네트워크 캐시 비우기')),
        content: Text(tr('받아 둔 파일을 모두 지웁니다. 다음에 열 때 다시 받습니다.')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('비우기')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    await ThumbDiskCache.instance.clear();
    if (!mounted) return;
    setState(() => _busy = false);
    _refresh();
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(tr('네트워크 캐시를 비웠습니다'))));
  }

  void _setLimit(double mb) {
    SettingsStore.instance.setThumbCacheMb(mb.round());
    ThumbDiskCache.instance.applyLimitFromSettings(mb.round());
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final int limitMb = SettingsStore.instance.thumbCacheMb;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SettingsSliderRow(
          icon: Icons.sd_storage_outlined,
          title: tr('네트워크 캐시 상한'),
          valueText: '$limitMb MB',
          value: limitMb.toDouble(),
          min: 50,
          max: 2000,
          divisions: 39,
          sliderLabel: '$limitMb MB',
          hint: tr('받아 둔 파일이 이 용량을 넘으면 오래된 것부터 지웁니다.'),
          onChanged: _setLimit,
        ),
        ListTile(
          key: const Key('settings_net_cache'),
          leading: const Icon(Icons.cleaning_services_outlined),
          title: Text(tr('네트워크 캐시')),
          subtitle: Text(
            tr('받아 둔 파일: {n}개 · {mb}MB')
                .replaceAll('{n}', '$_count')
                .replaceAll('{mb}', _mb),
          ),
          trailing: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : TextButton(onPressed: _clear, child: Text(tr('비우기'))),
        ),
      ],
    );
  }
}

/// 압축파일 페이지 캐시 보관 기간(일).
class ArchiveCacheTtlRow extends StatefulWidget {
  const ArchiveCacheTtlRow({super.key});

  @override
  State<ArchiveCacheTtlRow> createState() => _ArchiveCacheTtlRowState();
}

class _ArchiveCacheTtlRowState extends State<ArchiveCacheTtlRow> {
  static const List<int> _options = <int>[0, 1, 7, 30, 365];

  String _label(int days) => days == 0 ? tr('사용 안 함') : '$days${tr('일')}';

  @override
  Widget build(BuildContext context) {
    final int days = ArchiveCache.instance.ttlDays;
    return ListTile(
      leading: const Icon(Icons.sd_storage_outlined),
      title: Text(tr('압축파일 캐시 보관')),
      subtitle: Text(tr('갤러리모드·리딩모드로 연 책파일 페이지를 저장해 둡니다')),
      trailing: DropdownButton<int>(
        value: _options.contains(days) ? days : 7,
        onChanged: (int? v) async {
          if (v == null) return;
          await ArchiveCache.instance.setTtlDays(v);
          if (mounted) setState(() {});
        },
        items: <DropdownMenuItem<int>>[
          for (final int d in _options)
            DropdownMenuItem<int>(value: d, child: Text(_label(d))),
        ],
      ),
    );
  }
}
