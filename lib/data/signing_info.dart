/// 앱 서명/패키지 정보(구글 클라우드 콘솔에 넣을 값).
///
/// OAuth 클라이언트(Android 유형)는 **패키지 이름 + 서명 SHA-1**로 앱을 식별한다.
/// 값이 서명과 다르면 로그인이 거부되므로, 앱 안에서 그대로 보여 주고 복사하게 한다.
library;

/// 이 앱의 안드로이드 패키지 이름(applicationId).
const String kAppPackageName = 'com.laf.laf_gallery';

/// 릴리스 서명 키(`android/app/laf-upload.jks`)의 SHA-1.
///
/// GitHub 릴리스 APK처럼 이 키로 서명한 빌드에 해당한다.
const String kReleaseSigningSha1 =
    '6B:EC:AD:32:00:B5:FF:1D:5E:C0:53:95:80:11:5C:67:97:F6:D0:E4';

/// 디버그 키(`~/.android/debug.keystore`)의 SHA-1(디버그 빌드 테스트용).
const String kDebugSigningSha1 =
    '8E:19:C9:42:93:A9:6F:B6:E6:B9:86:CA:D6:35:90:A3:55:46:0A:07';
