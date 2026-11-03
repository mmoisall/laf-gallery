# 기능 테스트 매트릭스 (MuMu instance 11, Android 12, v1.120.0+147)

기기: MuMu Global 12 instance 11 (540x960, density 220), adb `127.0.0.1:16736`
증거: `docs/test_evidence/` (스크린샷 원본)
상태: `PASS` / `FAIL` / `FIXED` / `PARTIAL` / `BLOCKED`

| ID | 영역 | 결과 | 실제 | 증거 |
|----|------|------|------|------|
| T01 | 로컬 미디어·앨범 | PASS | 사진/영상/책 파일 표시, 썸네일·라벨 정상, 읽기 모드 열림 | `T01a-permission.png` |
| T02 | 앨범 선택 | PASS | 폴더 등록 체크박스 → 앨범 목록 추가 → 앨범 전용 갤러리(4장) 표시 | `T02-register-AlbumA.png`, `T02-albums-after.png`, `T02-albumA-grid.png` |
| T03 | 그리드 | PASS | 4열 그리드 세로 스크롤, 헤더/스크러버 표시 | `T03-grid-scroll.png` |
| T04 | 스태거드 | PASS | 엇갈림 세로/가로/양방 모두 비율 유지 배치, 스크롤 정상 | `T04-staggered-vertical.png`, `T04-staggered-horizontal.png`, `T04-staggered-both.png` |
| T05 | 스크롤 방향 | PASS | 세로↔가로 전환 즉시 반영, 가로 스크롤·하단 스크러버 동작 | `T05-horizontal-1.png`, `T05-horizontal-2.png` |
| T06 | 밀도 1~24 | FIXED | **버그**: `EntryView`가 열 수를 2..8로 clamp → 1열은 2열, 12/24열은 8열로 표시. clamp를 1..24로 수정 후 1/12/24열 실기 확인 | before: `T06-density-1.png`, `T06-density-12.png`, `T06-density-24.png` / after: `T06-fixed-1.png`, `T06-fixed-12.png`, `T06-fixed-24.png` |
| T07 | 스크러버 | PARTIAL | 핸들·눈금·"화면 범위 49% · 월" 칩 표시 확인. 합성 스와이프로 핸들 드래그 점프는 재현되지 않음(레일 드래그로 목록만 스크롤됨). 실사용 터치 재확인 필요 | `T07-handle-visible.png`, `T07-drag-diagonal.png`, `T07-fullsens-after.png` |
| T08 | 줌/라벨 | PASS | 줌 인 4→3열, 24열 사진 탭→12열→7열 포커스 줌, 라벨 토글, 읽기 모드 페이지 넘김 | `T08-zoom-in1.png`, `T08-dense-tap-to12.png`, `T08-label-cycle1.png`, `T08-reading-photo-next.png` |
| T09 | 정렬/보기 기억 | PASS | 이름순 정렬·엇갈림 보기·원본 비율·라벨 끔 상태로 재시작 후 유지 | `T09-name-sort.png`, `T18-after-restart.png` |
| T10 | 압축 뷰어 | PASS | CBZ 5페이지 미리보기, 갤러리모드 전환, 페이지 표시 | `T10-cbz-open.png`, `T10-cbz-gallery.png` |
| T11 | 문서 뷰어 | PASS | TXT 미리보기·전체 읽기, 스크롤로 4/5페이지 도달, 리딩 크롬 표시 | `T11-txt-open.png`, `T11-sample-txt-scrolled.png` |
| T12 | SMB | BLOCKED | 테스트용 SMB 서버/자격증명 없음 | `T12-network-home.png` |
| T13 | FTP | PARTIAL | 로컬 FTP: 목록·썸네일 PASS, 이미지 열기 시 "파일 경로를 확인할 수 없습니다"(서버 로그 `RETR ... Socket not writable`). 공개 FTP는 빈 목록. 원인은 서버 데이터 채널로 추정, 앱 결론 보류 | `T13-ftp-list.png`, `T13-ftp-image-loaded.png` |
| T14 | WebDAV | PASS | 목록·썸네일·이미지 다운로드·페이지 넘김 정상 | `T14-webdav-list.png`, `T14-webdav-image2.png`, `T14-webdav-image-next.png` |
| T15 | Google Drive | BLOCKED | 클라이언트 ID/계정 없음. 편집 UI와 빈 ID 토스트만 확인 | `T15-gdrive-editor.png`, `T15-gdrive-connect-empty.png` |
| T16 | MEGA 공유링크 | BLOCKED | 유효한 공개 링크 없음. 가짜 링크는 `MEGA -9`(링크 없음)인데 계정 오류 문구로 표시됨 — 문구 개선 후보 | `T16-mega-editor.png`, `T16-mega-open-fake.png` |
| T17 | MEGA 계정 | BLOCKED | 자격증명 없음(2FA 포함) | `T16-mega-editor.png` |
| T18 | 설정 저장/복원 | PASS | 강제 종료 후 정렬·보기·타일 모양·라벨·스크롤 방향·밀도 유지 | `T18-after-restart.png` |
| T19 | 권한 거부/재요청 | PARTIAL | `pm revoke` 후에도 MuMu가 실행 시 저장소 권한을 자동 재부여 → 거부 다이얼로그 미관찰. 앱 권한 화면 코드는 존재 | `T19-denied-request.png`, `T19-manage-storage.png` |

## 집계

- 총 19: PASS 12 (T06 수정 포함), PARTIAL 3 (T07, T13, T19), BLOCKED 4 (T12, T15, T16, T17).
- 수정: `lib/widgets/entry_view.dart` 열 clamp 2..8 → 1..24. 회귀 테스트 `test/entry_view_columns_test.dart` 추가.
- 환경: MuMu가 런타임 권한을 자동 부여하고, FTP passive 데이터 채널이 서버 측에서 실패 → 해당 항목은 앱 결론 보류.
