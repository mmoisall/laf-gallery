import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/archive_cache.dart';
import '../data/folder_prefs_store.dart';
import '../data/photos_repository.dart';
import '../data/app_text.dart';
import '../data/settings_store.dart';
import '../data/thumb_disk_cache.dart';
import '../widgets/breakpoints.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static String _themeLabel(ThemeMode m) => switch (m) {
    ThemeMode.system => tr('시스템 설정 따름'),
    ThemeMode.light => tr('라이트'),
    ThemeMode.dark => tr('다크'),
  };

  static String _photoLabelLabel(PhotoLabel v) => switch (v) {
    PhotoLabel.none => tr('표시 안 함'),
    PhotoLabel.time => tr('시간'),
    PhotoLabel.name => tr('이름'),
  };

  static double _sensitivitySliderValue(double percent) =>
      ((math.log(percent) / math.ln10 + 2) / 4).clamp(0.0, 1.0);

  static double _sensitivityFromSlider(double value) =>
      math.pow(10, -2 + 4 * value).toDouble();

  static String _sensitivityLabel(double percent) =>
      '${percent.toStringAsFixed(percent < 1 ? 2 : (percent < 10 ? 1 : 0))}%';

  /// 종류별 라벨 감춤 단계 문구.
  static String _limitText(int columns) =>
      columns == 0 ? tr('제한 없음') : '$columns${tr('열')}${tr(' 이상')}';

  /// 사용자가 고를 수 있는 목록 보기(자세히/간결은 줌으로만 들어간다).
  static String _tileViewKey(SettingsStore s) {
    if (s.entryViewMode != EntryViewMode.staggered) return 'grid';
    return switch (s.entryStaggerKind) {
      StaggerKind.horizontal => 'staggered-h',
      StaggerKind.both => 'staggered-b',
      StaggerKind.vertical => 'staggered-v',
    };
  }

  static String _tileViewLabel(SettingsStore s) => switch (_tileViewKey(s)) {
    'staggered-h' => tr('엇갈림 가로'),
    'staggered-v' => tr('엇갈림 세로'),
    'staggered-b' => tr('엇갈림 양방'),
    _ => tr('그리드'),
  };

  static String _languageLabel(AppLanguage v) => switch (v) {
    AppLanguage.system => tr('시스템'),
    AppLanguage.korean => tr('한국어'),
    AppLanguage.english => 'English',
  };

  static String _explorerRootLabel(ExplorerRootMode v) => switch (v) {
    ExplorerRootMode.localRoot => tr('내장 저장소 루트'),
    ExplorerRootMode.devicePhotos => tr('기기 사진 전체'),
    ExplorerRootMode.lastView => tr('마지막에 보던 위치'),
  };

  static String _tabLabel(String id) => switch (id) {
    AppTab.home => tr('홈'),
    AppTab.explorer => tr('탐색기'),
    AppTab.history => tr('히스토리'),
    AppTab.favorites => tr('즐겨찾기'),
    _ => id,
  };

  static List<String> _swap(List<String> order, String a, String b) {
    final List<String> out = <String>[...order];
    final int ia = out.indexOf(a);
    final int ib = out.indexOf(b);
    if (ia < 0 || ib < 0) return out;
    out[ia] = b;
    out[ib] = a;
    return out;
  }

  List<Widget> _tabConfig(BuildContext context, SettingsStore s) {
    final List<String> vis = s.visibleTabs;
    final List<String> startOptions = <String>[...vis];
    if (!startOptions.contains(s.startTabId)) startOptions.add(s.startTabId);
    return <Widget>[
      const Divider(),
      _SectionHeader(tr('탭 구성')),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          tr('갤러리·라이브러리·앨범은 홈에서 엽니다.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      for (int i = 0; i < vis.length; i++)
        ListTile(
          leading: const Icon(Icons.tab),
          title: Text(_tabLabel(vis[i])),
          subtitle: vis[i] == AppTab.home ? Text(tr('항상 표시')) : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Switch(
                value: !s.hiddenTabs.contains(vis[i]),
                onChanged: vis[i] == AppTab.home
                    ? null
                    : (bool v) => s.setTabHidden(vis[i], !v),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_upward, size: 20),
                tooltip: tr('위로'),
                onPressed: i == 0
                    ? null
                    : () =>
                          s.setTabOrder(_swap(s.tabOrder, vis[i], vis[i - 1])),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward, size: 20),
                tooltip: tr('아래로'),
                onPressed: i == vis.length - 1
                    ? null
                    : () =>
                          s.setTabOrder(_swap(s.tabOrder, vis[i], vis[i + 1])),
              ),
            ],
          ),
        ),
      SwitchListTile(
        secondary: const Icon(Icons.restore),
        title: Text(tr('마지막에 보던 탭으로 시작')),
        value: s.startWithLastTab,
        onChanged: s.setStartWithLastTab,
      ),
      SwitchListTile(
        secondary: const Icon(Icons.home_outlined),
        title: Text(tr('뒤로가기로 홈 탭으로')),
        subtitle: Text(
          tr('홈이 아닌 탭에서 더 뒤로 갈 곳이 없으면 홈 탭으로 돌아갑니다'),
        ),
        value: s.backToHome,
        onChanged: s.setBackToHome,
      ),
      ListTile(
        leading: const Icon(Icons.play_arrow_outlined),
        title: Text(tr('시작 탭')),
        subtitle: Text(_tabLabel(s.startTabId)),
        trailing: DropdownButton<String>(
          value: s.startTabId,
          onChanged: s.startWithLastTab
              ? null
              : (String? v) {
                  if (v != null) s.setStartTabId(v);
                },
          items: startOptions
              .map(
                (String id) => DropdownMenuItem<String>(
                  value: id,
                  child: Text(_tabLabel(id)),
                ),
              )
              .toList(),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final SettingsStore s = SettingsStore.instance;
    // 확장 폭은 두 단으로 나눈다(각 단이 폰 폭 정도). 한 단이면 720dp로 제한.
    final bool twoColumns =
        windowClassOf(MediaQuery.sizeOf(context).width).isExpanded;
    // 글자가 크거나 폭이 좁으면 SegmentedButton 대신 드롭다운을 쓴다
    // (제목이 한 글자 폭으로 세로 줄바꿈되는 것을 막는다).
    final bool compactControls =
        windowClassOf(MediaQuery.sizeOf(context).width).isCompact ||
        twoColumns ||
        MediaQuery.textScalerOf(context).scale(1) >= 1.15;
    return ListenableBuilder(
      listenable: s,
      builder: (BuildContext context, _) => Scaffold(
        appBar: AppBar(title: Text(tr('설정'))),
        body: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: twoColumns ? kSettingsMaxWidth * 2 : kSettingsMaxWidth,
            ),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints _) {
                const _SettingsColumnBreak columnBreak =
                    _SettingsColumnBreak();
                final List<Widget> all = <Widget>[
            _SectionHeader(tr('화면')),
            ListTile(
              leading: const Icon(Icons.translate),
              title: Text(tr('언어')),
              subtitle: Text(_languageLabel(s.appLanguage)),
              trailing: compactControls
                  ? DropdownButton<AppLanguage>(
                      value: s.appLanguage,
                      onChanged: (AppLanguage? v) {
                        if (v != null) s.setAppLanguage(v);
                      },
                      items: AppLanguage.values
                          .map(
                            (AppLanguage v) => DropdownMenuItem<AppLanguage>(
                              value: v,
                              child: Text(_languageLabel(v)),
                            ),
                          )
                          .toList(),
                    )
                  : SegmentedButton<AppLanguage>(
                showSelectedIcon: false,
                segments: <ButtonSegment<AppLanguage>>[
                  ButtonSegment<AppLanguage>(
                    value: AppLanguage.system,
                    label: Text(tr('시스템')),
                  ),
                  ButtonSegment<AppLanguage>(
                    value: AppLanguage.korean,
                    label: Text(tr('한국어')),
                  ),
                  const ButtonSegment<AppLanguage>(
                    value: AppLanguage.english,
                    label: Text('English'),
                  ),
                ],
                selected: <AppLanguage>{s.appLanguage},
                onSelectionChanged: (Set<AppLanguage> v) =>
                    s.setAppLanguage(v.first),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.brightness_6_outlined),
              title: Text(tr('테마')),
              subtitle: Text(_themeLabel(s.themeMode)),
              trailing: compactControls
                  ? DropdownButton<ThemeMode>(
                      value: s.themeMode,
                      onChanged: (ThemeMode? v) {
                        if (v != null) s.setThemeMode(v);
                      },
                      items: ThemeMode.values
                          .map(
                            (ThemeMode v) => DropdownMenuItem<ThemeMode>(
                              value: v,
                              child: Text(_themeLabel(v)),
                            ),
                          )
                          .toList(),
                    )
                  : SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: <ButtonSegment<ThemeMode>>[
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.system,
                    label: Text(tr('자동')),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.light,
                    label: Text(tr('라이트')),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.dark,
                    label: Text(tr('다크')),
                  ),
                ],
                selected: <ThemeMode>{s.themeMode},
                onSelectionChanged: (Set<ThemeMode> v) =>
                    s.setThemeMode(v.first),
              ),
            ),
            ..._tabConfig(context, s),
            columnBreak,
            _SectionHeader(tr('탐색기(갤러리모드)')),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                tr('목록 보기·라벨·스크러버 등 갤러리모드 표시 설정입니다.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: Text(tr('기본 화면')),
              subtitle: Text(_explorerRootLabel(s.explorerRootMode)),
              trailing: DropdownButton<ExplorerRootMode>(
                value: s.explorerRootMode,
                onChanged: (ExplorerRootMode? v) {
                  if (v != null) s.setExplorerRootMode(v);
                },
                items: ExplorerRootMode.values
                    .map(
                      (ExplorerRootMode e) =>
                          DropdownMenuItem<ExplorerRootMode>(
                            value: e,
                            child: Text(_explorerRootLabel(e)),
                          ),
                    )
                    .toList(),
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.vertical_split_outlined),
              title: Text(tr('폴더·파일 영역 구분')),
              subtitle: Text(tr('폴더를 먼저 묶고 파일을 따로 보여줍니다')),
              value: s.gallerySplitFolders,
              onChanged: s.setGallerySplitFolders,
            ),
            ListTile(
              leading: const Icon(Icons.view_list_outlined),
              title: Text(tr('목록 보기')),
              subtitle: Text(_tileViewLabel(s)),
              trailing: DropdownButton<String>(
                value: _tileViewKey(s),
                onChanged: (String? v) {
                  if (v == null) return;
                  switch (v) {
                    case 'grid':
                      s.setTileView(staggered: false);
                    case 'staggered-h':
                      s.setTileView(
                        staggered: true,
                        kind: StaggerKind.horizontal,
                      );
                    case 'staggered-v':
                      s.setTileView(
                        staggered: true,
                        kind: StaggerKind.vertical,
                      );
                    case 'staggered-b':
                      s.setTileView(staggered: true, kind: StaggerKind.both);
                  }
                },
                items: <DropdownMenuItem<String>>[
                  DropdownMenuItem<String>(
                    value: 'grid',
                    child: Text(tr('그리드')),
                  ),
                  DropdownMenuItem<String>(
                    value: 'staggered-h',
                    child: Text(tr('엇갈림 가로')),
                  ),
                  DropdownMenuItem<String>(
                    value: 'staggered-v',
                    child: Text(tr('엇갈림 세로')),
                  ),
                  DropdownMenuItem<String>(
                    value: 'staggered-b',
                    child: Text(tr('엇갈림 양방')),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: Text(tr('스크롤 방향')),
              subtitle: Text(tr('사진 갤러리와 목록에 함께 적용')),
              trailing: DropdownButton<GalleryAxis>(
                value: s.galleryAxis,
                onChanged: (GalleryAxis? v) {
                  if (v != null) s.setGalleryAxis(v);
                },
                items: <DropdownMenuItem<GalleryAxis>>[
                  DropdownMenuItem<GalleryAxis>(
                    value: GalleryAxis.vertical,
                    child: Text(tr('세로')),
                  ),
                  DropdownMenuItem<GalleryAxis>(
                    value: GalleryAxis.horizontal,
                    child: Text(tr('가로')),
                  ),
                ],
              ),
            ),
            _SliderRow(
              icon: Icons.grid_view_outlined,
              title: tr('목록 열 개수'),
              valueText: '${s.entryColumns}${tr('열')}',
              value: s.entryColumns.toDouble(),
              min: 2,
              max: 8,
              divisions: 6,
              sliderLabel: '${s.entryColumns}${tr('열')}',
              onChanged:
                  (s.entryViewMode == EntryViewMode.detail ||
                      s.entryViewMode == EntryViewMode.compact)
                  ? null
                  : (double v) => s.setEntryColumns(v.round()),
            ),
            ListTile(
              leading: const Icon(Icons.grid_view_outlined),
              title: Text(tr('갤러리 행/열 개수')),
              subtitle: Text('${s.galleryColumns}${tr('개')}'),
              trailing: DropdownButton<int>(
                value: s.galleryColumns,
                onChanged: (int? v) {
                  if (v != null) s.setGalleryColumns(v);
                },
                items: SettingsStore.galleryColumnOptions
                    .map(
                      (int v) => DropdownMenuItem<int>(
                        value: v,
                        child: Text('$v${tr('열')}'),
                      ),
                    )
                    .toList(),
              ),
            ),
            ListTile(
              leading: Icon(
                s.galleryAxis == GalleryAxis.vertical
                    ? Icons.swap_vert
                    : Icons.swap_horiz,
              ),
              title: Text(tr('스크롤 방향')),
              trailing: DropdownButton<GalleryAxis>(
                value: s.galleryAxis,
                onChanged: (GalleryAxis? v) {
                  if (v != null) s.setGalleryAxis(v);
                },
                items: <DropdownMenuItem<GalleryAxis>>[
                  DropdownMenuItem(
                    value: GalleryAxis.vertical,
                    child: Text(tr('세로')),
                  ),
                  DropdownMenuItem(
                    value: GalleryAxis.horizontal,
                    child: Text(tr('가로')),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.sort),
              title: Text(tr('사진 정렬')),
              subtitle: Text(photoSortLabel(s.photoSort)),
              trailing: DropdownButton<PhotoSort>(
                value: s.photoSort,
                onChanged: (PhotoSort? v) {
                  if (v != null) s.setPhotoSort(v);
                },
                items: PhotoSort.values
                    .map(
                      (PhotoSort e) => DropdownMenuItem<PhotoSort>(
                        value: e,
                        child: Text(photoSortLabel(e)),
                      ),
                    )
                    .toList(),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.touch_app_outlined),
              title: Text(tr('12·24열에서 사진 탭')),
              trailing: DropdownButton<DenseTapAction>(
                value: s.denseTapAction,
                onChanged: (DenseTapAction? v) {
                  if (v != null) s.setDenseTapAction(v);
                },
                items: <DropdownMenuItem<DenseTapAction>>[
                  DropdownMenuItem(
                    value: DenseTapAction.zoomIn,
                    child: Text(tr('확대(24열→12열, 12열→7열)')),
                  ),
                  DropdownMenuItem(
                    value: DenseTapAction.openNow,
                    child: Text(tr('바로 열기')),
                  ),
                ],
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.invert_colors_on),
              title: Text(tr('밝은 배경이면 색 반전')),
              subtitle: Text(tr('타일이 밝으면 라벨 글자를 어둡게 바꿉니다')),
              value: s.invertLabelOnBright,
              onChanged: s.setInvertLabelOnBright,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.text_fields),
              title: Text(tr('탭마다 라벨 크기 따로 조절')),
              subtitle: Text(tr('끄면 하나의 값이 모든 탭에, 켜면 갤러리/즐겨찾기를 따로 조절합니다')),
              value: s.labelFontPerTab,
              onChanged: s.setLabelFontPerTab,
            ),
            if (!s.labelFontPerTab)
              _SliderRow(
                icon: Icons.format_size,
                title: tr('라벨 글자 크기(모든 탭)'),
                valueText: '${(s.labelFontScale * 100).round()}%',
                value: s.labelFontScale,
                min: 0.7,
                max: 1.8,
                divisions: 11,
                sliderLabel: tr('라벨 글자 크기'),
                onChanged: s.setLabelFontScale,
              )
            else ...<Widget>[
              _SliderRow(
                icon: Icons.format_size,
                title: tr('라벨 글자 크기(갤러리)'),
                valueText: '${(s.labelFontScaleGallery * 100).round()}%',
                value: s.labelFontScaleGallery,
                min: 0.7,
                max: 1.8,
                divisions: 11,
                sliderLabel: tr('갤러리 라벨 글자 크기'),
                onChanged: s.setLabelFontScaleGallery,
              ),
              _SliderRow(
                icon: Icons.format_size,
                title: tr('라벨 글자 크기(즐겨찾기)'),
                valueText: '${(s.labelFontScaleFavorites * 100).round()}%',
                value: s.labelFontScaleFavorites,
                min: 0.7,
                max: 1.8,
                divisions: 11,
                sliderLabel: tr('즐겨찾기 라벨 글자 크기'),
                onChanged: s.setLabelFontScaleFavorites,
              ),
            ],
            _SliderRow(
              icon: Icons.folder_outlined,
              title: tr('폴더 라벨 숨김 열'),
              valueText: _limitText(s.labelMinColumnsFolder),
              value: s.labelMinColumnsFolder.toDouble(),
              min: 0,
              max: 24,
              divisions: 24,
              sliderLabel: _limitText(s.labelMinColumnsFolder),
              onChanged: (double v) => s.setLabelMinColumnsFolder(v.round()),
            ),
            _SliderRow(
              icon: Icons.menu_book_outlined,
              title: tr('책파일 라벨 숨김 열'),
              valueText: _limitText(s.labelMinColumnsBook),
              value: s.labelMinColumnsBook.toDouble(),
              min: 0,
              max: 24,
              divisions: 24,
              sliderLabel: _limitText(s.labelMinColumnsBook),
              onChanged: (double v) => s.setLabelMinColumnsBook(v.round()),
            ),
            _SliderRow(
              icon: Icons.photo_outlined,
              title: tr('지원되는 파일 라벨 숨김 열'),
              valueText: _limitText(s.labelMinColumnsSupported),
              value: s.labelMinColumnsSupported.toDouble(),
              min: 0,
              max: 24,
              divisions: 24,
              sliderLabel: _limitText(s.labelMinColumnsSupported),
              hint: tr('사진·동영상 등 앱에서 바로 열리는 파일입니다.'),
              onChanged: (double v) => s.setLabelMinColumnsSupported(v.round()),
            ),
            _SliderRow(
              icon: Icons.insert_drive_file_outlined,
              title: tr('지원되지 않는 파일 라벨 숨김 열'),
              valueText: _limitText(s.labelMinColumnsUnsupported),
              value: s.labelMinColumnsUnsupported.toDouble(),
              min: 0,
              max: 24,
              divisions: 24,
              sliderLabel: _limitText(s.labelMinColumnsUnsupported),
              hint: tr('연결프로그램으로 넘기는 파일입니다.'),
              onChanged: (double v) =>
                  s.setLabelMinColumnsUnsupported(v.round()),
            ),
            ListTile(
              leading: const Icon(Icons.label_outline),
              title: Text(tr('사진 라벨')),
              subtitle: Text(_photoLabelLabel(s.photoLabel)),
              trailing: DropdownButton<PhotoLabel>(
                value: s.photoLabel,
                onChanged: (PhotoLabel? v) {
                  if (v != null) s.setPhotoLabel(v);
                },
                items: <DropdownMenuItem<PhotoLabel>>[
                  DropdownMenuItem(
                    value: PhotoLabel.none,
                    child: Text(tr('표시 안 함')),
                  ),
                  DropdownMenuItem(
                    value: PhotoLabel.time,
                    child: Text(tr('시간')),
                  ),
                  DropdownMenuItem(
                    value: PhotoLabel.name,
                    child: Text(tr('이름')),
                  ),
                ],
              ),
            ),
            _SliderRow(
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
            const _NetworkCacheRow(),
            _SliderRow(
              icon: Icons.timer_outlined,
              title: tr('라벨 사라짐 시간'),
              valueText: '${s.photoLabelSeconds}${tr('초 (0 = 손 떼면 즉시)')}',
              value: s.photoLabelSeconds.toDouble(),
              min: 0,
              max: 10,
              divisions: 10,
              sliderLabel: '${s.photoLabelSeconds}${tr('초')}',
              onChanged: (double v) => s.setPhotoLabelSeconds(v.round()),
            ),
            _SliderRow(
              icon: Icons.visibility_outlined,
              title: tr('사진 갤러리 라벨 표시 시작 열'),
              valueText: s.photoLabelMinColumns == 0
                  ? tr('모든 열')
                  : '${s.photoLabelMinColumns}${tr('열')}${tr(' 이상')}',
              value: s.photoLabelMinColumns.toDouble(),
              min: 0,
              max: 24,
              divisions: 24,
              sliderLabel: s.photoLabelMinColumns == 0
                  ? tr('모든 열')
                  : '${s.photoLabelMinColumns}${tr('열')}${tr(' 이상')}',
              hint: tr(
                '0 = 모든 밀도에서 표시하고, 설정한 열 수 이상부터 표시합니다. 메인갤러리(기기 사진)에만 적용됩니다.',
              ),
              onChanged: (double v) => s.setPhotoLabelMinColumns(v.round()),
            ),
            _SliderRow(
              icon: Icons.drag_indicator,
              title: tr('스크러버 표시 시간'),
              valueText: '${s.scrubberHandleSeconds}${tr('초')}',
              value: s.scrubberHandleSeconds.toDouble(),
              min: 0,
              max: 10,
              divisions: 10,
              sliderLabel: '${s.scrubberHandleSeconds}${tr('초')}',
              hint: tr('0초는 스크롤이 움직이는 동안만 표시하고 멈추면 바로 숨김'),
              onChanged: (double v) => s.setScrubberHandleSeconds(v.round()),
            ),
            _SliderRow(
              icon: Icons.width_normal_outlined,
              title: tr('가장자리 감도 구간'),
              valueText: '${tr('양 끝 각각 ')}${s.scrubberEdgeZonePercent}%',
              value: s.scrubberEdgeZonePercent.toDouble(),
              min: 0,
              max: 45,
              divisions: 45,
              sliderLabel: '${s.scrubberEdgeZonePercent}%',
              hint: tr('세로 스크롤: 왼쪽 최저·오른쪽 최대, 가로 스크롤: 위쪽 최저·아래쪽 최대'),
              onChanged: (double v) => s.setScrubberEdgeZonePercent(v.round()),
            ),
            ListTile(
              leading: const Icon(Icons.timeline),
              title: Text(tr('감도 곡선')),
              subtitle: Text(
                tr('가장자리에서 바깥으로 감도가 열리는 방식'),
              ),
              trailing: DropdownButton<int>(
                key: const Key('settings_scrubber_curve'),
                value: s.scrubberCurveIndex,
                onChanged: (int? v) {
                  if (v != null) s.setScrubberCurveIndex(v);
                },
                items: <DropdownMenuItem<int>>[
                  DropdownMenuItem<int>(value: 0, child: Text(tr('지수(권장)'))),
                  DropdownMenuItem<int>(value: 1, child: Text(tr('제곱'))),
                  DropdownMenuItem<int>(value: 2, child: Text(tr('세제곱'))),
                ],
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.vertical_align_center),
              title: Text(tr('가장자리 구간 무시')),
              subtitle: Text(
                tr('양 끝 고정 구간을 쓰지 않고 화면 전체 폭에 감도 곡선을 폅니다'),
              ),
              value: s.scrubberIgnoreEdgeZone,
              onChanged: s.setScrubberIgnoreEdgeZone,
            ),
            _SliderRow(
              icon: Icons.tune,
              title: tr('최저 감도'),
              valueText: _sensitivityLabel(s.scrubberMinSensitivityPercent),
              value: _sensitivitySliderValue(s.scrubberMinSensitivityPercent),
              min: 0,
              max: 1,
              divisions: null,
              sliderLabel: _sensitivityLabel(s.scrubberMinSensitivityPercent),
              hint: tr('0.01%~100% 로그 조정, 가운데 구간은 선택한 곡선대로 변화'),
              onChanged: (double v) =>
                  s.setScrubberMinSensitivityPercent(_sensitivityFromSlider(v)),
            ),
            const Divider(),
            _SectionHeader(tr('폴더별 설정')),
            _SliderRow(
              icon: Icons.folder_special_outlined,
              title: tr('폴더별 설정 기억 개수'),
              valueText: '${s.folderPrefsLimit}${tr('개')}',
              value: s.folderPrefsLimit.toDouble(),
              min: 50,
              max: 2000,
              divisions: 39,
              sliderLabel: '${s.folderPrefsLimit}${tr('개')}',
              hint: tr('폴더마다 기억하는 정렬·보기 방식 개수입니다. 넘으면 오래된 것부터 지웁니다.'),
              onChanged: (double v) {
                s.setFolderPrefsLimit(v.round());
                FolderPrefsStore.instance.applyLimit();
              },
            ),
            const _FolderPrefsRow(),
            const Divider(),
            _SectionHeader(tr('리딩(리더)')),
            SwitchListTile(
              secondary: const Icon(Icons.menu_book_outlined),
              title: Text(tr('기본 2페이지 보기')),
              subtitle: Text(tr('새로 여는 만화에 적용')),
              value: s.readerTwoPage,
              onChanged: s.setReaderTwoPage,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.crop_din),
              title: Text(tr('여백 자르기 기본 켜기')),
              value: s.readerCrop,
              onChanged: s.setReaderCrop,
            ),
            const Divider(),
            _SectionHeader(tr('미리보기')),
            _SliderRow(
              icon: Icons.preview_outlined,
              // 책은 '다음 장', 폴더는 '양옆 장수'로 쓰인다.
              title: tr('미리보기 장수'),
              valueText: '${s.bookPreviewCount}${tr('장')}',
              value: s.bookPreviewCount.toDouble(),
              min: 1,
              max: 8,
              divisions: 7,
              sliderLabel: '${s.bookPreviewCount}${tr('장')}',
              hint: tr('책을 누르면 표지 아래에 함께 보여 줄 다음 페이지 수입니다.'),
              onChanged: (double v) => s.setBookPreviewCount(v.round()),
            ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.swipe),
              title: Text(tr('미리보기를 자유롭게 흐르기')),
              subtitle: Text(tr('켜면 손가락 따라 부드럽게 흐르고, 끄면 항목에 맞춰 붙습니다')),
              value: s.previewStripFlow,
              onChanged: s.setPreviewStripFlow,
            ),
            const Divider(),
            _SectionHeader(tr('히스토리')),
            SwitchListTile(
              secondary: const Icon(Icons.history),
              title: Text(tr('그 외 파일도 기록')),
              subtitle: Text(tr('리딩모드로 연 단일 이미지·영상·텍스트도 기록에 남깁니다')),
              value: s.recordOtherFiles,
              onChanged: s.setRecordOtherFiles,
            ),
            const Divider(),
            _SectionHeader(tr('캐시')),
            const _CacheTtlRow(),
            const Divider(),
            _SectionHeader(tr('정보')),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('LAF Gallery'),
              subtitle: Text(
                tr('사진·동영상 갤러리 + 만화/PDF 뷰어\n버전 1.66.1 · SMB3 암호화 지원'),
              ),
            ),
                ];
                final int split =
                    all.indexWhere((Widget w) => identical(w, columnBreak));
                final bool twoColumns =
                    split > 0 &&
                    windowClassOf(
                      MediaQuery.sizeOf(context).width,
                    ).isExpanded;
                if (!twoColumns) {
                  return ListView(
                    children: <Widget>[
                      for (final Widget w in all)
                        if (!identical(w, columnBreak)) w,
                    ],
                  );
                }
                return SingleChildScrollView(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: all.sublist(0, split),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: all.sublist(split + 1),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 설정에서 쓰는 긴 조정바 한 줄(제목·현재값·슬라이더·도움말).
/// 네트워크 캐시 사용량을 보여 주고 비울 수 있게 한다.
class _NetworkCacheRow extends StatefulWidget {
  const _NetworkCacheRow();

  @override
  State<_NetworkCacheRow> createState() => _NetworkCacheRowState();
}

class _NetworkCacheRowState extends State<_NetworkCacheRow> {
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
        _SliderRow(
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

/// 폴더별로 기억한 정렬·보기 설정을 지우는 줄.
class _FolderPrefsRow extends StatefulWidget {
  const _FolderPrefsRow();

  @override
  State<_FolderPrefsRow> createState() => _FolderPrefsRowState();
}

class _FolderPrefsRowState extends State<_FolderPrefsRow> {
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
      key: const Key('settings_folder_prefs'),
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

class _SliderRow extends StatelessWidget {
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

  const _SliderRow({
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

/// 압축파일 페이지 캐시 보관 기간(일).
class _CacheTtlRow extends StatefulWidget {
  const _CacheTtlRow();

  @override
  State<_CacheTtlRow> createState() => _CacheTtlRowState();
}

class _CacheTtlRowState extends State<_CacheTtlRow> {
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

class _SectionHeader extends StatelessWidget {
  final String label;

  const _SectionHeader(this.label);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

/// 확장 폭 2열 배치에서 왼쪽/오른쪽 단을 가르는 표식(화면에는 그리지 않는다).
class _SettingsColumnBreak extends StatelessWidget {
  const _SettingsColumnBreak();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
