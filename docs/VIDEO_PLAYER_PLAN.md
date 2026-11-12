# LAF Gallery — 동영상 플레이어 확장 계획 (YouTube Vanced 참고)

작성: 2026-11-07  
범위: `lib/screens/reading_mode_screen.dart`, `lib/data/file_kinds.dart`, `lib/data/settings_store.dart`, `lib/screens/custom_screen.dart`

## 1. 이미 반영된 것

- 확장자 인식 확대: MP4/M4V/MKV/WebM/AVI/MOV/QT/3GP/3G2/TS/M2TS/MTS/M2T/FLV/F4V/WMV/ASF/MPG/MPEG/MPE/M1V/M2V/MPV/VOB/OGV/OGG/RM/RMVB/DIVX/MXF/DV/AMV/WTV
- 플레이어 컨트롤: 재생/일시정지, ±10초, 탐색 슬라이더, 현재/총 시간, 배속(0.5~2.0x), 반복, 음소거, 화면 맞춤/채우기, 버퍼 표시
- 제스처: 더블탭 좌/우 10초 이동, 길게 눌러 2배속, 영상 탭으로 컨트롤 표시/자동 숨김(3초)
- `video_player` 기반. 컨테이너 인식과 실제 코덱 지원은 별개다(기기 코덱에 따라 재생 실패 가능).

## 2. Vanced에서 참고할 기능

### 재생/제스처
- 더블탭 seek 시간 선택(5/10/30초)
- 길게 누르기 배속(2x/3x) 및 햅틱
- 세로 스와이프: 왼쪽 밝기 / 오른쪽 볼륨
- 가로 스와이프 seek(미리보기 썸네일 포함)
- 컨트롤 자동 숨김 시간(1/3/5초/끔)
- 잠금(터치 오작동 방지)
- 화면 회전/강제 가로/세로
- PiP/백그라운드 재생(Android native)
- 화면 꺼짐 방지

### 재생 목록/이어보기
- 마지막 재생 위치 기억(영상별)
- 다음 영상 자동 재생
- 반복 없음/한 개/전체
- 셔플
- 재생 대기열(현재 폴더의 영상)
- 이어서 보기/처음부터

### 유틸리티
- 다른 앱으로 열기, 공유
- 파일 정보(해상도·길이·컨테이너·경로)
- 경로 복사, 이름 변경, 삭제(확인)
- 자막/오디오 트랙 선택(코덱/컨테이너 지원 시)
- 재생 속도 사용자 프리셋
- 잠자기 타이머(15/30/60분, 재생 종료 시)
- 캡처/프레임 저장(정지 화면)

### 커스텀
Custom 탭에 **동영상** 섹션 추가:
- 기본 배속, 더블탭 seek 초, 길게 누르기 배속
- 컨트롤 자동 숨김, 버튼 표시/순서
- 기본 화면 맞춤/채우기
- 이어보기/자동 다음/반복 기본값
- 밝기·볼륨 제스처 on/off
- PiP/백그라운드 재생 on/off
- 잠자기 타이머 기본값

## 3. 데이터 모델

`SettingsStore`에 추가(기존 키 유지):
```dart
int videoSeekSeconds = 10;          // 5/10/30
double videoDefaultSpeed = 1.0;     // 0.5~2.0
int videoAutoHideSeconds = 3;       // 0(끔)~10
bool videoHold2x = true;
bool videoResume = true;
bool videoAutoplayNext = false;
bool videoLoop = false;             // 한 영상 반복(자동 다음보다 우선)
bool videoMuted = false;
bool videoFill = false;
bool videoBrightnessGesture = true; // P2(미구현)
bool videoVolumeGesture = true;     // P2(미구현)
bool videoBackgroundPlay = false;   // P2(미구현)
```

`VideoPositionStore`(SharedPreferences):
- key `videoPos:<path>` → milliseconds
- 저장: pause, dispose, 영상 전환, 5초 간격
- 복원: initialize 후 5초~95% 구간이면 `seekTo`

## 4. 구현 단계

### P0 — 이미 완료
- 컨트롤/배속/반복/음소거/±10/화면 맞춤/확장자
- 더블탭·길게 누르기·자동 숨김

### P1 — 구현 완료(2026-11-08)
- 마지막 위치 기억 + 이어보기(`VideoPositionStore`)
- 다음 영상 자동 재생(한 영상 반복이 켜져 있으면 동작하지 않음)
- 잠자기 타이머(끔/15/30/60분, 만료 시 일시정지)
- 공유/다른 앱/정보/경로 복사 메뉴
- 화면 꺼짐 방지: 미포함(플러그인 추가 필요, 요청 범위 밖)

### P2 — 제스처/커스텀
- 밝기/볼륨 세로 스와이프(플러그인 필요)
- 가로 스와이프 seek 미리보기
- Custom 탭 동영상 섹션
- 버튼 순서/표시 편집
- PiP/백그라운드(Android native)

## 5. 검증

- `flutter test` 전체, `flutter analyze` 변경 파일 0
- 실제 영상: MP4(H.264), MKV, WebM, AVI, MOV, TS
- 309×549~1280×800, 가로/세로, 다크/라이트
- 컨트롤 overflow, 자동 숨김 후 탭 복귀, 더블탭/롱프레스 오작동
- 회전/백그라운드/이어보기 저장 복원
- 코덱 미지원 시 “지원하지 않는 코덱” 안내(실패를 숨기지 않음)

## 6. 주의

- 확장자 추가는 “파일 인식”일 뿐 코덱 지원 보장이 아니다.
- `video_player`/ExoPlayer가 지원하지 않는 RM/RMVB/MXF 등은 오류 화면이 정상이다.
- PiP/백그라운드/밝기·볼륨 제스처는 Android native/플러그인 의존이므로 별도 단계.
