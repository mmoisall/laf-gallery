import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/home_cards.dart';
import '../data/settings_store.dart';
import '../widgets/settings_controls.dart';
import '../widgets/shell_insets.dart';

/// 내 홈·탭·갤러리 구성을 직접 만드는 화면.
///
/// 테마/리더/동영상 같은 값 설정은 [DisplaySettingsScreen]으로 옮겼고,
/// 여기서는 "무엇을 어떤 순서로 보여줄지"만 다룬다.
class CustomScreen extends StatefulWidget {
  const CustomScreen({super.key});

  @override
  State<CustomScreen> createState() => _CustomScreenState();
}

enum _Board { home, tabs, gallery }

class _CustomScreenState extends State<CustomScreen> {
  _Board _board = _Board.home;

  @override
  Widget build(BuildContext context) {
    final SettingsStore s = SettingsStore.instance;
    final double strip = ShellInsets.stripOf(context);
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(kToolbarHeight + strip),
        child: Padding(
          padding: EdgeInsets.only(top: strip),
          child: AppBar(title: Text(tr('커스텀'))),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: ListenableBuilder(
            listenable: s,
            builder: (BuildContext context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: <Widget>[
                Text(
                  tr('홈·탭·갤러리를 직접 구성하세요'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                SegmentedButton<_Board>(
                  showSelectedIcon: false,
                  segments: const <ButtonSegment<_Board>>[
                    ButtonSegment<_Board>(value: _Board.home, label: Text('홈')),
                    ButtonSegment<_Board>(value: _Board.tabs, label: Text('탭')),
                    ButtonSegment<_Board>(
                      value: _Board.gallery,
                      label: Text('갤러리'),
                    ),
                  ],
                  selected: <_Board>{_board},
                  onSelectionChanged: (Set<_Board> v) =>
                      setState(() => _board = v.first),
                ),
                const SizedBox(height: 16),
                switch (_board) {
                  _Board.home => _homeBoard(context, s),
                  _Board.tabs => _tabsBoard(context, s),
                  _Board.gallery => _galleryBoard(context, s),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _homeBoard(BuildContext context, SettingsStore s) {
    final List<String> visible = s.visibleHomeCards
        .where((String id) => id != HomeCardId.cache)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _preview(
          context,
          title: tr('홈 미리보기'),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints c) {
              final double width = (c.maxWidth - 8) / 2;
              if (visible.isEmpty) {
                return Text(tr('표시할 카드가 없습니다'));
              }
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final String id in visible)
                    SizedBox(
                      width: width,
                      child: _MiniHomeCard(spec: homeCardSpec(id)!),
                    ),
                ],
              );
            },
          ),
        ),
        Row(
          children: <Widget>[
            Expanded(child: SettingsSectionHeader(tr('홈 카드'))),
            TextButton(onPressed: s.resetHomeLayout, child: Text(tr('초기화'))),
          ],
        ),
        _homeGroup(
          context,
          s,
          title: tr('내 미디어'),
          ids: s.homeCardsIn(HomeCardSection.media),
        ),
        _homeGroup(
          context,
          s,
          title: tr('연결'),
          ids: s.homeCardsIn(HomeCardSection.connect),
        ),
        _homeGroup(
          context,
          s,
          title: tr('기타'),
          ids: s.homeCardsIn(HomeCardSection.utility),
        ),
      ],
    );
  }

  Widget _homeGroup(
    BuildContext context,
    SettingsStore s, {
    required String title,
    required List<String> ids,
  }) {
    if (ids.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SettingsSectionHeader(title),
        SettingsSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              for (int i = 0; i < ids.length; i++)
                _homeCardRow(context, s, ids, i),
            ],
          ),
        ),
      ],
    );
  }

  Widget _homeCardRow(
    BuildContext context,
    SettingsStore s,
    List<String> group,
    int i,
  ) {
    final String id = group[i];
    final HomeCardSpec spec = homeCardSpec(id)!;
    final bool hidden = s.hiddenHomeCards.contains(id);
    return Opacity(
      key: Key('home_card_$id'),
      opacity: hidden ? 0.5 : 1,
      child: ListTile(
        dense: true,
        leading: Icon(spec.icon, color: spec.accent),
        title: Text(tr(spec.label)),
        subtitle: Text(
          tr(spec.subtitle),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _moveButton(
              icon: Icons.arrow_upward,
              enabled: i > 0,
              onTap: () => _swapHome(s, group, i, i - 1),
            ),
            _moveButton(
              icon: Icons.arrow_downward,
              enabled: i < group.length - 1,
              onTap: () => _swapHome(s, group, i, i + 1),
            ),
            Switch(
              value: !hidden,
              onChanged: (bool v) {
                if (!s.setHomeCardHidden(id, !v)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(tr('홈 카드는 최소 한 장을 남겨야 합니다'))),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _swapHome(SettingsStore s, List<String> group, int a, int b) {
    final String idA = group[a];
    final String idB = group[b];
    final List<String> order = <String>[...s.homeOrder];
    final int ia = order.indexOf(idA);
    final int ib = order.indexOf(idB);
    if (ia < 0 || ib < 0) return;
    order[ia] = idB;
    order[ib] = idA;
    s.setHomeOrder(order);
  }

  Widget _tabsBoard(BuildContext context, SettingsStore s) {
    final List<String> tabs = s.visibleTabs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _preview(
          context,
          title: tr('탭 미리보기'),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final String id in tabs)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Chip(
                      avatar: Icon(_tabIcon(id), size: 16),
                      label: Text(_tabLabel(id)),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SettingsSectionHeader(tr('탭 순서·표시')),
        SettingsSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              for (int i = 0; i < s.tabOrder.length; i++)
                _tabRow(context, s, i),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tabRow(BuildContext context, SettingsStore s, int i) {
    final String id = s.tabOrder[i];
    final bool hidden = s.hiddenTabs.contains(id);
    final bool isHome = id == AppTab.home;
    return Opacity(
      key: Key('custom_tab_$id'),
      opacity: hidden ? 0.5 : 1,
      child: ListTile(
        dense: true,
        leading: Icon(_tabIcon(id)),
        title: Text(_tabLabel(id)),
        subtitle: isHome ? Text(tr('항상 표시')) : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _moveButton(
              icon: Icons.arrow_upward,
              enabled: i > 0,
              onTap: () => s.setTabOrder(_swap(s.tabOrder, i, i - 1)),
            ),
            _moveButton(
              icon: Icons.arrow_downward,
              enabled: i < s.tabOrder.length - 1,
              onTap: () => s.setTabOrder(_swap(s.tabOrder, i, i + 1)),
            ),
            Switch(
              value: !hidden,
              onChanged: isHome ? null : (bool v) => s.setTabHidden(id, !v),
            ),
          ],
        ),
      ),
    );
  }

  Widget _galleryBoard(BuildContext context, SettingsStore s) {
    final int previewColumns = s.galleryColumns.clamp(1, 6);
    final bool ratio = s.galleryAspectTiles ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _preview(
          context,
          title: tr('갤러리 미리보기'),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints c) {
              final double width =
                  (c.maxWidth - 6 * (previewColumns - 1)) / previewColumns;
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (int i = 0; i < previewColumns * 2; i++)
                    Container(
                      width: width.clamp(12.0, 120.0),
                      height: ratio ? width * (i.isEven ? 1.25 : 0.8) : width,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer
                            .withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      child: s.galleryContentLabels
                          ? Text(
                              '${i + 1}',
                              style: const TextStyle(fontSize: 10),
                            )
                          : null,
                    ),
                ],
              );
            },
          ),
        ),
        SettingsSectionHeader(tr('갤러리 구성')),
        SettingsSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              ListTile(
                dense: true,
                leading: const Icon(Icons.view_list_outlined),
                title: Text(tr('보기 방식')),
                trailing: DropdownButton<String>(
                  value: _tileViewKey(s),
                  onChanged: (String? v) {
                    if (v == null) return;
                    switch (v) {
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
                      default:
                        s.setTileView(staggered: false);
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
              SettingsSliderRow(
                icon: Icons.grid_view_outlined,
                title: tr('갤러리 열'),
                valueText: '${s.galleryColumns}${tr('열')}',
                value: s.galleryColumns.toDouble(),
                min: 1,
                max: 24,
                divisions: 23,
                sliderLabel: '${s.galleryColumns}${tr('열')}',
                onChanged: (double v) => s.setGalleryColumns(v.round()),
              ),
              ListTile(
                dense: true,
                leading: const Icon(Icons.swap_horiz),
                title: Text(tr('스크롤 방향')),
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
              SwitchListTile(
                dense: true,
                secondary: const Icon(Icons.label_outline),
                title: Text(tr('이름 라벨')),
                value: s.galleryContentLabels,
                onChanged: s.setGalleryContentLabels,
              ),
              ListTile(
                dense: true,
                leading: const Icon(Icons.aspect_ratio),
                title: Text(tr('타일 모양')),
                trailing: DropdownButton<String>(
                  value: s.galleryAspectTiles == null
                      ? 'auto'
                      : (s.galleryAspectTiles! ? 'original' : 'square'),
                  onChanged: (String? v) {
                    if (v == null) return;
                    s.setGalleryAspectTiles(
                      v == 'auto' ? null : v == 'original',
                    );
                  },
                  items: <DropdownMenuItem<String>>[
                    DropdownMenuItem<String>(
                      value: 'auto',
                      child: Text(tr('자동')),
                    ),
                    DropdownMenuItem<String>(
                      value: 'original',
                      child: Text(tr('원본 비율')),
                    ),
                    DropdownMenuItem<String>(
                      value: 'square',
                      child: Text(tr('정사각')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _preview(
    BuildContext context, {
    required String title,
    required Widget child,
  }) {
    return SettingsSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _moveButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return IconButton(
      icon: Icon(icon, size: 18),
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      padding: EdgeInsets.zero,
      onPressed: enabled ? onTap : null,
    );
  }

  static List<String> _swap(List<String> list, int a, int b) {
    final List<String> out = <String>[...list];
    final String t = out[a];
    out[a] = out[b];
    out[b] = t;
    return out;
  }

  static String _tileViewKey(SettingsStore s) {
    if (s.entryViewMode != EntryViewMode.staggered) return 'grid';
    return switch (s.entryStaggerKind) {
      StaggerKind.horizontal => 'staggered-h',
      StaggerKind.both => 'staggered-b',
      StaggerKind.vertical => 'staggered-v',
    };
  }

  static String _tabLabel(String id) => switch (id) {
    AppTab.home => tr('홈'),
    AppTab.explorer => tr('탐색기'),
    AppTab.history => tr('히스토리'),
    AppTab.favorites => tr('즐겨찾기'),
    _ => tr('커스텀'),
  };

  static IconData _tabIcon(String id) => switch (id) {
    AppTab.home => Icons.home_outlined,
    AppTab.explorer => Icons.folder_outlined,
    AppTab.history => Icons.history,
    AppTab.favorites => Icons.star_border,
    _ => Icons.tune,
  };
}

class _MiniHomeCard extends StatelessWidget {
  final HomeCardSpec spec;

  const _MiniHomeCard({required this.spec});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: spec.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Icon(spec.icon, size: 18, color: spec.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              tr(spec.label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
