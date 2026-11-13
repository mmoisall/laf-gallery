import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/settings_store.dart';
import '../widgets/breakpoints.dart';
import '../widgets/settings_controls.dart';
import 'display_settings_screen.dart';
import 'gallery_label_settings_screen.dart';

/// 시스템·언어·네트워크·캐시·정보 설정.
///
/// 표시 설정은 [DisplaySettingsScreen]과 [GalleryLabelSettingsScreen]에서
/// 분류별로 열고, Custom 탭은 개인 대시보드다.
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

  void _openDisplay(BuildContext context, int section) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DisplaySettingsScreen(initialSection: section),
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
                    'LAF Gallery · 1.125.0',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                SettingsSectionHeader(tr('빠른 설정')),
                SettingsQuickGrid(
                  children: <Widget>[
                    SettingsQuickChoice(
                      icon: Icons.translate,
                      title: tr('언어'),
                      value: _languageLabel(s.appLanguage),
                      onTap: () => _pickLanguage(context),
                    ),
                    SettingsQuickToggle(
                      icon: Icons.history,
                      title: tr('그 외 파일도 기록'),
                      value: s.recordOtherFiles ? tr('켜짐') : tr('꺼짐'),
                      on: s.recordOtherFiles,
                      onTap: () => s.setRecordOtherFiles(!s.recordOtherFiles),
                      info: tr('사진·동영상 외 파일도 최근 기록과 이어보기에 남깁니다.'),
                    ),
                    SettingsQuickToggle(
                      icon: Icons.open_in_new,
                      title: tr('외부에서 열 때 미리보기'),
                      value: s.externalBookPreview ? tr('켜짐') : tr('꺼짐'),
                      on: s.externalBookPreview,
                      onTap: () =>
                          s.setExternalBookPreview(!s.externalBookPreview),
                      info: tr('끄면 다른 앱에서 연 PDF·만화를 바로 리딩모드로 엽니다.'),
                    ),
                  ],
                ),
                SettingsSectionHeader(tr('표시 설정')),
                SettingsQuickGrid(
                  children: <Widget>[
                    SettingsQuickCard(
                      key: const Key('settings_open_display'),
                      icon: Icons.palette_outlined,
                      accent: const Color(0xFF5B8DEF),
                      title: tr('화면·테마'),
                      subtitle: tr('테마, 탭, 갤러리 기본'),
                      onTap: () => _openDisplay(context, 0),
                    ),
                    SettingsQuickCard(
                      icon: Icons.tab,
                      accent: const Color(0xFF4C7DFF),
                      title: tr('탭 구성'),
                      subtitle: tr('순서, 숨김, 시작 탭'),
                      onTap: () => _openDisplay(context, 1),
                    ),
                    SettingsQuickCard(
                      icon: Icons.label_outline,
                      accent: const Color(0xFF2DB7A3),
                      title: tr('갤러리·라벨'),
                      subtitle: tr('그리드·라벨·스크롤'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const GalleryLabelSettingsScreen(),
                        ),
                      ),
                    ),
                    SettingsQuickCard(
                      icon: Icons.folder_outlined,
                      accent: const Color(0xFFF2A93B),
                      title: tr('폴더·미리보기'),
                      subtitle: tr('폴더 기억, 미리보기'),
                      onTap: () => _openDisplay(context, 3),
                    ),
                    SettingsQuickCard(
                      icon: Icons.menu_book_outlined,
                      accent: const Color(0xFFB06CFF),
                      title: tr('리더·동영상'),
                      subtitle: tr('2페이지, 여백, 재생 기본값'),
                      onTap: () => _openDisplay(context, 4),
                    ),
                    SettingsQuickCard(
                      icon: Icons.info_outline,
                      accent: const Color(0xFF31B8A6),
                      title: 'LAF Gallery',
                      subtitle: '1.125.0',
                    ),
                  ],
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
