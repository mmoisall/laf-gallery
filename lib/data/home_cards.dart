import 'package:flutter/material.dart';

/// 홈 대시보드 카드의 안정적인 식별자.
///
/// 저장값에는 이 문자열만 남긴다. 화면에 보이는 이름/아이콘은 바뀌어도
/// 기존 사용자의 구성이 깨지지 않는다.
abstract final class HomeCardId {
  static const String mainGallery = 'mainGallery';
  static const String mediaExplorer = 'mediaExplorer';
  static const String albums = 'albums';
  static const String library = 'library';
  static const String local = 'local';
  static const String network = 'network';
  static const String usb = 'usb';
  static const String cloud = 'cloud';
  static const String cache = 'cache';

  static const List<String> media = <String>[
    mainGallery,
    mediaExplorer,
    albums,
    library,
  ];
  static const List<String> connect = <String>[local, network, usb, cloud];
  static const List<String> utility = <String>[cache];

  static const List<String> all = <String>[...media, ...connect, ...utility];
}

enum HomeCardSection { media, connect, utility }

/// 홈 카드의 표시 메타데이터. 실제 동작(onTap)은 HomeScreen이 붙인다.
@immutable
class HomeCardSpec {
  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final HomeCardSection section;

  const HomeCardSpec({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.section,
  });
}

const List<HomeCardSpec> kHomeCardSpecs = <HomeCardSpec>[
  HomeCardSpec(
    id: HomeCardId.mainGallery,
    label: '메인갤러리',
    subtitle: '기기 사진 전체',
    icon: Icons.photo_library_outlined,
    accent: Color(0xFF5B8DEF),
    section: HomeCardSection.media,
  ),
  HomeCardSpec(
    id: HomeCardId.mediaExplorer,
    label: '미디어 탐색기',
    subtitle: '탐색기에서 미디어만',
    icon: Icons.perm_media_outlined,
    accent: Color(0xFF2DB7A3),
    section: HomeCardSection.media,
  ),
  HomeCardSpec(
    id: HomeCardId.albums,
    label: '앨범',
    subtitle: '등록한 사진 폴더',
    icon: Icons.photo_album_outlined,
    accent: Color(0xFFB06CFF),
    section: HomeCardSection.media,
  ),
  HomeCardSpec(
    id: HomeCardId.library,
    label: '라이브러리',
    subtitle: 'zip · 7z · cbz 폴더',
    icon: Icons.folder_zip,
    accent: Color(0xFFF2A93B),
    section: HomeCardSection.media,
  ),
  HomeCardSpec(
    id: HomeCardId.local,
    label: '로컬',
    subtitle: '내장 · 외부 저장소',
    icon: Icons.folder_outlined,
    accent: Color(0xFF57C785),
    section: HomeCardSection.connect,
  ),
  HomeCardSpec(
    id: HomeCardId.network,
    label: '네트워크',
    subtitle: 'SMB · FTP · WebDAV',
    icon: Icons.dns_outlined,
    accent: Color(0xFF58A6FF),
    section: HomeCardSection.connect,
  ),
  HomeCardSpec(
    id: HomeCardId.usb,
    label: 'USB',
    subtitle: 'OTG · 외부 저장소',
    icon: Icons.usb,
    accent: Color(0xFFF07A45),
    section: HomeCardSection.connect,
  ),
  HomeCardSpec(
    id: HomeCardId.cloud,
    label: '클라우드',
    subtitle: '드라이브 · Nextcloud 등',
    icon: Icons.cloud_outlined,
    accent: Color(0xFF9B8CFF),
    section: HomeCardSection.connect,
  ),
  HomeCardSpec(
    id: HomeCardId.cache,
    label: '캐시',
    subtitle: '아카이브 · 썸네일',
    icon: Icons.storage_outlined,
    accent: Color(0xFF31B8A6),
    section: HomeCardSection.utility,
  ),
];

HomeCardSpec? homeCardSpec(String id) {
  for (final HomeCardSpec spec in kHomeCardSpecs) {
    if (spec.id == id) return spec;
  }
  return null;
}

/// 저장된 홈 카드 순서를 정규화한다.
///
/// 알 수 없는 ID는 버리고, 빠진 카드는 기본 순서 뒤에 붙인다.
List<String> normalizeHomeOrder(Iterable<String> order) {
  final List<String> out = <String>[];
  for (final String id in order) {
    if (HomeCardId.all.contains(id) && !out.contains(id)) out.add(id);
  }
  for (final String id in HomeCardId.all) {
    if (!out.contains(id)) out.add(id);
  }
  return out;
}
