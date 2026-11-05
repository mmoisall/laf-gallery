# LAF Gallery — MuMu 실기 테스트 상태

## 2026-11-05 P1/P2 UI 개선 라운드 (완료)

- 사용자 결정: 화면비 개선안 **P1 5건 + P2 3건 전부 적용**.
- 구현:
  - P1-1 실제 바 높이 측정(`ChromeInsets`) + 가로 스크롤 교차축 여백/Padding, 죽은 여백 제거.
  - P1-2 컴팩트 툴바 5+더보기, 48dp 터치, 라벨 1줄.
  - P1-3 breakpoints(600/900), 홈 2/3/4열·최대 1200, 갤러리 4/5/6열, 설정 720·확장 2단, ≥900 NavigationRail.
  - P1-4 가로 갤러리에서 셸 탭 스와이프 차단.
  - P1-5 textScaler 1.0~1.15 클램프, 설정 SegmentedButton→드롭다운.
  - P2-1 날짜 칩 인셋/pill, P2-2 목록 최대 폭, P2-3 스크러버 호스트 클램프.
- 테스트: 신규 6파일 18건, `flutter analyze` 변경 파일 0, `flutter test` 전체 596건 통과.
- 실기(19:00~): MuMu instance 11에 새 APK 설치, 9개 논리 해상도(309×549~1280×800) + 글자 1.15/1.3 확인.
  - 모든 해상도/두 축에서 내용이 바 아래 0~16dp에서 시작(죽은 여백·가림 없음).
  - 툴바 라벨 잘림 0: <600dp 5+더보기, ≥600dp 8버튼, 1.3배(1.15 클램프)에서 1줄 유지.
  - 갤러리 열 4/5/6열, 홈 2/3/4열, ≥900dp 레일, 설정 683dp 한 단·1024dp+ 2단.
  - 가로 갤러리 스와이프로 탭 안 바뀜(세로는 기존대로 홈으로 이동).
  - 증거: `docs/ui_matrix/after-p1p2/` (after + before 사본, font-scale-1.15/1.3).
- 문서: `docs/UI_IMPROVEMENTS.md` 6절.

## 2026-11-05 UI 화면비 라운드

- 빌드: `1.121.0+148` + P0 수정. 논리 309×549 ~ 1024×768dp 9종 + 가로/1:1, 글자 0.85/1.15/1.3, 라이트/다크 실기 확인.
- 수정(P0): **가로 스크롤 + 엇갈림에서 타일 프레임이 90° 뒤집히던 문제**. `EntryView` 흐름 배치에 `invertAspect` 도입(그리기·스크롤 인덱스 동일 경로). 회귀 테스트 `test/entry_view_horizontal_aspect_test.dart`, `test/entry_view_scroll_index_test.dart` 기대값 갱신.
- 검증: 720×1280·1280×800·1024×768 전/후 스크린샷(`docs/ui_matrix/issue-horizontal-aspect/`), `flutter analyze` 0, `flutter test` 578건 통과.
- 문서: `docs/UI_IMPROVEMENTS.md`(매트릭스·P0/P1/P2·개선안·구현 계획), 증거 `docs/ui_matrix/`.
- 남은 P1: 상단 인셋 비대칭(세로 큰 여백/가로 첫 행 가림), 컴팩트 툴바 라벨 잘림, 확장 폭 적응형 레이아웃 부재, 가로 스크롤 시작에서 셸 탭 스와이프 충돌, 글자 1.15/1.3 설정 행 깨짐.
- 환경: MuMu가 폭>높이 `wm size` override를 회전시켜 논리 크기를 뒤집음 → 가로는 인스턴스 해상도 800×1280@213 + 회전 1로 1280×800 측정. 1440×3120은 상한 1080×1920으로 축소.
- 정리: 인스턴스 11 해상도 `540×960@220` 복구, `wm size/density reset`, font_scale 1.0, dark 유지.

- 기준 버전: `v1.121.0+148` (이 커밋)
- 테스트 기기: MuMu Global 12 instance 11 (Android 12, 540x960, density 220), adb `127.0.0.1:16736`
- 증거 경로: `docs/test_evidence/`
- 매트릭스: `docs/TEST_STATUS.md`

## 현재

- 릴리스 APK 빌드·설치·실행 완료. (instance 0에는 서명이 다른 구버전 앱이 설치돼 있어 기존 APK 삭제 없이 신규 instance 11에서 테스트)
- 매트릭스 23항목 실행: **PASS 18 / BLOCKED 5**.
- 수정 1: 갤러리 열 수 1/12/24가 2/8로 강제되던 문제(`EntryView._cols` clamp 2..8 → 1..24). 회귀 테스트 추가.
- 수정 2: FTP 동시 다운로드 시 한 제어 연결에 PASV가 중복 발행돼 SIZE 응답이 뒤섞이던 문제. `FtpRemoteClient` 제어 명령 직렬화로 해결, pyftpdlib 실서버로 이미지 열기·페이지 넘김 확인.
- 수정 3: MEGA 링크 모드 `-9`를 계정 오류가 아닌 "유효하지 않은 링크"로 안내. 단위 테스트·실기 확인.
- `flutter analyze`: 변경 파일 0건(전체 20건은 기존 test 경고). `flutter test`: 575건 전부 통과.

## 다음

1. SMB 서버·Google 계정·MEGA 공개 링크 확보 시 T12/T15/T16/T17 재실행.
2. MuMu 자동 권한 부여를 피할 수 있는 실제 기기에서 T19 재확인.

## 검증

- T06: 수정 전 1열→2열, 12/24열→8열(`T06-density-*`), 수정 후 1/12/24열 정상(`T06-fixed-*`).
- T13: pyftpdlib 로그에서 RETR 완료 + 앱 `SIZE` 응답 정상, 이미지 표시·2/4페이지 이동(`T13-ftp-fixed-*`).
- T16: 가짜 링크 `MEGA -9` → "MEGA 유효하지 않은 링크입니다 (MEGA -9)" 표시(`T16-mega-invalid-link.png`).
- T07: `input motionevent` 핸들 드래그로 49%→20% 점프, 짧은 드래그 55.5%→53.3%, 레일 탭 표시/숨김 확인.

## 블로커

- SMB: 서버/자격증명 없음.
- Google Drive: OAuth 클라이언트 ID/계정 없음.
- MEGA: 계정 자격증명 없음, 유효한 공개 공유 링크 없음.
- MuMu: `pm revoke`+`appops deny` 후에도 실행 시 저장소 권한 자동 재부여.

## 커밋

- `da4fdca` 갤러리 열 수 clamp 수정 + 테스트 매트릭스/증거
- `2af4da0` 최종 실행 스크린샷
- `af2a6fe` FTP 직렬화·MEGA 문구·T20~T23 커버리지/증거
- **복구(2026-11-03)**: 증거 정리 중 `rm -rf Lib`가 Windows 대소문자 무시로 `lib/` 전체를 삭제 → `2af4da0`에서 복원하고 FTP 직렬화/MEGA `-9` 수정을 재적용. Windows에서는 `Lib`/`lib` 구분이 없으므로 소스 경로 삭제 금지.
