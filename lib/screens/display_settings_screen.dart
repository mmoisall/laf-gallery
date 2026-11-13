import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/folder_prefs_store.dart';
import '../data/photos_repository.dart';
import '../data/settings_store.dart';
import '../widgets/breakpoints.dart';
import '../widgets/settings_controls.dart';
import '../widgets/shell_insets.dart';

/// 보이는 방식(테마·탭·탐색기·폴더·리더·미리보기)을 모아 둔 표시 설정 화면.
///
/// 모바일에서는 섹션을 위에서 아래로 이어 붙인 단순 목록이고, 확장 폭에서는
/// 왼쪽 섹션 목록 + 오른쪽 옵션의 두 단으로 나눈다. 값은 [SettingsStore]의
/// 기존 키를 그대로 쓰므로 저장/복원 동작은 바뀌지 않는다.
class DisplaySettingsScreen extends StatefulWidget {
  /// null이면 전체 섹션, 값이 있으면 그 섹션만 연다.
  /// (Settings의 분류 링크는 해당 섹션만 연다.)
  final int? initialSection;

  const DisplaySettingsScreen({super.key, this.initialSection});

  @override
  State<DisplaySettingsScreen> createState() => _DisplaySettingsScreenState();
}

class _DisplaySettingsScreenState extends State<DisplaySettingsScreen> {
  static const List<String> _sectionIds = <String>[
    'screen',
    'tabs',
    'explorer',
    'folders',
    'reader',
    'video',
    'previews',
  ];

  late int _section;

  @override
  void initState() {
    super.initState();
    _section = (widget.initialSection ?? 0).clamp(0, _sectionIds.length - 1);
  }

  static String _sectionTitle(String id) => switch (id) {
    'screen' => tr('화면'),
    'tabs' => tr('탭 구성'),
    'explorer' => tr('탐색기(갤러리모드)'),
    'folders' => tr('폴더별 설정'),
    'reader' => tr('리딩(리더)'),
    'video' => tr('동영상'),
    _ => tr('미리보기'),
  };

  static String _themeLabel(ThemeMode m) => switch (m) {
    ThemeMode.system => tr('시스템'),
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
    AppTab.custom => tr('커스텀'),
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

  List<Widget> _screenSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickChoice(
            icon: Icons.brightness_6_outlined,
            title: tr('테마'),
            value: _themeLabel(s.themeMode),
            info: tr('시스템은 기기 설정을 따르고, 라이트/다크는 앱에 고정합니다.'),
            onTap: () async {
              final ThemeMode? v = await showSettingsChoiceSheet<ThemeMode>(
                context,
                title: tr('테마'),
                selected: s.themeMode,
                options: <(ThemeMode, String)>[
                  for (final ThemeMode v in ThemeMode.values)
                    (v, _themeLabel(v)),
                ],
              );
              if (v != null) s.setThemeMode(v);
            },
          ),
        ],
      ),
    ];
  }

  List<Widget> _tabConfig(BuildContext context, SettingsStore s) {
    // 숨긴 탭도 목록에 남겨야 앱 안에서 다시 켤 수 있다. visibleTabs만
    // 순회하면 숨김 행 자체가 사라져 복구 경로가 없어진다.
    final List<String> all = s.tabOrder;
    final List<String> startOptions = <String>[...all];
    if (!startOptions.contains(s.startTabId)) startOptions.add(s.startTabId);
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          tr('갤러리·라이브러리·앨범은 홈에서 엽니다.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      for (int i = 0; i < all.length; i++)
        ListTile(
          leading: Icon(
            Icons.tab,
            color: s.hiddenTabs.contains(all[i])
                ? Theme.of(context).disabledColor
                : null,
          ),
          title: Text(
            _tabLabel(all[i]),
            style: s.hiddenTabs.contains(all[i])
                ? TextStyle(color: Theme.of(context).disabledColor)
                : null,
          ),
          subtitle: all[i] == AppTab.home
              ? Text(tr('항상 표시'))
              : s.hiddenTabs.contains(all[i])
              ? Text(tr('숨김'))
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Switch(
                value: !s.hiddenTabs.contains(all[i]),
                onChanged: all[i] == AppTab.home
                    ? null
                    : (bool v) => s.setTabHidden(all[i], !v),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_upward, size: 20),
                tooltip: tr('위로'),
                onPressed: i == 0
                    ? null
                    : () =>
                          s.setTabOrder(_swap(s.tabOrder, all[i], all[i - 1])),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward, size: 20),
                tooltip: tr('아래로'),
                onPressed: i == all.length - 1
                    ? null
                    : () =>
                          s.setTabOrder(_swap(s.tabOrder, all[i], all[i + 1])),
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
        subtitle: Text(tr('홈이 아닌 탭에서 더 뒤로 갈 곳이 없으면 홈 탭으로 돌아갑니다')),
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

  List<Widget> _explorerSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          tr('목록 보기·라벨·스크러버 등 갤러리모드 표시 설정입니다.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      ListTile(
        leading: const Icon(Icons.folder_open_outlined),
        title: Text(tr('기본 화면'), maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(_explorerRootLabel(s.explorerRootMode)),
        trailing: DropdownButton<ExplorerRootMode>(
          value: s.explorerRootMode,
          onChanged: (ExplorerRootMode? v) {
            if (v != null) s.setExplorerRootMode(v);
          },
          items: ExplorerRootMode.values
              .map(
                (ExplorerRootMode e) => DropdownMenuItem<ExplorerRootMode>(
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
                s.setTileView(staggered: true, kind: StaggerKind.horizontal);
              case 'staggered-v':
                s.setTileView(staggered: true, kind: StaggerKind.vertical);
              case 'staggered-b':
                s.setTileView(staggered: true, kind: StaggerKind.both);
            }
          },
          items: <DropdownMenuItem<String>>[
            DropdownMenuItem<String>(value: 'grid', child: Text(tr('그리드'))),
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
      SettingsSliderRow(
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
        title: Text(tr('갤러리 열 개수')),
        subtitle: Text('${s.galleryColumns}${tr('열')}'),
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
        subtitle: Text(tr('확대는 24열→12열, 12열→7열로 바뀝니다')),
        trailing: DropdownButton<DenseTapAction>(
          value: s.denseTapAction,
          onChanged: (DenseTapAction? v) {
            if (v != null) s.setDenseTapAction(v);
          },
          items: <DropdownMenuItem<DenseTapAction>>[
            DropdownMenuItem<DenseTapAction>(
              value: DenseTapAction.zoomIn,
              child: Text(tr('확대')),
            ),
            DropdownMenuItem<DenseTapAction>(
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
        SettingsSliderRow(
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
        SettingsSliderRow(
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
        SettingsSliderRow(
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
      SettingsSliderRow(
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
      SettingsSliderRow(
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
      SettingsSliderRow(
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
      SettingsSliderRow(
        icon: Icons.insert_drive_file_outlined,
        title: tr('지원되지 않는 파일 라벨 숨김 열'),
        valueText: _limitText(s.labelMinColumnsUnsupported),
        value: s.labelMinColumnsUnsupported.toDouble(),
        min: 0,
        max: 24,
        divisions: 24,
        sliderLabel: _limitText(s.labelMinColumnsUnsupported),
        hint: tr('연결프로그램으로 넘기는 파일입니다.'),
        onChanged: (double v) => s.setLabelMinColumnsUnsupported(v.round()),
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
            DropdownMenuItem<PhotoLabel>(
              value: PhotoLabel.none,
              child: Text(tr('표시 안 함')),
            ),
            DropdownMenuItem<PhotoLabel>(
              value: PhotoLabel.time,
              child: Text(tr('시간')),
            ),
            DropdownMenuItem<PhotoLabel>(
              value: PhotoLabel.name,
              child: Text(tr('이름')),
            ),
          ],
        ),
      ),
      SettingsSliderRow(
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
      SettingsSliderRow(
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
        hint: tr('0 = 모든 밀도에서 표시하고, 설정한 열 수 이상부터 표시합니다. 메인갤러리(기기 사진)에만 적용됩니다.'),
        onChanged: (double v) => s.setPhotoLabelMinColumns(v.round()),
      ),
      SettingsSliderRow(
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
      SettingsSliderRow(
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
        subtitle: Text(tr('가장자리에서 바깥으로 감도가 열리는 방식')),
        trailing: DropdownButton<int>(
          key: const Key('custom_scrubber_curve'),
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
        subtitle: Text(tr('양 끝 고정 구간을 쓰지 않고 화면 전체 폭에 감도 곡선을 폅니다')),
        value: s.scrubberIgnoreEdgeZone,
        onChanged: s.setScrubberIgnoreEdgeZone,
      ),
      SettingsSliderRow(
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
    ];
  }

  List<Widget> _folderSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsSliderRow(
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
      const FolderPrefsRow(),
    ];
  }

  List<Widget> _readerSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickToggle(
            icon: Icons.menu_book_outlined,
            title: tr('기본 2페이지 보기'),
            value: s.readerTwoPage ? tr('켜짐') : tr('꺼짐'),
            on: s.readerTwoPage,
            onTap: () => s.setReaderTwoPage(!s.readerTwoPage),
            info: tr('새로 여는 만화에만 적용하고, 이미 저장된 책 설정은 유지합니다.'),
          ),
          SettingsQuickToggle(
            icon: Icons.crop_din,
            title: tr('여백 자르기 기본 켜기'),
            value: s.readerCrop ? tr('켜짐') : tr('꺼짐'),
            on: s.readerCrop,
            onTap: () => s.setReaderCrop(!s.readerCrop),
            info: tr('새로 여는 만화의 여백을 줄여 화면에 더 크게 표시합니다.'),
          ),
        ],
      ),
    ];
  }

  /// 동영상 플레이어 기본값.
  ///
  /// 여기 값은 플레이어를 새로 열 때만 읽는다. 재생 중 바꾼 배속/음소거 등은
  /// 그 화면 세션에만 남는다(스펙: "현재 세션에서 바꾼 값은 유지").
  List<Widget> _videoSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          tr('동영상 플레이어 기본값입니다. 새로 연 영상부터 적용됩니다.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      SettingsSliderRow(
        key: const Key('custom_video_speed'),
        icon: Icons.speed,
        title: tr('기본 배속'),
        valueText: _speedText(s.videoDefaultSpeed),
        value: s.videoDefaultSpeed,
        min: 0.5,
        max: 2.0,
        divisions: 6,
        sliderLabel: _speedText(s.videoDefaultSpeed),
        onChanged: s.setVideoDefaultSpeed,
      ),
      SettingsSliderRow(
        key: const Key('custom_video_hide'),
        icon: Icons.visibility_off_outlined,
        title: tr('컨트롤 자동 숨김'),
        valueText: s.videoAutoHideSeconds == 0
            ? tr('끔')
            : '${s.videoAutoHideSeconds}${tr('초')}',
        value: s.videoAutoHideSeconds.toDouble(),
        min: 0,
        max: 10,
        divisions: 10,
        sliderLabel: s.videoAutoHideSeconds == 0
            ? tr('끔')
            : '${s.videoAutoHideSeconds}${tr('초')}',
        hint: tr('재생 중 컨트롤이 사라지기까지의 시간입니다. 0이면 숨기지 않습니다.'),
        onChanged: (double v) => s.setVideoAutoHideSeconds(v.round()),
      ),
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickChoice(
            key: const Key('custom_video_seek'),
            icon: Icons.fast_forward_outlined,
            title: tr('더블탭 이동'),
            value: '${s.videoSeekSeconds}${tr('초')}',
            info: tr('두 번 누르면 좌우로 건너뛰는 시간입니다.'),
            onTap: () async {
              final int? v = await showSettingsChoiceSheet<int>(
                context,
                title: tr('더블탭 이동'),
                selected: s.videoSeekSeconds,
                options: <(int, String)>[
                  for (final int v in SettingsStore.videoSeekOptions)
                    (v, '$v${tr('초')}'),
                ],
              );
              if (v != null) s.setVideoSeekSeconds(v);
            },
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_hold'),
            icon: Icons.speed,
            title: tr('길게 눌러 2배속'),
            value: s.videoHold2x ? tr('켜짐') : tr('꺼짐'),
            on: s.videoHold2x,
            onTap: () => s.setVideoHold2x(!s.videoHold2x),
            info: tr('끄면 길게 눌러도 배속이 바뀌지 않습니다.'),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_resume'),
            icon: Icons.history,
            title: tr('이어보기'),
            value: s.videoResume ? tr('켜짐') : tr('꺼짐'),
            on: s.videoResume,
            onTap: () => s.setVideoResume(!s.videoResume),
            info: tr('영상별 마지막 위치에서 계속 재생합니다.'),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_autoplay'),
            icon: Icons.skip_next_outlined,
            title: tr('다음 영상 자동 재생'),
            value: s.videoAutoplayNext ? tr('켜짐') : tr('꺼짐'),
            on: s.videoAutoplayNext,
            onTap: () => s.setVideoAutoplayNext(!s.videoAutoplayNext),
            info: tr('반복이 켜져 있으면 동작하지 않습니다.'),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_loop'),
            icon: Icons.repeat,
            title: tr('기본 반복'),
            value: s.videoLoop ? tr('켜짐') : tr('꺼짐'),
            on: s.videoLoop,
            onTap: () => s.setVideoLoop(!s.videoLoop),
            info: tr('새로 연 영상부터 한 개 반복합니다.'),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_muted'),
            icon: Icons.volume_off_outlined,
            title: tr('기본 음소거'),
            value: s.videoMuted ? tr('켜짐') : tr('꺼짐'),
            on: s.videoMuted,
            onTap: () => s.setVideoMuted(!s.videoMuted),
          ),
          SettingsQuickToggle(
            key: const Key('custom_video_fill'),
            icon: Icons.fit_screen_outlined,
            title: tr('화면 채우기'),
            value: s.videoFill ? tr('켜짐') : tr('꺼짐'),
            on: s.videoFill,
            onTap: () => s.setVideoFill(!s.videoFill),
            info: tr('영상을 화면에 꽉 채웁니다.'),
          ),
        ],
      ),
    ];
  }

  /// `1.00` → `1`, `0.75` → `0.75`처럼 뒤쪽 0을 지운 배속 표기.
  static String _speedText(double v) {
    final String fixed = v.toStringAsFixed(2);
    return '${fixed.replaceFirst(RegExp(r'\.?0+$'), '')}x';
  }

  List<Widget> _previewSection(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsSliderRow(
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
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickToggle(
            key: const Key('custom_external_book_preview'),
            icon: Icons.open_in_new,
            title: tr('외부에서 열 때 미리보기'),
            value: s.externalBookPreview ? tr('켜짐') : tr('꺼짐'),
            on: s.externalBookPreview,
            onTap: () => s.setExternalBookPreview(!s.externalBookPreview),
            info: tr('끄면 다른 앱에서 연 PDF·만화를 리딩모드로 엽니다.'),
          ),
          SettingsQuickToggle(
            icon: Icons.swipe,
            title: tr('미리보기를 자유롭게 흐르기'),
            value: s.previewStripFlow ? tr('켜짐') : tr('꺼짐'),
            on: s.previewStripFlow,
            onTap: () => s.setPreviewStripFlow(!s.previewStripFlow),
            info: tr('켜면 손가락을 따라 부드럽게 흐르고, 끄면 항목에 맞춰 붙습니다.'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _sectionBody(BuildContext context, SettingsStore s, String id) =>
      switch (id) {
        'screen' => _screenSection(context, s),
        'tabs' => _tabConfig(context, s),
        'explorer' => _explorerSection(context, s),
        'folders' => _folderSection(context, s),
        'reader' => _readerSection(context, s),
        'video' => _videoSection(context, s),
        _ => _previewSection(context, s),
      };

  @override
  Widget build(BuildContext context) {
    final SettingsStore s = SettingsStore.instance;
    final bool wide = windowClassOf(MediaQuery.sizeOf(context).width)
        .isExpanded;
    final int selected = _section.clamp(0, _sectionIds.length - 1);
    final bool detail = widget.initialSection != null;
    return ListenableBuilder(
      listenable: s,
      builder: (BuildContext context, _) {
        final double strip = ShellInsets.stripOf(context);
        return Scaffold(
          appBar: PreferredSize(
            preferredSize: Size.fromHeight(kToolbarHeight + strip),
            child: Padding(
              padding: EdgeInsets.only(top: strip),
              child: AppBar(title: Text(tr('표시 설정'))),
            ),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: wide
                    ? kSettingsMaxWidth + 220 + 1
                    : kSettingsMaxWidth,
              ),
              child: wide
                  ? Row(
                      children: <Widget>[
                        SizedBox(
                          width: 220,
                          child: ListView(
                            children: <Widget>[
                              for (int i = 0; i < _sectionIds.length; i++)
                                ListTile(
                                  key: Key('display_section_${_sectionIds[i]}'),
                                  selected: i == selected,
                                  leading: Icon(
                                    _sectionIcon(_sectionIds[i]),
                                    color: i == selected
                                        ? Theme.of(context).colorScheme.primary
                                        : null,
                                  ),
                                  title: Text(_sectionTitle(_sectionIds[i])),
                                  onTap: () => setState(() => _section = i),
                                ),
                            ],
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: ListView(
                            children: <Widget>[
                              SettingsSectionHeader(
                                _sectionTitle(_sectionIds[selected]),
                              ),
                              ..._sectionBody(
                                context,
                                s,
                                _sectionIds[selected],
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      children: <Widget>[
                        if (detail) ...<Widget>[
                          SettingsSectionHeader(
                            _sectionTitle(_sectionIds[selected]),
                          ),
                          ..._sectionBody(context, s, _sectionIds[selected]),
                        ] else
                          for (
                            int i = 0;
                            i < _sectionIds.length;
                            i++
                          ) ...<Widget>[
                            SettingsSectionHeader(
                              _sectionTitle(_sectionIds[i]),
                            ),
                            ..._sectionBody(context, s, _sectionIds[i]),
                          ],
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  static IconData _sectionIcon(String id) => switch (id) {
    'screen' => Icons.palette_outlined,
    'tabs' => Icons.tab,
    'explorer' => Icons.folder_outlined,
    'folders' => Icons.folder_special_outlined,
    'reader' => Icons.menu_book_outlined,
    'video' => Icons.movie_outlined,
    _ => Icons.preview_outlined,
  };
}
