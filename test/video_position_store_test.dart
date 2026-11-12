import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/data/video_position_store.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('VideoPositionStore', () {
    test('경로별로 저장·복원·삭제한다', () async {
      final VideoPositionStore store = VideoPositionStore();
      expect(await store.load('/movies/a.mp4'), isNull);

      await store.save('/movies/a.mp4', const Duration(minutes: 1, seconds: 23));
      await store.save('/movies/b.mp4', const Duration(seconds: 44));

      expect(
        await store.load('/movies/a.mp4'),
        const Duration(minutes: 1, seconds: 23),
      );
      expect(await store.load('/movies/b.mp4'), const Duration(seconds: 44));

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('videoPos:/movies/a.mp4'), 83000);

      await store.clear('/movies/a.mp4');
      expect(await store.load('/movies/a.mp4'), isNull);
      expect(await store.load('/movies/b.mp4'), isNotNull);
    });

    test('0 이하 위치와 빈 경로는 저장하지 않는다', () async {
      final VideoPositionStore store = VideoPositionStore();
      await store.save('', const Duration(seconds: 30));
      await store.save('/movies/a.mp4', Duration.zero);
      await store.save('/movies/a.mp4', const Duration(seconds: -3));
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('videoPos:'), isNull);
      expect(prefs.getInt('videoPos:/movies/a.mp4'), isNull);
    });

    test('이어보기는 5초~95% 구간만 복원한다', () {
      const Duration length = Duration(minutes: 10);
      expect(
        VideoPositionStore.resumePosition(const Duration(seconds: 4), length),
        isNull,
      );
      expect(
        VideoPositionStore.resumePosition(const Duration(seconds: 5), length),
        const Duration(seconds: 5),
      );
      // 95%(570초) 이상은 처음부터.
      expect(
        VideoPositionStore.resumePosition(const Duration(seconds: 569), length),
        const Duration(seconds: 569),
      );
      expect(
        VideoPositionStore.resumePosition(const Duration(seconds: 570), length),
        isNull,
      );
      expect(
        VideoPositionStore.resumePosition(const Duration(seconds: 600), length),
        isNull,
      );
      expect(VideoPositionStore.resumePosition(null, length), isNull);
      expect(
        VideoPositionStore.resumePosition(
          const Duration(seconds: 30),
          Duration.zero,
        ),
        isNull,
      );
    });
  });

  group('동영상 설정', () {
    test('기본값과 클램프/스냅', () async {
      await SettingsStore.init();
      final SettingsStore s = SettingsStore.instance;
      expect(s.videoSeekSeconds, 10);
      expect(s.videoDefaultSpeed, 1.0);
      expect(s.videoAutoHideSeconds, 3);
      expect(s.videoHold2x, isTrue);
      expect(s.videoResume, isTrue);
      expect(s.videoAutoplayNext, isFalse);
      expect(s.videoLoop, isFalse);
      expect(s.videoMuted, isFalse);
      expect(s.videoFill, isFalse);

      expect(SettingsStore.snapVideoSeek(7), 5);
      expect(SettingsStore.snapVideoSeek(24), 30);
      expect(SettingsStore.snapVideoSeek(10), 10);
      expect(SettingsStore.clampVideoSpeed(99), 2.0);
      expect(SettingsStore.clampVideoSpeed(0), 1.0);
      expect(SettingsStore.clampVideoSpeed(double.nan), 1.0);
    });

    test('바꾼 값이 prefs에 저장되고 다시 읽힌다', () async {
      await SettingsStore.init();
      final SettingsStore s = SettingsStore.instance;
      s.setVideoSeekSeconds(30);
      s.setVideoDefaultSpeed(1.5);
      s.setVideoAutoHideSeconds(0);
      s.setVideoHold2x(false);
      s.setVideoResume(false);
      s.setVideoAutoplayNext(true);
      s.setVideoLoop(true);
      s.setVideoMuted(true);
      s.setVideoFill(true);

      // 저장은 비동기로 끝난다.
      await Future<void>.delayed(Duration.zero);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('videoSeekSeconds'), 30);
      expect(prefs.getDouble('videoDefaultSpeed'), 1.5);
      expect(prefs.getInt('videoAutoHideSeconds'), 0);
      expect(prefs.getBool('videoHold2x'), isFalse);
      expect(prefs.getBool('videoResume'), isFalse);
      expect(prefs.getBool('videoAutoplayNext'), isTrue);
      expect(prefs.getBool('videoLoop'), isTrue);
      expect(prefs.getBool('videoMuted'), isTrue);
      expect(prefs.getBool('videoFill'), isTrue);

      await SettingsStore.init();
      final SettingsStore restored = SettingsStore.instance;
      expect(restored.videoSeekSeconds, 30);
      expect(restored.videoDefaultSpeed, 1.5);
      expect(restored.videoAutoHideSeconds, 0);
      expect(restored.videoHold2x, isFalse);
      expect(restored.videoResume, isFalse);
      expect(restored.videoAutoplayNext, isTrue);
      expect(restored.videoLoop, isTrue);
      expect(restored.videoMuted, isTrue);
      expect(restored.videoFill, isTrue);
    });
  });

  group('자동 다음 재생', () {
    test('설정이 켜져 있고 다음 영상이 있을 때만 넘어간다', () {
      expect(
        nextVideoIndex(index: 0, count: 3, autoplayNext: true, loop: false),
        1,
      );
      expect(
        nextVideoIndex(index: 2, count: 3, autoplayNext: true, loop: false),
        isNull,
      );
      expect(
        nextVideoIndex(index: 0, count: 3, autoplayNext: false, loop: false),
        isNull,
      );
      // 한 영상 반복이 우선이면 자동 다음 재생을 하지 않는다.
      expect(
        nextVideoIndex(index: 0, count: 3, autoplayNext: true, loop: true),
        isNull,
      );
      expect(
        nextVideoIndex(index: 0, count: 0, autoplayNext: true, loop: false),
        isNull,
      );
    });
  });
}
