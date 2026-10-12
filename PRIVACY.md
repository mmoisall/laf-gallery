# LAF Gallery 개인정보처리방침 / Privacy Policy

시행일: 2026-10-08 · 적용 버전: 1.57.1 이후

## 한국어

LAF Gallery(이하 "앱")는 이용자의 개인정보를 **수집하거나 외부로 전송하지 않습니다.**

### 1. 수집하는 정보
- 없음. 앱은 계정, 이름, 이메일, 위치, 연락처, 광고 식별자 등 어떠한 개인정보도 수집하지 않습니다.
- 앱에는 광고·분석·크래시 수집 SDK가 포함되어 있지 않습니다.

### 2. 기기 안에서만 처리되는 정보
- **파일 접근**: 이용자가 선택하거나 등록한 폴더·파일(사진, 동영상, 압축파일, 문서)만 읽어 화면에 표시합니다. 파일은 기기 안에서만 처리되며 외부로 전송되지 않습니다.
- **네트워크 저장공간(SMB/FTP/WebDAV)**: 이용자가 직접 주소·계정을 등록한 서버에만 접속합니다. 접속 정보와 비밀번호는 기기 안에만 저장되며 개발자를 포함한 제3자에게 전송되지 않습니다.
- **Google Drive**: 이용자가 클라우드 콘솔에서 만든 OAuth 클라이언트 ID/시크릿을 앱에 입력해 **본인 Google 계정**으로 로그인합니다. 클라이언트 ID·시크릿·리프레시 토큰은 기기 안에만 저장되며, Google 서버로는 로그인(인증)과 파일 목록·다운로드 요청만 전송됩니다. 앱은 Google 계정 정보를 별도로 수집·보관하지 않습니다.
- **설정·즐겨찾기·열람 기록**: 기기 저장소(앱 내부 저장소)에만 저장됩니다.

### 3. 제3자 제공
- 없음. 수집하는 정보가 없으므로 제3자에게 제공·판매·공유하지 않습니다.

### 4. 앱이 요청하는 권한과 목적
| 권한 | 목적 |
|---|---|
| 사진·동영상 읽기 (`READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED`, `ACCESS_MEDIA_LOCATION`) | 기기 갤러리 표시 |
| 전체 파일 접근 (`MANAGE_EXTERNAL_STORAGE`) | 이용자가 지정한 폴더의 파일 탐색·이름 변경·삭제 등 파일 관리, 압축파일(만화) 열기 |
| 인터넷 (`INTERNET`, `ACCESS_NETWORK_STATE`) | 이용자가 등록한 SMB/FTP/WebDAV 서버 및 Google Drive 접속 |

권한은 모두 기기 안에서의 기능 수행에만 사용되며, 언제든지 기기 설정에서 철회할 수 있습니다(철회 시 해당 기능이 제한됩니다).

### 5. 보관 및 삭제
- 앱이 만드는 데이터(설정, 즐겨찾기, 최근 기록, 썸네일 캐시)는 기기 안에만 있으며, 앱을 삭제하면 함께 삭제됩니다.
- 서버 접속 정보는 앱 설정에서 직접 삭제할 수 있습니다. Google Drive 연결도 설정의 [연결 해제]로 기기에 저장된 토큰을 지울 수 있습니다(Google 계정의 앱 권한은 myaccount.google.com/permissions에서 해지할 수 있습니다).

### 6. 아동의 개인정보
- 앱은 아동을 포함한 어떤 이용자의 개인정보도 수집하지 않습니다.

### 7. 문의
- 버그·문의: https://github.com/mmoisall/laf-gallery/issues

### 8. 변경 안내
- 본 방침이 변경되면 이 문서의 시행일과 함께 공개합니다.

---

## English

LAF Gallery (the "App") **does not collect or transmit any personal data.**

### 1. Data we collect
- None. No account, name, email, location, contacts, or advertising identifier is collected.
- The App contains no advertising, analytics, or crash-reporting SDKs.

### 2. Data processed only on your device
- **File access**: the App reads only the folders/files you choose or register (photos, videos, archives, documents) and displays them locally. Files never leave your device.
- **Network storage (SMB/FTP/WebDAV)**: the App connects only to servers you configure yourself. Host, credentials, and passwords are stored on your device only and are never sent to the developer or any third party.
- **Google Drive**: you sign in with **your own Google account** using an OAuth client ID/secret you create in the Cloud Console. The client ID, secret, and refresh token are stored on your device only; requests to Google are limited to the sign-in and to listing/downloading the files you open. The App does not collect or keep any Google account information.
- **Settings, favorites, history**: stored only in the App's private storage on your device.

### 3. Sharing with third parties
- None. Because no data is collected, nothing is shared, sold, or disclosed.

### 4. Permissions and purpose
| Permission | Purpose |
|---|---|
| Photos/videos (`READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED`, `ACCESS_MEDIA_LOCATION`) | Show the device gallery |
| All files access (`MANAGE_EXTERNAL_STORAGE`) | Browse, rename, and delete files in folders you choose; open comic archives |
| Network (`INTERNET`, `ACCESS_NETWORK_STATE`) | Connect to SMB/FTP/WebDAV servers you register and to Google Drive |

All permissions are used solely for on-device functionality and can be revoked in system settings at any time.

### 5. Retention and deletion
- All App data (settings, favorites, history, thumbnail cache) lives on your device and is removed when you uninstall the App.
- Server entries can be deleted in the App's settings. Disconnecting Google Drive removes the stored tokens from your device (you can also revoke the App's access at myaccount.google.com/permissions).

### 6. Children's privacy
- The App collects no personal data from anyone, including children.

### 7. Contact
- Issues: https://github.com/mmoisall/laf-gallery/issues

### 8. Changes
- Any change to this policy will be published here with an updated effective date.
