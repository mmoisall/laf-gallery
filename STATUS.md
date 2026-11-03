# LAF Gallery — MuMu 실기 테스트 상태

- 기준 버전: `v1.120.0+147` (`067060b`)
- 테스트 기기: MuMu Global 12 instance 11 (Android 12, 540x960, density 220), adb `127.0.0.1:16736`
- 증거 경로: `docs/test_evidence/`
- 매트릭스: `docs/TEST_STATUS.md`

## 현재

- 릴리스 APK 빌드·설치·실행 완료. (instance 0에는 서명이 다른 구버전 앱이 설치돼 있어 기존 APK 삭제 없이 신규 instance 11에서 테스트)
- 매트릭스 19항목 실행: PASS 12, PARTIAL 3, BLOCKED 4.
- 발견 버그 수정: 갤러리 열 수 1/12/24가 2/8로 강제되던 문제(`EntryView._cols` clamp 2..8 → 1..24). 회귀 테스트 추가, 수정 APK로 1/12/24열 실기 확인.
- `flutter analyze`: 변경 파일 0건(전체 20건은 기존 test 경고). `flutter test`: 574건 전부 통과.

## 다음

1. SMB·Drive·MEGA 자격증명 확보 시 BLOCKED 항목 재실행.
2. SMB 서버·Google 계정·MEGA 공개 링크 확보 시 T12/T15/T16/T17 재실행.
3. 실제 손가락 터치로 스크러버 핸들 드래그(T07) 재확인.
4. MuMu 자동 권한 부여를 피할 수 있는 기기에서 T19 재확인.

## 검증

- 수정 전: 1열→2열, 12/24열→8열 (`T06-density-*` 스크린샷).
- 수정 후: 1/12/24열 정상 (`T06-fixed-*` 스크린샷), `test/entry_view_columns_test.dart` 통과.

## 블로커

- SMB: 서버/자격증명 없음.
- Google Drive: OAuth 클라이언트 ID/계정 없음.
- MEGA: 계정 자격증명 없음, 유효한 공개 공유 링크 없음.
- FTP 다운로드: 테스트 서버(passive) 데이터 채널 실패 — 앱 결론 보류.
- MuMu: `pm revoke` 후에도 저장소 권한 자동 재부여.

## 커밋

- `283ffdc` 갤러리 열 수 clamp 수정 + 테스트 매트릭스/증거
