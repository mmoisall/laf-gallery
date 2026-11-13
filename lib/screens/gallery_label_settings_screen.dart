import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/photos_repository.dart';
import '../data/settings_store.dart';
import '../widgets/settings_controls.dart';
import '../widgets/shell_insets.dart';

enum _GalleryTab { grid, label, scroll }

/// 갤러리·라벨 설정. 그리드 / 라벨 / 스크롤 세 탭으로 나눈다.
class GalleryLabelSettingsScreen extends StatefulWidget {
  const GalleryLabelSettingsScreen({super.key});

  @override
  State<GalleryLabelSettingsScreen> createState() =>
      _GalleryLabelSettingsScreenState();
}

class _GalleryLabelSettingsScreenState
    extends State<GalleryLabelSettingsScreen> {
  _GalleryTab _tab = _GalleryTab.grid;

  @override
  Widget build(BuildContext context) {
    final SettingsStore s = SettingsStore.instance;
    final double strip = ShellInsets.stripOf(context);
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(kToolbarHeight + strip),
        child: Padding(
          padding: EdgeInsets.only(top: strip),
          child: AppBar(title: Text(tr('갤러리·라벨'))),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListenableBuilder(
            listenable: s,
            builder: (BuildContext context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: <Widget>[
                SegmentedButton<_GalleryTab>(
                  showSelectedIcon: false,
                  segments: const <ButtonSegment<_GalleryTab>>[
                    ButtonSegment<_GalleryTab>(
                      value: _GalleryTab.grid,
                      label: Text('그리드'),
                    ),
                    ButtonSegment<_GalleryTab>(
                      value: _GalleryTab.label,
                      label: Text('라벨'),
                    ),
                    ButtonSegment<_GalleryTab>(
                      value: _GalleryTab.scroll,
                      label: Text('스크롤'),
                    ),
                  ],
                  selected: <_GalleryTab>{_tab},
                  onSelectionChanged: (Set<_GalleryTab> v) =>
                      setState(() => _tab = v.first),
                ),
                const SizedBox(height: 16),
                ...switch (_tab) {
                  _GalleryTab.grid => _grid(context, s),
                  _GalleryTab.label => _label(context, s),
                  _GalleryTab.scroll => _scroll(context, s),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _grid(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickChoice(
            icon: Icons.grid_view_outlined,
            title: tr('갤러리 열 개수'),
            value: '${s.galleryColumns}${tr('열')}',
            onTap: () async {
              final int? v = await showSettingsChoiceSheet<int>(
                context,
                title: tr('갤러리 열 개수'),
                selected: s.galleryColumns,
                options: <(int, String)>[
                  for (final int v in SettingsStore.galleryColumnOptions)
                    (v, '$v${tr('열')}'),
                ],
              );
              if (v != null) s.setGalleryColumns(v);
            },
          ),
          SettingsQuickChoice(
            icon: Icons.view_list_outlined,
            title: tr('목록 보기'),
            value: _tileViewLabel(s),
            onTap: () async {
              final String? v = await showSettingsChoiceSheet<String>(
                context,
                title: tr('목록 보기'),
                selected: _tileViewKey(s),
                options: <(String, String)>[
                  ('grid', tr('그리드')),
                  ('staggered-h', tr('엇갈림 가로')),
                  ('staggered-v', tr('엇갈림 세로')),
                  ('staggered-b', tr('엇갈림 양방')),
                ],
              );
              if (v == null) return;
              switch (v) {
                case 'staggered-h':
                  s.setTileView(staggered: true, kind: StaggerKind.horizontal);
                case 'staggered-v':
                  s.setTileView(staggered: true, kind: StaggerKind.vertical);
                case 'staggered-b':
                  s.setTileView(staggered: true, kind: StaggerKind.both);
                default:
                  s.setTileView(staggered: false);
              }
            },
          ),
          SettingsQuickToggle(
            icon: Icons.vertical_split_outlined,
            title: tr('폴더·파일 영역 구분'),
            value: s.gallerySplitFolders ? tr('켜짐') : tr('꺼짐'),
            on: s.gallerySplitFolders,
            onTap: () => s.setGallerySplitFolders(!s.gallerySplitFolders),
            info: tr('폴더를 먼저 묶고 파일을 따로 보여줍니다.'),
          ),
          SettingsQuickChoice(
            icon: Icons.sort,
            title: tr('사진 정렬'),
            value: photoSortLabel(s.photoSort),
            onTap: () async {
              final PhotoSort? v = await showSettingsChoiceSheet<PhotoSort>(
                context,
                title: tr('사진 정렬'),
                selected: s.photoSort,
                options: <(PhotoSort, String)>[
                  for (final PhotoSort e in PhotoSort.values)
                    (e, photoSortLabel(e)),
                ],
              );
              if (v != null) s.setPhotoSort(v);
            },
          ),
          SettingsQuickChoice(
            icon: Icons.touch_app_outlined,
            title: tr('12·24열에서 사진 탭'),
            value: s.denseTapAction == DenseTapAction.zoomIn
                ? tr('확대')
                : tr('바로 열기'),
            info: tr('확대는 24열→12열, 12열→7열로 바뀝니다.'),
            onTap: () async {
              final DenseTapAction? v =
                  await showSettingsChoiceSheet<DenseTapAction>(
                    context,
                    title: tr('12·24열에서 사진 탭'),
                    selected: s.denseTapAction,
                    options: <(DenseTapAction, String)>[
                      (DenseTapAction.zoomIn, tr('확대')),
                      (DenseTapAction.openNow, tr('바로 열기')),
                    ],
                  );
              if (v != null) s.setDenseTapAction(v);
            },
          ),
        ],
      ),
      SettingsSliderRow(
        icon: Icons.view_column_outlined,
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
    ];
  }

  List<Widget> _label(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickToggle(
            icon: Icons.invert_colors_on,
            title: tr('밝은 배경이면 색 반전'),
            value: s.invertLabelOnBright ? tr('켜짐') : tr('꺼짐'),
            on: s.invertLabelOnBright,
            onTap: () => s.setInvertLabelOnBright(!s.invertLabelOnBright),
            info: tr('밝은 썸네일 위에서 라벨 글자를 어둡게 바꿉니다.'),
          ),
          SettingsQuickToggle(
            icon: Icons.text_fields,
            title: tr('탭마다 라벨 크기 따로'),
            value: s.labelFontPerTab ? tr('켜짐') : tr('꺼짐'),
            on: s.labelFontPerTab,
            onTap: () => s.setLabelFontPerTab(!s.labelFontPerTab),
            info: tr('끄면 하나의 값이 모든 탭에, 켜면 갤러리/즐겨찾기를 따로 조절합니다.'),
          ),
          SettingsQuickChoice(
            icon: Icons.label_outline,
            title: tr('사진 라벨'),
            value: _photoLabelLabel(s.photoLabel),
            onTap: () async {
              final PhotoLabel? v = await showSettingsChoiceSheet<PhotoLabel>(
                context,
                title: tr('사진 라벨'),
                selected: s.photoLabel,
                options: <(PhotoLabel, String)>[
                  (PhotoLabel.none, tr('표시 안 함')),
                  (PhotoLabel.time, tr('시간')),
                  (PhotoLabel.name, tr('이름')),
                ],
              );
              if (v != null) s.setPhotoLabel(v);
            },
          ),
        ],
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
    ];
  }

  List<Widget> _scroll(BuildContext context, SettingsStore s) {
    return <Widget>[
      SettingsQuickGrid(
        children: <Widget>[
          SettingsQuickChoice(
            icon: Icons.swap_horiz,
            title: tr('스크롤 방향'),
            value: s.galleryAxis == GalleryAxis.vertical ? tr('세로') : tr('가로'),
            info: tr('사진 갤러리와 목록에 함께 적용합니다.'),
            onTap: () async {
              final GalleryAxis? v = await showSettingsChoiceSheet<GalleryAxis>(
                context,
                title: tr('스크롤 방향'),
                selected: s.galleryAxis,
                options: <(GalleryAxis, String)>[
                  (GalleryAxis.vertical, tr('세로')),
                  (GalleryAxis.horizontal, tr('가로')),
                ],
              );
              if (v != null) s.setGalleryAxis(v);
            },
          ),
          SettingsQuickChoice(
            key: const Key('custom_scrubber_curve'),
            icon: Icons.timeline,
            title: tr('감도 곡선'),
            value: _scrubberCurveLabel(s.scrubberCurveIndex),
            info: tr('가장자리에서 바깥으로 감도가 열리는 방식입니다.'),
            onTap: () async {
              final int? v = await showSettingsChoiceSheet<int>(
                context,
                title: tr('감도 곡선'),
                selected: s.scrubberCurveIndex,
                options: <(int, String)>[
                  (0, tr('지수(권장)')),
                  (1, tr('제곱')),
                  (2, tr('세제곱')),
                ],
              );
              if (v != null) s.setScrubberCurveIndex(v);
            },
          ),
          SettingsQuickToggle(
            icon: Icons.vertical_align_center,
            title: tr('가장자리 구간 무시'),
            value: s.scrubberIgnoreEdgeZone ? tr('켜짐') : tr('꺼짐'),
            on: s.scrubberIgnoreEdgeZone,
            onTap: () => s.setScrubberIgnoreEdgeZone(!s.scrubberIgnoreEdgeZone),
            info: tr('양 끝 고정 구간을 쓰지 않고 화면 전체 폭에 감도 곡선을 폅니다.'),
          ),
        ],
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

  static String _limitText(int columns) =>
      columns == 0 ? tr('제한 없음') : '$columns${tr('열')}${tr(' 이상')}';

  static String _photoLabelLabel(PhotoLabel v) => switch (v) {
    PhotoLabel.none => tr('표시 안 함'),
    PhotoLabel.time => tr('시간'),
    PhotoLabel.name => tr('이름'),
  };

  static String _scrubberCurveLabel(int index) => switch (index) {
    0 => tr('지수(권장)'),
    1 => tr('제곱'),
    _ => tr('세제곱'),
  };

  static double _sensitivitySliderValue(double percent) =>
      ((math.log(percent) / math.ln10 + 2) / 4).clamp(0.0, 1.0);

  static double _sensitivityFromSlider(double value) =>
      math.pow(10, -2 + 4 * value).toDouble();

  static String _sensitivityLabel(double percent) =>
      '${percent.toStringAsFixed(percent < 1 ? 2 : (percent < 10 ? 1 : 0))}%';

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
}
