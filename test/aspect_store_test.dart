import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/aspect_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AspectStore.init();
  });

  test('비율을 기억하고, 다시 초기화해도 남아 있다', () async {
    AspectStore.instance.put('/a/b.png', 1.5);
    expect(AspectStore.instance.get('/a/b.png'), closeTo(1.5, 0.001));

    await AspectStore.instance.flush();
    await AspectStore.init(); // 앱을 다시 켠 상황
    expect(
      AspectStore.instance.get('/a/b.png'),
      closeTo(1.5, 0.001),
      reason: '저장된 비율은 다음 실행에서도 바로 써야 한다',
    );
  });

  test('비정상 값(0, 음수, 무한)은 저장하지 않는다', () {
    AspectStore.instance.put('a', 0);
    AspectStore.instance.put('b', -1);
    AspectStore.instance.put('c', double.infinity);
    AspectStore.instance.put('', 1);
    expect(AspectStore.instance.get('a'), isNull);
    expect(AspectStore.instance.get('b'), isNull);
    expect(AspectStore.instance.get('c'), isNull);
    expect(AspectStore.instance.get(''), isNull);
  });

}
