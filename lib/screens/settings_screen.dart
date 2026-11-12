import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/settings_store.dart';
import '../widgets/breakpoints.dart';
import '../widgets/settings_controls.dart';
import 'custom_screen.dart';

/// 시스템·언어·네트워크·캐시·정보 설정.
///
/// 보이는 방식(테마·탭·갤러리·라벨·리더·미리보기)은 [CustomScreen]에서
/// 바꾼다. 여기서는 자주 쓰는 시스템 설정을 퀵 카드로 모은다.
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
                    'LAF Gallery · 1.122.0',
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
                            subtitle: s.recordOtherFiles
                                ? tr('켜짐')
                                : tr('꺼짐'),
                            onTap: () => s.setRecordOtherFiles(
                              !s.recordOtherFiles,
                            ),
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
                            icon: Icons.tune,
                            accent: const Color(0xFF9B7BFF),
                            title: tr('커스텀 구성 열기'),
                            subtitle: tr('테마·탭·갤러리·라벨·리더'),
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
                            subtitle: '1.122.0',
                          ),
                        ),
                      ],
                    );
                  },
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
                    onChanged: (double v) =>
                        s.setNetworkConcurrency(v.round()),
                  ),
                ),
                const SizedBox(height: 12),
                const SettingsSurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      NetworkCacheRow(),
                      ArchiveCacheTtlRow(),
                    ],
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
