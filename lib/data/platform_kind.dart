import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// iOS 여부(웹 빌드에서는 false).
///
/// 안드로이드 전용 기능(전체 파일 접근·SAF 폴더·문자열 채널 파일 IO)을
/// iOS에서 부르면 예외가 나므로 여기서 갈라 낸다.
bool get isIOS => !kIsWeb && Platform.isIOS;

/// 안드로이드 여부(웹 빌드에서는 false).
bool get isAndroid => !kIsWeb && Platform.isAndroid;
