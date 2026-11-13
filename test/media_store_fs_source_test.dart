import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/media_store_fs_source.dart';

void main() {
  test('MediaStore 소스는 읽기 전용이고 원본 경로를 그대로 돌려준다', () async {
    final MediaStoreFsSource src = MediaStoreFsSource();
    const String path = '/storage/emulated/0/DCIM/Camera/photo.jpg';

    expect(src.canMutate, isFalse);
    expect(await src.readToCache(path, 'photo.jpg'), path);
    expect(() => src.delete(path, false), throwsUnsupportedError);
    expect(
      () => src.rename(path, false, 'renamed.jpg'),
      throwsUnsupportedError,
    );
  });
}
