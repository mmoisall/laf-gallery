import 'package:photo_manager/photo_manager.dart';

import 'app_text.dart';
import 'archive_utils.dart';
import 'settings_store.dart';

class PhotoDay {
  final DateTime date;
  final List<AssetEntity> assets;

  /// 화면에 표시할 그룹 헤더(예: '9월 20일~28일', '2026년 9월', '2026년').
  final String header;

  const PhotoDay(this.date, this.assets, {String? header})
      : header = header ?? '';
}

/// Merged, de-duplicated paging cursor over one or more albums.
///
/// [processed] counts raw items scanned (progress numerator) while the emitted
/// chunks contain unique assets, so a photo that lives in several albums is
/// reported once.
class PhotoCursor {
  PhotoCursor(
    this._paths, {
    required this.total,
    this.pageSize = 200,
  });

  final List<AssetPathEntity> _paths;
  final int pageSize;

  /// Sum of the album counts; may exceed the number of unique assets.
  final int total;

  final Set<String> _seen = <String>{};

  int _pathIndex = 0;
  int _page = 0;
  int _done = 0;

  bool _finished = false;

  /// Raw items scanned so far.
  int get processed => _done;

  bool get done => _finished || _paths.isEmpty;

  /// Next chunk of unique assets. An empty list means the cursor is exhausted.
  Future<List<AssetEntity>> next() async {
    if (_finished) return <AssetEntity>[];
    final Set<String> seen = _seen;
    final List<AssetEntity> out = <AssetEntity>[];
    while (out.length < pageSize && _pathIndex < _paths.length) {
      final AssetPathEntity path = _paths[_pathIndex];
      final List<AssetEntity> chunk =
          await path.getAssetListPaged(page: _page, size: pageSize);
      _done += chunk.length;
      _page += 1;
      if (chunk.length < pageSize) {
        _pathIndex += 1;
        _page = 0;
      }
      for (final AssetEntity a in chunk) {
        if (seen.add(a.id)) out.add(a);
      }
    }
    if (_pathIndex >= _paths.length) _finished = true;
    return out;
  }
}

/// The date used to group/sort/display an asset for the current [PhotoSort].
DateTime galleryDate(AssetEntity a, PhotoSort sort) {
  switch (sort) {
    case PhotoSort.modifiedNewest:
    case PhotoSort.modifiedOldest:
      final DateTime m = a.modifiedDateTime;
      return m.millisecondsSinceEpoch > 0 ? m : a.createDateTime;
    default:
      return a.createDateTime;
  }
}

class PhotosRepository {
  List<AssetPathEntity> _paths = <AssetPathEntity>[];
  AssetPathEntity? _recent;

  List<AssetPathEntity> get albums => _paths;
  AssetPathEntity? get recent => _recent;

  Future<PermissionState> requestPermission() =>
      PhotoManager.requestPermissionExtend();

  Future<void> loadPaths() async {
    final PhotoSort sort = SettingsStore.instance.photoSort;
    final bool byModified = sort == PhotoSort.modifiedNewest ||
        sort == PhotoSort.modifiedOldest;
    final bool asc =
        sort == PhotoSort.createdOldest || sort == PhotoSort.modifiedOldest;
    final FilterOptionGroup filter = FilterOptionGroup(
      orders: <OrderOption>[
        OrderOption(
          type: byModified
              ? OrderOptionType.updateDate
              : OrderOptionType.createDate,
          asc: asc,
        ),
      ],
    );
    _paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      onlyAll: false,
      filterOption: filter,
    );
    if (_paths.isNotEmpty) {
      _recent = _paths.firstWhere(
        (AssetPathEntity p) => p.isAll,
        orElse: () => _paths.first,
      );
    }
  }

  /// Albums matching [albumIds]; an empty selection resolves to the "all"
  /// (recent) path so the gallery can fall back to the whole library.
  List<AssetPathEntity> pathsFor(List<String> albumIds) {
    if (albumIds.isEmpty) {
      final AssetPathEntity? all = _recent;
      return all == null ? <AssetPathEntity>[] : <AssetPathEntity>[all];
    }
    final Set<String> ids = albumIds.toSet();
    return _paths.where((AssetPathEntity p) => ids.contains(p.id)).toList();
  }

  /// Cursor over the selected albums (empty [albumIds] = every photo).
  Future<PhotoCursor> openCursor(List<String> albumIds, {int pageSize = 200}) async {
    final List<AssetPathEntity> paths = pathsFor(albumIds);
    int total = 0;
    for (final AssetPathEntity p in paths) {
      total += await p.assetCountAsync;
    }
    return PhotoCursor(paths, total: total, pageSize: pageSize);
  }

  /// Loads a single album completely, reporting `(scanned, total)` after every
  /// page so the caller can show progress.
  Future<List<AssetEntity>> loadAlbumAssets(
    String albumId, {
    int pageSize = 200,
    void Function(int done, int total)? onProgress,
  }) async {
    final PhotoCursor cursor = await openCursor(
      <String>[albumId],
      pageSize: pageSize,
    );
    onProgress?.call(0, cursor.total);
    final List<AssetEntity> out = <AssetEntity>[];
    while (!cursor.done) {
      out.addAll(await cursor.next());
      onProgress?.call(cursor.processed, cursor.total);
    }
    return out;
  }

  Future<AssetEntity?> coverOf(AssetPathEntity path) async {
    final List<AssetEntity> list =
        await path.getAssetListRange(start: 0, end: 1);
    return list.isEmpty ? null : list.first;
  }

  Future<void> presentLimited() async {
    await PhotoManager.presentLimited();
  }
}

List<PhotoDay> groupByDay(
  List<AssetEntity> assets, {
  PhotoSort sort = PhotoSort.createdNewest,
}) {
  final Map<String, List<AssetEntity>> map = <String, List<AssetEntity>>{};
  for (final AssetEntity a in assets) {
    final DateTime d = galleryDate(a, sort);
    final String key = '${d.year}-${d.month}-${d.day}';
    map.putIfAbsent(key, () => <AssetEntity>[]).add(a);
  }
  final List<PhotoDay> days = map.entries.map((MapEntry<String, List<AssetEntity>> e) {
    final List<int> p = e.key.split('-').map(int.parse).toList();
    return PhotoDay(DateTime(p[0], p[1], p[2]), e.value);
  }).toList();
  days.sort((PhotoDay a, PhotoDay b) => b.date.compareTo(a.date));

  for (final PhotoDay day in days) {
    sortAssets(day.assets, sort);
  }
  return days;
}

/// 사진 목록을 [sort] 규칙으로 정렬한다(이름순이면 자연 정렬, 그 외 날짜 기준).
void sortAssets(List<AssetEntity> assets, PhotoSort sort) {
  if (sort == PhotoSort.nameAsc) {
    assets.sort((AssetEntity a, AssetEntity b) =>
        naturalCompare(a.title ?? a.id, b.title ?? b.id));
    return;
  }
  final bool asc =
      sort == PhotoSort.createdOldest || sort == PhotoSort.modifiedOldest;
  assets.sort((AssetEntity a, AssetEntity b) {
    final int c = galleryDate(a, sort).compareTo(galleryDate(b, sort));
    return asc ? c : -c;
  });
}

/// 같은 연도면 '9월 20일', 다른 연도면 '2025년 12월 31일'.
///
/// [todayYear]가 주어지면 그 해와 같을 때 연도를 생략한다.
String dayLabel(DateTime d, {int? todayYear}) {
  if (todayYear != null && d.year == todayYear) {
    return tr('{m}월 {d}일')
        .replaceAll('{m}', '${d.month}')
        .replaceAll('{d}', '${d.day}');
  }
  return tr('{y}년 {m}월 {d}일')
      .replaceAll('{y}', '${d.year}')
      .replaceAll('{m}', '${d.month}')
      .replaceAll('{d}', '${d.day}');
}

/// 두 날짜를 오래된 순으로 나열한 범위 라벨.
///
/// 같은 연도면 '9월 20일~28일', 달이 다르면 '9월 28일~10월 2일', 해가 바뀌면
/// '2025년 12월 30일~2026년 1월 2일'. 하루면 [dayLabel]을 쓴다.
String dayRangeLabel(DateTime from, DateTime to) {
  DateTime a = from;
  DateTime b = to;
  if (a.isAfter(b)) {
    final DateTime t = a;
    a = b;
    b = t;
  }
  if (a.year == b.year && a.month == b.month && a.day == b.day) {
    return dayLabel(a);
  }
  if (a.year == b.year) {
    if (a.month == b.month) {
      return tr('{m}월 {d1}일~{d2}일')
          .replaceAll('{m}', '${a.month}')
          .replaceAll('{d1}', '${a.day}')
          .replaceAll('{d2}', '${b.day}');
    }
    return tr('{m1}월 {d1}일~{m2}월 {d2}일')
        .replaceAll('{m1}', '${a.month}')
        .replaceAll('{d1}', '${a.day}')
        .replaceAll('{m2}', '${b.month}')
        .replaceAll('{d2}', '${b.day}');
  }
  return tr('{y1}년 {m1}월 {d1}일~{y2}년 {m2}월 {d2}일')
      .replaceAll('{y1}', '${a.year}')
      .replaceAll('{m1}', '${a.month}')
      .replaceAll('{d1}', '${a.day}')
      .replaceAll('{y2}', '${b.year}')
      .replaceAll('{m2}', '${b.month}')
      .replaceAll('{d2}', '${b.day}');
}

/// 열 수에 따른 그룹핑.
/// - columns <= 6: 날짜별로 묶고, 사진 수가 적은 날짜는 이웃과 합쳐 범위 헤더를 쓴다.
/// - 7 <= columns < 24: 월별 그룹('2026년 9월')
/// - columns >= 24: 연도별 그룹('2026년')
List<PhotoDay> groupAssets(
  List<AssetEntity> assets, {
  required int columns,
  required PhotoSort sort,
  DateTime? now,
}) {
  // 먼저 일별 묶음/정렬을 만든다(날짜 내림차순, 각 날짜 assets는 sort 규칙).
  final List<PhotoDay> days = groupByDay(assets, sort: sort);
  if (columns >= 24) return _groupByYear(days, sort);
  if (columns >= 7) return _groupByMonth(days, sort);
  return _mergeDays(days, sort, columns, now);
}

/// 사진 수가 적은 날짜를 이웃과 합쳐 임계값 단위의 그룹으로 만든다.
List<PhotoDay> _mergeDays(
  List<PhotoDay> days,
  PhotoSort sort,
  int columns,
  DateTime? now,
) {
  final int threshold = columns * 4;
  final List<PhotoDay> out = <PhotoDay>[];
  final List<PhotoDay> bucket = <PhotoDay>[];
  int count = 0;

  void flush() {
    if (bucket.isEmpty) return;
    final DateTime newest = bucket.first.date;
    final DateTime oldest = bucket.last.date;
    final List<AssetEntity> merged = <AssetEntity>[];
    for (final PhotoDay d in bucket) {
      merged.addAll(d.assets);
    }
    sortAssets(merged, sort);
    final String header = bucket.length == 1
        ? dayLabel(newest, todayYear: now?.year)
        : dayRangeLabel(newest, oldest);
    out.add(PhotoDay(newest, merged, header: header));
    bucket.clear();
    count = 0;
  }

  for (final PhotoDay d in days) {
    bucket.add(d);
    count += d.assets.length;
    if (count >= threshold) flush();
  }
  flush();
  return out;
}

/// 월 키('y-m')로 묶는다.
List<PhotoDay> _groupByMonth(List<PhotoDay> days, PhotoSort sort) {
  final List<PhotoDay> out = <PhotoDay>[];
  int i = 0;
  while (i < days.length) {
    final DateTime first = days[i].date;
    final List<AssetEntity> buf = <AssetEntity>[];
    while (i < days.length &&
        days[i].date.year == first.year &&
        days[i].date.month == first.month) {
      buf.addAll(days[i].assets);
      i += 1;
    }
    sortAssets(buf, sort);
    out.add(PhotoDay(
      first,
      buf,
      header: tr('{y}년 {m}월')
          .replaceAll('{y}', '${first.year}')
          .replaceAll('{m}', '${first.month}'),
    ));
  }
  return out;
}

/// 연 키('y')로 묶는다.
List<PhotoDay> _groupByYear(List<PhotoDay> days, PhotoSort sort) {
  final List<PhotoDay> out = <PhotoDay>[];
  int i = 0;
  while (i < days.length) {
    final DateTime first = days[i].date;
    final List<AssetEntity> buf = <AssetEntity>[];
    while (i < days.length && days[i].date.year == first.year) {
      buf.addAll(days[i].assets);
      i += 1;
    }
    sortAssets(buf, sort);
    out.add(PhotoDay(first, buf,
        header: tr('{y}년').replaceAll('{y}', '${first.year}')));
  }
  return out;
}

String photoSortLabel(PhotoSort s) => switch (s) {
      PhotoSort.createdNewest => tr('생성일 최신순'),
      PhotoSort.createdOldest => tr('생성일 오래된순'),
      PhotoSort.modifiedNewest => tr('수정일 최신순'),
      PhotoSort.modifiedOldest => tr('수정일 오래된순'),
      PhotoSort.nameAsc => tr('이름순'),
    };

String photoDateHeader(DateTime d) {
  const List<String> w = <String>['월', '화', '수', '목', '금', '토', '일'];
  final String date = tr('{y}년 {m}월 {d}일')
      .replaceAll('{y}', '${d.year}')
      .replaceAll('{m}', '${d.month}')
      .replaceAll('{d}', '${d.day}');
  return '$date${tr(' ${w[d.weekday - 1]}')}';
}

String photoTime(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.hour)}:${two(d.minute)}';
}

/// 사진 라벨용 전체 시각 표기(yyyy-MM-dd HH:mm:ss).
String photoStamp(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}

/// 타일 폭이 좁으면 큰 단위부터 잘라내고 작은 시간 단위를 남긴다.
String compactStamp(DateTime d, double width) {
  String two(int v) => v.toString().padLeft(2, '0');
  final String md = '${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  final String hms = '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  final String ms = '${two(d.minute)}:${two(d.second)}';
  if (width >= 148) return photoStamp(d);
  if (width >= 104) return md;
  if (width >= 60) return hms;
  return ms;
}

String formatDuration(int seconds) {
  final int m = seconds ~/ 60;
  final int s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
