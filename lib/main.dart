import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app.dart';
import 'data/albums_store.dart';
import 'data/archive_cache.dart';
import 'data/cover_cache.dart';
import 'data/custom_tab_store.dart';
import 'data/favorites_store.dart';
import 'data/folder_prefs_store.dart';
import 'data/aspect_store.dart';
import 'data/history_store.dart';
import 'data/thumb_disk_cache.dart';
import 'data/library_store.dart';
import 'data/network_store.dart';
import 'data/reading_settings.dart';
import 'data/settings_store.dart';
import 'data/share_intent.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  await LibraryStore.init();
  await SettingsStore.init();
  // 앨범(사진) / 라이브러리(책 폴더) 등록 목록·숨김 상태.
  await AlbumsStore.init(CollectionKind.photo);
  await AlbumsStore.init(CollectionKind.book);
  await NetworkStore.init();
  await HistoryStore.init();
  await ThumbDiskCache.init();
  ThumbDiskCache.instance.applyLimitFromSettings(
    SettingsStore.instance.thumbCacheMb,
  );
  await AspectStore.init();
  await FavoritesStore.init();
  await CustomTabStore.init();
  // 리딩모드 설정/프리셋(전역·콘텐츠별)을 읽어 둔다. 이걸 빼먹으면
  // 저장은 메모리에만 남고 앱을 다시 켰을 때 사라진다.
  await ReadingSettingsStore.init();
  // 폴더별 정렬·보기 방식 기억(전역 기본 정렬 포함).
  await FolderPrefsStore.init();
  // 썸네일·압축파일 캐시(설정한 기간만큼 보관).
  try {
    final Directory support = await getApplicationSupportDirectory();
    await CoverCache.init(Directory('${support.path}/covers'));
    await ArchiveCache.init(Directory('${support.path}/pages'));
  } catch (_) {
    // 저장소를 못 쓰는 환경에서는 캐시 없이 동작한다.
  }
  runApp(const LafGalleryApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    ShareIntentHandler.setup();
  });
}
