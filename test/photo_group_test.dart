import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/photos_repository.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:photo_manager/photo_manager.dart';

/// [d] 시각을 생성일로 갖는 테스트용 이미지 에셋.
AssetEntity asset(String id, DateTime d, {String? title}) => AssetEntity(
      id: id,
      typeInt: AssetType.image.index,
      width: 100,
      height: 100,
      title: title,
      createDateSecond: d.millisecondsSinceEpoch ~/ 1000,
    );

/// [year]/[month]/[day] 하루에 [count]장의 사진을 만든다.
List<AssetEntity> dayAssets(
  int year,
  int month,
  int day,
  int count, {
  String prefix = '',
}) {
  return <AssetEntity>[
    for (int i = 0; i < count; i++)
      asset('$prefix$year-$month-$day-$i', DateTime(year, month, day, 12, 0, i)),
  ];
}

void main() {
  group('dayLabel', () {
    test('연도를 생략할 수 있다', () {
      final DateTime d = DateTime(2026, 9, 20);
      expect(dayLabel(d), '2026년 9월 20일');
      expect(dayLabel(d, todayYear: 2026), '9월 20일');
      expect(dayLabel(d, todayYear: 2025), '2026년 9월 20일');
    });
  });

  group('dayRangeLabel', () {
    test('같은 달은 뒤쪽 일자만 표기', () {
      expect(
        dayRangeLabel(DateTime(2026, 9, 20), DateTime(2026, 9, 28)),
        '9월 20일~28일',
      );
    });

    test('달이 다르면 양쪽 월/일 표기', () {
      expect(
        dayRangeLabel(DateTime(2026, 9, 28), DateTime(2026, 10, 2)),
        '9월 28일~10월 2일',
      );
    });

    test('해가 바뀌면 양쪽 연도 표기', () {
      expect(
        dayRangeLabel(DateTime(2025, 12, 30), DateTime(2026, 1, 2)),
        '2025년 12월 30일~2026년 1월 2일',
      );
    });

    test('하루면 dayLabel', () {
      expect(
        dayRangeLabel(DateTime(2026, 9, 20), DateTime(2026, 9, 20)),
        '2026년 9월 20일',
      );
    });
  });

  test('4열: 하루 1~2장짜리 여러 날짜가 하나로 합쳐지고 범위 헤더가 나온다', () {
    final List<AssetEntity> assets = <AssetEntity>[
      ...dayAssets(2026, 9, 28, 2),
      ...dayAssets(2026, 9, 27, 2),
      ...dayAssets(2026, 9, 26, 2),
      ...dayAssets(2026, 9, 25, 2),
      ...dayAssets(2026, 9, 24, 2),
      ...dayAssets(2026, 9, 23, 2),
      ...dayAssets(2026, 9, 22, 2),
      ...dayAssets(2026, 9, 21, 2),
    ];

    final List<PhotoDay> groups =
        groupAssets(assets, columns: 4, sort: PhotoSort.createdNewest);

    expect(groups.length, 1);
    expect(groups.first.assets.length, 16);
    expect(groups.first.date, DateTime(2026, 9, 28));
    expect(groups.first.header, '9월 21일~28일');
  });

  test('4열: 사진이 많은 날은 단독 그룹이 된다', () {
    final List<AssetEntity> assets = <AssetEntity>[
      ...dayAssets(2026, 9, 28, 20),
      ...dayAssets(2026, 9, 20, 3),
    ];

    final List<PhotoDay> groups = groupAssets(
      assets,
      columns: 4,
      sort: PhotoSort.createdNewest,
      now: DateTime(2026, 10, 3),
    );

    expect(groups.length, 2);
    expect(groups.first.date, DateTime(2026, 9, 28));
    expect(groups.first.assets.length, 20);
    expect(groups.first.header, '9월 28일');
    expect(groups[1].assets.length, 3);
  });

  test('7열: 월별 헤더로 묶인다', () {
    final List<AssetEntity> assets = <AssetEntity>[
      ...dayAssets(2026, 9, 28, 3),
      ...dayAssets(2026, 9, 3, 2),
      ...dayAssets(2026, 8, 30, 4),
    ];

    final List<PhotoDay> groups =
        groupAssets(assets, columns: 7, sort: PhotoSort.createdNewest);

    expect(groups.length, 2);
    expect(groups.first.header, '2026년 9월');
    expect(groups.first.date, DateTime(2026, 9, 28));
    expect(groups.first.assets.length, 5);
    expect(groups[1].header, '2026년 8월');
    expect(groups[1].date, DateTime(2026, 8, 30));
    expect(groups[1].assets.length, 4);
  });

  test('24열: 연도별 헤더로 묶인다', () {
    final List<AssetEntity> assets = <AssetEntity>[
      ...dayAssets(2026, 9, 28, 3),
      ...dayAssets(2026, 1, 2, 2),
      ...dayAssets(2025, 12, 31, 4),
    ];

    final List<PhotoDay> groups =
        groupAssets(assets, columns: 24, sort: PhotoSort.createdNewest);

    expect(groups.length, 2);
    expect(groups.first.header, '2026년');
    expect(groups.first.date, DateTime(2026, 9, 28));
    expect(groups.first.assets.length, 5);
    expect(groups[1].header, '2025년');
    expect(groups[1].assets.length, 4);
  });

  test('생성일 오래된순이면 그룹 assets도 오래된순으로 정렬된다', () {
    final List<AssetEntity> assets = <AssetEntity>[
      ...dayAssets(2026, 9, 2, 1),
      ...dayAssets(2026, 9, 1, 1),
    ];

    final List<PhotoDay> groups =
        groupAssets(assets, columns: 7, sort: PhotoSort.createdOldest);

    expect(groups.length, 1);
    final DateTime first = galleryDate(groups.first.assets.first, PhotoSort.createdOldest);
    final DateTime last = galleryDate(groups.first.assets.last, PhotoSort.createdOldest);
    expect(first.isBefore(last), isTrue);
  });
}
