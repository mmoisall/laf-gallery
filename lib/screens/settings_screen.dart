import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/settings_store.dart';
import '../widgets/breakpoints.dart';
import '../widgets/settings_controls.dart';
import 'custom_screen.dart';
import 'display_settings_screen.dart';

/// 시스템·언어·네트워크·캐시·정보 설정.
///
/// 표시 설정은 [DisplaySettingsScreen]에서 분류별로 열고, 홈·탭 구성은
/// [CustomScreen]에서 직접 만진다.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static String _languageLabel(AppLanguage v) => switch (v) {
    AppLanguage.system => tr('시스템'),
    AppLanguage.korean => tr('한국어'),
    AppLanguage.english => 'English',
  };

  Future<void> _pickLanguage(BuildContext context) async {
    final SettingsStore s = SettingsStore.instance;
    final AppLanguage? picked = await showModalBottomSheet<AppLanguage>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('언어'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            for (final AppLanguage value in AppLanguage.values)
              ListTile(
                title: Text(_languageLabel(value)),
                trailing: value == s.appLanguage
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.of(sheet).pop(value),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null) s.setAppLanguage(picked);
  }

  Widget _settingsLink(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required int section,
  }) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DisplaySettingsScreen(initialSection: section),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final SettingsStore s = SettingsStore.instance;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: s,
      builder: (BuildContext context, _) => Scaffold(
        appBar: AppBar(
          title: Text(
            tr('설정'),
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kSettingsMaxWidth),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text(
                    'LAF Gallery · 1.123.0',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                SettingsSectionHeader(tr('빠른 설정')),
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    const double gap = 12;
                    final double width = (constraints.maxWidth - gap) / 2;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: <Widget>[
                        SizedBox(
                          width: width,
                          child: SettingsQuickCard(
                            icon: Icons.translate,
                            accent: const Color(0xFF4C7DFF),
                            title: tr('언어'),
                            subtitle: _languageLabel(s.appLanguage),
                            onTap: () => _pickLanguage(context),
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: SettingsQuickCard(
                            icon: Icons.history,
                            accent: const Color(0xFFF2A93B),
                            title: tr('그 외 파일도 기록'),
                            subtitle: s.recordOtherFiles ? tr('켜짐') : tr('꺼짐'),
                            onTap: () =>
                                s.setRecordOtherFiles(!s.recordOtherFiles),
                            trailing: Switch.adaptive(
                              value: s.recordOtherFiles,
                              onChanged: s.setRecordOtherFiles,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: SettingsQuickCard(
                            key: const Key('settings_open_custom'),
                            icon: Icons.dashboard_customize_outlined,
                            accent: const Color(0xFF9B7BFF),
                            title: tr('홈·탭 구성'),
                            subtitle: tr('카드·탭을 직접 배치'),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const CustomScreen(),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: SettingsQuickCard(
                            icon: Icons.info_outline,
                            accent: const Color(0xFF31B8A6),
                            title: 'LAF Gallery',
                            subtitle: '1.123.0',
                          ),
                        ),
                      ],
                    );
                  },
                ),
                SettingsSectionHeader(tr('표시 설정')),
                SettingsSurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      _settingsLink(
                        context,
                        icon: Icons.palette_outlined,
                        title: tr('화면·테마'),
                        subtitle: tr('테마, 탭, 갤러리 기본'),
                        section: 0,
                      ),
                      _settingsLink(
                        context,
                        icon: Icons.grid_view_outlined,
                        title: tr('갤러리·라벨'),
                        subtitle: tr('열, 라벨, 스크러버'),
                        section: 2,
                      ),
                      _settingsLink(
                        context,
                        icon: Icons.folder_outlined,
                        title: tr('폴더·미리보기'),
                        subtitle: tr('폴더 기억, 미리보기'),
                        section: 3,
                      ),
                      _settingsLink(
                        context,
                        icon: Icons.menu_book_outlined,
                        title: tr('리더·동영상'),
                        subtitle: tr('2페이지, 여백, 재생 기본값'),
                        section: 4,
                      ),
                    ],
                  ),
                ),
                SettingsSectionHeader(tr('저장공간')),
                SettingsSurfaceCard(
                  padding: EdgeInsets.zero,
                  child: SettingsSliderRow(
                    icon: Icons.cloud_download_outlined,
                    title: tr('네트워크 동시 요청 수'),
                    valueText: '${s.networkConcurrency}',
                    value: s.networkConcurrency.toDouble(),
                    min: 2,
                    max: 12,
                    divisions: 10,
                    sliderLabel: '${s.networkConcurrency}',
                    hint: tr(
                      '네트워크 저장공간에서 한 번에 받아올 파일 수입니다. NAS가 느리면 낮추고, 빠르면 올리세요(2~12).',
                    ),
                    onChanged: (double v) => s.setNetworkConcurrency(v.round()),
                  ),
                ),
                const SizedBox(height: 12),
                const SettingsSurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[NetworkCacheRow(), ArchiveCacheTtlRow()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
