import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/archive_cache.dart';
import '../data/photos_repository.dart';
import '../data/settings_store.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static String _themeLabel(ThemeMode m) => switch (m) {
    ThemeMode.system => '시스템 설정 따름',
    ThemeMode.light => '라이트',
    ThemeMode.dark => '다크',
  };

  static String _photoLabelLabel(PhotoLabel v) => switch (v) {
    PhotoLabel.none => '표시 안 함',
    PhotoLabel.time => '시간',
    PhotoLabel.name => '이름',
  };

  static double _sensitivitySliderValue(double percent) =>
      ((math.log(percent) / math.ln10 + 2) / 4).clamp(0.0, 1.0);

  static double _sensitivityFromSlider(double value) =>
      math.pow(10, -2 + 4 * value).toDouble();

  static String _sensitivityLabel(double percent) =>
      '${percent.toStringAsFixed(percent < 1 ? 2 : (percent < 10 ? 1 : 0))}%';

  /// 종류별 라벨 감춤 단계 문구.
  static String _limitText(int columns) =>
      columns == 0 ? '제한 없음' : '$columns열 이상';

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
    'staggered-h' => '엇갈림 가로',
    'staggered-v' => '엇갈림 세로',
    'staggered-b' => '엇갈림 양방',
    _ => '그리드',
  };

  static String _explorerRootLabel(ExplorerRootMode v) => switch (v) {
    ExplorerRootMode.localRoot => '내장 저장소 루트',
    ExplorerRootMode.devicePhotos => '기기 사진 전체',
    ExplorerRootMode.lastView => '마지막에 보던 위치',
  };

  static String _tabLabel(String id) => switch (id) {
    AppTab.home => '홈',
    AppTab.explorer => '탐색기',
    AppTab.history => '히스토리',
    AppTab.favorites => '즐겨찾기',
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
      const _SectionHeader('탭 구성'),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          '갤러리·라이브러리·앨범은 홈에서 엽니다.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      for (int i = 0; i < vis.length; i++)
        ListTile(
          leading: const Icon(Icons.tab),
          title: Text(_tabLabel(vis[i])),
          subtitle: vis[i] == AppTab.home ? const Text('항상 표시') : null,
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
                tooltip: '위로',
                onPressed: i == 0
                    ? null
                    : () =>
                          s.setTabOrder(_swap(s.tabOrder, vis[i], vis[i - 1])),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward, size: 20),
                tooltip: '아래로',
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
        title: const Text('마지막에 보던 탭으로 시작'),
        value: s.startWithLastTab,
        onChanged: s.setStartWithLastTab,
      ),
      ListTile(
        leading: const Icon(Icons.play_arrow_outlined),
        title: const Text('시작 탭'),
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
    return ListenableBuilder(
      listenable: s,
      builder: (BuildContext context, _) => Scaffold(
        appBar: AppBar(title: const Text('설정')),
        body: ListView(
          children: <Widget>[
            const _SectionHeader('화면'),
            ListTile(
              leading: const Icon(Icons.brightness_6_outlined),
              title: const Text('테마'),
              subtitle: Text(_themeLabel(s.themeMode)),
              trailing: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const <ButtonSegment<ThemeMode>>[
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.system,
                    label: Text('자동'),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.light,
                    label: Text('라이트'),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.dark,
                    label: Text('다크'),
                  ),
                ],
                selected: <ThemeMode>{s.themeMode},
                onSelectionChanged: (Set<ThemeMode> v) =>
                    s.setThemeMode(v.first),
              ),
            ),
            ..._tabConfig(context, s),
            const Divider(),
            const _SectionHeader('탐색기(갤러리모드)'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '목록 보기·라벨·스크러버 등 갤러리모드 표시 설정입니다.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('기본 화면'),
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
              title: const Text('폴더·파일 영역 구분'),
              subtitle: const Text('폴더를 먼저 묶고 파일을 따로 보여줍니다'),
              value: s.gallerySplitFolders,
              onChanged: s.setGallerySplitFolders,
            ),
            ListTile(
              leading: const Icon(Icons.view_list_outlined),
              title: const Text('목록 보기'),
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
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem<String>(value: 'grid', child: Text('그리드')),
                  DropdownMenuItem<String>(
                    value: 'staggered-h',
                    child: Text('엇갈림 가로'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'staggered-v',
                    child: Text('엇갈림 세로'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'staggered-b',
                    child: Text('엇갈림 양방'),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: const Text('스크롤 방향'),
              subtitle: const Text('사진 갤러리와 목록에 함께 적용'),
              trailing: DropdownButton<GalleryAxis>(
                value: s.galleryAxis,
                onChanged: (GalleryAxis? v) {
                  if (v != null) s.setGalleryAxis(v);
                },
                items: const <DropdownMenuItem<GalleryAxis>>[
                  DropdownMenuItem<GalleryAxis>(
                    value: GalleryAxis.vertical,
                    child: Text('세로'),
                  ),
                  DropdownMenuItem<GalleryAxis>(
                    value: GalleryAxis.horizontal,
                    child: Text('가로'),
                  ),
                ],
              ),
            ),
            _SliderRow(
              icon: Icons.grid_view_outlined,
              title: '목록 열 개수',
              valueText: '${s.entryColumns}열',
              value: s.entryColumns.toDouble(),
              min: 2,
              max: 8,
              divisions: 6,
              sliderLabel: '${s.entryColumns}열',
              onChanged:
                  (s.entryViewMode == EntryViewMode.detail ||
                      s.entryViewMode == EntryViewMode.compact)
                  ? null
                  : (double v) => s.setEntryColumns(v.round()),
            ),
            ListTile(
              leading: const Icon(Icons.grid_view_outlined),
              title: const Text('갤러리 행/열 개수'),
              subtitle: Text('${s.galleryColumns}개'),
              trailing: DropdownButton<int>(
                value: s.galleryColumns,
                onChanged: (int? v) {
                  if (v != null) s.setGalleryColumns(v);
                },
                items: SettingsStore.galleryColumnOptions
                    .map(
                      (int v) =>
                          DropdownMenuItem<int>(value: v, child: Text('$v열')),
                    )
                    .toList(),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.dashboard_customize_outlined),
              title: const Text('갤러리 배치'),
              trailing: DropdownButton<GalleryLayout>(
                value: s.galleryLayout,
                onChanged: (GalleryLayout? v) {
                  if (v != null) s.setGalleryLayout(v);
                },
                items: const <DropdownMenuItem<GalleryLayout>>[
                  DropdownMenuItem(
                    value: GalleryLayout.grid,
                    child: Text('격자'),
                  ),
                  DropdownMenuItem(
                    value: GalleryLayout.staggered,
                    child: Text('스태거드'),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: Icon(
                s.galleryAxis == GalleryAxis.vertical
                    ? Icons.swap_vert
                    : Icons.swap_horiz,
              ),
              title: const Text('스크롤 방향'),
              trailing: DropdownButton<GalleryAxis>(
                value: s.galleryAxis,
                onChanged: (GalleryAxis? v) {
                  if (v != null) s.setGalleryAxis(v);
                },
                items: const <DropdownMenuItem<GalleryAxis>>[
                  DropdownMenuItem(
                    value: GalleryAxis.vertical,
                    child: Text('세로'),
                  ),
                  DropdownMenuItem(
                    value: GalleryAxis.horizontal,
                    child: Text('가로'),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.sort),
              title: const Text('사진 정렬'),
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
              title: const Text('12·24열에서 사진 탭'),
              trailing: DropdownButton<DenseTapAction>(
                value: s.denseTapAction,
                onChanged: (DenseTapAction? v) {
                  if (v != null) s.setDenseTapAction(v);
                },
                items: const <DropdownMenuItem<DenseTapAction>>[
                  DropdownMenuItem(
                    value: DenseTapAction.zoomIn,
                    child: Text('확대(24열→12열, 12열→7열)'),
                  ),
                  DropdownMenuItem(
                    value: DenseTapAction.openNow,
                    child: Text('바로 열기'),
                  ),
                ],
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.invert_colors_on),
              title: const Text('밝은 배경이면 색 반전'),
              subtitle: const Text('타일이 밝으면 라벨 글자를 어둡게 바꿉니다'),
              value: s.invertLabelOnBright,
              onChanged: s.setInvertLabelOnBright,
            ),
            _SliderRow(
              icon: Icons.folder_outlined,
              title: '폴더 라벨 숨김 열',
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
              title: '책파일 라벨 숨김 열',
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
              title: '지원되는 파일 라벨 숨김 열',
              valueText: _limitText(s.labelMinColumnsSupported),
              value: s.labelMinColumnsSupported.toDouble(),
              min: 0,
              max: 24,
              divisions: 24,
              sliderLabel: _limitText(s.labelMinColumnsSupported),
              hint: '사진·동영상 등 앱에서 바로 열리는 파일입니다.',
              onChanged: (double v) => s.setLabelMinColumnsSupported(v.round()),
            ),
            _SliderRow(
              icon: Icons.insert_drive_file_outlined,
              title: '지원되지 않는 파일 라벨 숨김 열',
              valueText: _limitText(s.labelMinColumnsUnsupported),
              value: s.labelMinColumnsUnsupported.toDouble(),
              min: 0,
              max: 24,
              divisions: 24,
              sliderLabel: _limitText(s.labelMinColumnsUnsupported),
              hint: '연결프로그램으로 넘기는 파일입니다.',
              onChanged: (double v) =>
                  s.setLabelMinColumnsUnsupported(v.round()),
            ),
            ListTile(
              leading: const Icon(Icons.label_outline),
              title: const Text('사진 라벨'),
              subtitle: Text(_photoLabelLabel(s.photoLabel)),
              trailing: DropdownButton<PhotoLabel>(
                value: s.photoLabel,
                onChanged: (PhotoLabel? v) {
                  if (v != null) s.setPhotoLabel(v);
                },
                items: const <DropdownMenuItem<PhotoLabel>>[
                  DropdownMenuItem(
                    value: PhotoLabel.none,
                    child: Text('표시 안 함'),
                  ),
                  DropdownMenuItem(value: PhotoLabel.time, child: Text('시간')),
                  DropdownMenuItem(value: PhotoLabel.name, child: Text('이름')),
                ],
              ),
            ),
            _SliderRow(
              icon: Icons.timer_outlined,
              title: '라벨 사라짐 시간',
              valueText: '${s.photoLabelSeconds}초 (0 = 손 떼면 즉시)',
              value: s.photoLabelSeconds.toDouble(),
              min: 0,
              max: 10,
              divisions: 10,
              sliderLabel: '${s.photoLabelSeconds}초',
              onChanged: (double v) => s.setPhotoLabelSeconds(v.round()),
            ),
            _SliderRow(
              icon: Icons.visibility_outlined,
              title: '사진 갤러리 라벨 표시 시작 열',
              valueText: s.photoLabelMinColumns == 0
                  ? '모든 열'
                  : '${s.photoLabelMinColumns}열 이상',
              value: s.photoLabelMinColumns.toDouble(),
              min: 0,
              max: 24,
              divisions: 24,
              sliderLabel: s.photoLabelMinColumns == 0
                  ? '모든 열'
                  : '${s.photoLabelMinColumns}열 이상',
              hint:
                  '0 = 모든 밀도에서 표시하고, 설정한 열 수 이상부터 표시합니다. 메인갤러리(기기 사진)에만 적용됩니다.',
              onChanged: (double v) => s.setPhotoLabelMinColumns(v.round()),
            ),
            _SliderRow(
              icon: Icons.drag_indicator,
              title: '스크러버 표시 시간',
              valueText: '${s.scrubberHandleSeconds}초',
              value: s.scrubberHandleSeconds.toDouble(),
              min: 0,
              max: 10,
              divisions: 10,
              sliderLabel: '${s.scrubberHandleSeconds}초',
              hint: '0초는 스크롤이 움직이는 동안만 표시하고 멈추면 바로 숨김',
              onChanged: (double v) => s.setScrubberHandleSeconds(v.round()),
            ),
            _SliderRow(
              icon: Icons.width_normal_outlined,
              title: '가장자리 감도 구간',
              valueText: '양 끝 각각 ${s.scrubberEdgeZonePercent}%',
              value: s.scrubberEdgeZonePercent.toDouble(),
              min: 0,
              max: 45,
              divisions: 45,
              sliderLabel: '${s.scrubberEdgeZonePercent}%',
              hint: '세로 스크롤: 왼쪽 최저·오른쪽 최대, 가로 스크롤: 위쪽 최저·아래쪽 최대',
              onChanged: (double v) => s.setScrubberEdgeZonePercent(v.round()),
            ),
            _SliderRow(
              icon: Icons.tune,
              title: '최저 감도',
              valueText: _sensitivityLabel(s.scrubberMinSensitivityPercent),
              value: _sensitivitySliderValue(s.scrubberMinSensitivityPercent),
              min: 0,
              max: 1,
              divisions: null,
              sliderLabel: _sensitivityLabel(s.scrubberMinSensitivityPercent),
              hint: '0.01%~100% 로그 조정, 가운데 구간은 선형 변화',
              onChanged: (double v) =>
                  s.setScrubberMinSensitivityPercent(_sensitivityFromSlider(v)),
            ),
            const Divider(),
            const _SectionHeader('리딩(리더)'),
            SwitchListTile(
              secondary: const Icon(Icons.menu_book_outlined),
              title: const Text('기본 2페이지 보기'),
              subtitle: const Text('새로 여는 만화에 적용'),
              value: s.readerTwoPage,
              onChanged: s.setReaderTwoPage,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.crop_din),
              title: const Text('여백 자르기 기본 켜기'),
              value: s.readerCrop,
              onChanged: s.setReaderCrop,
            ),
            const Divider(),
            const _SectionHeader('미리보기'),
            _SliderRow(
              icon: Icons.preview_outlined,
              // 책은 '다음 장', 폴더는 '양옆 장수'로 쓰인다.
              title: '미리보기 장수',
              valueText: '${s.bookPreviewCount}장',
              value: s.bookPreviewCount.toDouble(),
              min: 1,
              max: 8,
              divisions: 7,
              sliderLabel: '${s.bookPreviewCount}장',
              hint: '책을 누르면 표지 아래에 함께 보여 줄 다음 페이지 수입니다.',
              onChanged: (double v) => s.setBookPreviewCount(v.round()),
            ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.swipe),
              title: const Text('미리보기를 자유롭게 흐르기'),
              subtitle: const Text(
                '켜면 손가락 따라 부드럽게 흐르고, 끄면 항목에 맞춰 붙습니다',
              ),
              value: s.previewStripFlow,
              onChanged: s.setPreviewStripFlow,
            ),
            const Divider(),
            const _SectionHeader('히스토리'),
            SwitchListTile(
              secondary: const Icon(Icons.history),
              title: const Text('그 외 파일도 기록'),
              subtitle: const Text('리딩모드로 연 단일 이미지·영상·텍스트도 기록에 남깁니다'),
              value: s.recordOtherFiles,
              onChanged: s.setRecordOtherFiles,
            ),
            const Divider(),
            const _SectionHeader('캐시'),
            const _CacheTtlRow(),
            const Divider(),
            const _SectionHeader('정보'),
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('LAF Gallery'),
              subtitle: Text(
                '사진·동영상 갤러리 + 만화/PDF 뷰어\n버전 1.4.8 (build 18) · SMB3 암호화 지원',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 설정에서 쓰는 긴 조정바 한 줄(제목·현재값·슬라이더·도움말).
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

  String _label(int days) => days == 0 ? '사용 안 함' : '$days일';

  @override
  Widget build(BuildContext context) {
    final int days = ArchiveCache.instance.ttlDays;
    return ListTile(
      leading: const Icon(Icons.sd_storage_outlined),
      title: const Text('압축파일 캐시 보관'),
      subtitle: const Text('갤러리모드·리딩모드로 연 책파일 페이지를 저장해 둡니다'),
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
