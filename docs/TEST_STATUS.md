# UI 화면비·인셋 매트릭스 (2026-11-05, v1.121.0+148)

기기: MuMu Global 12 instance 11 (Android 12), adb `127.0.0.1:16736`
증거: `docs/ui_matrix/` (해상도별 스크린샷, `issue-horizontal-aspect/` 전/후)
상세·개선안: `docs/UI_IMPROVEMENTS.md`
상태: `PASS` / `FIXED` / `ISSUE`

| ID | 항목 | 결과 | 실제 | 증거 |
|----|------|------|------|------|
| UI01 | 가로 스크롤 + 엇갈림 프레임 비율 | FIXED | 세로 사진이 가로 타일로 그려지던 문제. 비율 반전 보정 후 3해상도에서 정상 | `issue-horizontal-aspect/before-*` → `after-*` |
| UI02 | 프레임 비율/빈 공간(세로 스크롤 비교) | PASS | 세로 스크롤은 수정 전후 동일하게 정상 | `issue-horizontal-aspect/*-vertical*` |
| UI03 | 상단 인셋(세로) | ISSUE | 앱바 아래 약 130dp 빈 공간(1024×768·720×1280·540×960) | `res-1024x768/gallery-vertical.png`, `res-540x960/gallery-vertical.png` |
| UI04 | 상단 인셋(가로) | ISSUE | 첫 행이 앱바 밑에서 잘리고, 정렬 열이 하단 툴바 밑으로 넘침 | `res-1280x800/gallery-horizontal.png` |
| UI05 | 컴팩트 툴바 | ISSUE | 8버튼 라벨 잘림(“가로 스…”, “생성일 …”, “타일 모…”) | `res-540x960/gallery-vertical.png`, `res-1080x1920-560dpi/gallery-vertical.png` |
| UI06 | 확장 폭 레이아웃 | ISSUE | 홈 2열 고정·카드 과대, 설정 행 1024dp, 갤러리 기본 4열 | `res-1024x768/home.png`, `res-1024x768/settings.png`, `res-1024x1024/home.png` |
| UI07 | 탭 스와이프 vs 가로 스크롤 | ISSUE | 가로 갤러리 offset 0에서 오른쪽 스와이프 시 홈 탭으로 이동(3회) | 재현 절차: `docs/UI_IMPROVEMENTS.md` P1-4 |
| UI08 | 글자 크기 1.15/1.3 | ISSUE | 설정 `언어/테마` 제목이 한 글자 폭으로 줄바꿈, 툴바/앱바 라벨 잘림 | `font-scale-1.15/settings.png`, `font-scale-1.3/settings.png` |
| UI09 | 날짜 칩 | ISSUE | 좌측 가장자리에서 잘리고 타일 위에 겹침 | `res-1024x768/gallery-vertical.png`, `res-540x960/gallery-vertical.png` |
| UI10 | 테마/읽기/검색/다중선택 | PASS | 라이트·다크, 읽기 모드, 검색 결과, 롱프레스 선택 바 정상 | `theme-light/`, `res-720x1280/reading.png`, `res-720x1280/search.png`, `res-720x1280/multiselect.png` |

- 집계: FIXED 1, PASS 3, ISSUE 6. ISSUE는 `docs/UI_IMPROVEMENTS.md`의 P1/P2로 등록.

# 기능 테스트 매트릭스 (MuMu instance 11, Android 12, v1.120.0+147)

기기: MuMu Global 12 instance 11 (540x960, density 220), adb `127.0.0.1:16736`
증거: `docs/test_evidence/` (스크린샷 원본)
상태: `PASS` / `FIXED` / `BLOCKED`

| ID | 영역 | 결과 | 실제 | 증거 |
|----|------|------|------|------|
| T01 | 로컬 미디어·앨범 | PASS | 사진/영상/책 파일 표시, 썸네일·라벨 정상, 읽기 모드 열림 | `T01a-permission.png` |
| T02 | 앨범 선택 | PASS | 폴더 등록 체크박스 → 앨범 목록 추가 → 앨범 전용 갤러리(4장) 표시 | `T02-register-AlbumA.png`, `T02-albums-after.png`, `T02-albumA-grid.png` |
| T03 | 그리드 | PASS | 4열 그리드 세로 스크롤, 헤더/스크러버 표시 | `T03-grid-scroll.png` |
| T04 | 스태거드 | PASS | 엇갈림 세로/가로/양방 모두 비율 유지 배치, 스크롤 정상 | `T04-staggered-vertical.png`, `T04-staggered-horizontal.png`, `T04-staggered-both.png` |
| T05 | 스크롤 방향 | PASS | 세로↔가로 전환 즉시 반영, 가로 스크롤·하단 스크러버 동작 | `T05-horizontal-1.png`, `T05-horizontal-2.png` |
| T06 | 밀도 1~24 | FIXED | **버그**: `EntryView`가 열 수를 2..8로 clamp → 1열은 2열, 12/24열은 8열로 표시. clamp를 1..24로 수정 후 1/12/24열 실기 확인 | before: `T06-density-1.png`, `T06-density-12.png`, `T06-density-24.png` / after: `T06-fixed-1.png`, `T06-fixed-12.png`, `T06-fixed-24.png` |
| T07 | 스크러버 | PASS | `input motionevent`로 핸들 실제 드래그: 긴 드래그 49%→20%(상단 점프), 짧은 드래그 55.5%→53.3%(미세 이동), 레일 탭으로 핸들 표시/숨김. 눈금·"화면 범위 49% · 월" 칩 표시 | `T07-diag-before.png`, `T07-diag-after.png`, `T07-handle-now.png`, `T07-rail-tap2.png` |
| T08 | 줌/라벨 | PASS | 줌 인 4→3열, 24열 사진 탭→12열→7열 포커스 줌, 라벨 토글, 읽기 모드 페이지 넘김 | `T08-zoom-in1.png`, `T08-dense-tap-to12.png`, `T08-label-cycle1.png`, `T08-reading-photo-next.png` |
| T09 | 정렬/보기 기억 | PASS | 이름순 정렬·엇갈림 보기·원본 비율·라벨 끔 상태로 재시작 후 유지 | `T09-name-sort.png`, `T18-after-restart.png` |
| T10 | 압축 뷰어 | PASS | CBZ 5페이지 미리보기, 갤러리모드 전환, 페이지 표시 | `T10-cbz-open.png`, `T10-cbz-gallery.png` |
| T11 | 문서 뷰어 | PASS | TXT 미리보기·전체 읽기, 스크롤로 4/5페이지 도달, 리딩 크롬 표시 | `T11-txt-open.png`, `T11-sample-txt-scrolled.png` |
| T12 | SMB | BLOCKED | 테스트용 SMB 서버/자격증명 없음 | `T12-network-home.png` |
| T13 | FTP | PASS | pyftpdlib(2121, passive 30000-30010, masquerade 10.0.2.2)로 재시험. **앱 버그 발견**: 동시 다운로드가 한 FTP 제어 연결에 PASV를 3중 발행 → SIZE 응답 뒤섞임 → 다운로드 실패. `FtpRemoteClient` 제어 명령 직렬화 후 이미지 열기·페이지 넘김 정상 | `T13-py-ftp-list.png`, `T13-ftp-fixed-image.png`, `T13-ftp-fixed-next.png` |
| T14 | WebDAV | PASS | 목록·썸네일·이미지 다운로드·페이지 넘김 정상 | `T14-webdav-list.png`, `T14-webdav-image2.png`, `T14-webdav-image-next.png` |
| T15 | Google Drive | BLOCKED | 클라이언트 ID/계정 없음. 편집 UI와 빈 ID 토스트만 확인 | `T15-gdrive-editor.png`, `T15-gdrive-connect-empty.png` |
| T16 | MEGA 공유링크 | BLOCKED | 유효한 공개 링크 없음. `-9`를 링크 모드에서 "MEGA 유효하지 않은 링크입니다"로 매핑하도록 수정·단위 테스트·실기 확인 | `T16-mega-editor.png`, `T16-mega-invalid-link.png` |
| T17 | MEGA 계정 | BLOCKED | 자격증명 없음(2FA 포함) | `T16-mega-editor.png` |
| T18 | 설정 저장/복원 | PASS | 강제 종료 후 정렬·보기·타일 모양·라벨·스크롤 방향·밀도 유지 | `T18-after-restart.png` |
| T19 | 권한 거부/재요청 | BLOCKED | `pm revoke`+`appops deny` 후에도 MuMu가 실행/갤러리 진입 시 저장소 권한을 자동 재부여 → 거부 다이얼로그 미관찰(환경 한계) | `T19-denied-prompt2.png`, `T19-manage-storage.png` |
| T20 | 동영상 재생/탐색 | PASS | MP4 열기, 재생/일시정지, 시크바 50% 이동 후 프레임 갱신 | `T20-video-open.png`, `T20-video-playing.png`, `T20-video-seek.png` |
| T21 | 즐겨찾기·검색 | PASS | "IMG" 검색 12건→결과 열기(9/12), 리딩모드 북마크 저장→즐겨찾기 탭에 북마크/바로가기 표시 | `T21-search.png`, `T21-search-open.png`, `T21-bookmark-saved.png`, `T21-favorites.png` |
| T22 | ZIP/RAR/7z | PASS | CBZ·7z·CB7 5페이지 뷰어, CBR 2페이지 뷰어 정상. 텍스트만 든 RAR은 "책을 열 수 없습니다"(이미지 없음) | `T22-7z-open.png`, `T22-cb7-open.png`, `T22-cbr-open.png`, `T22-rar-open.png` |
| T23 | 다중선택·이름변경·삭제 | PASS | 테스트 폴더에서 2개 선택(체크 표시)→이름 변경(scratch.txt→renamed.txt)→2개 삭제 확인, 기기에서 파일 제거 확인 | `T23-rename-dialog.png`, `T23-renamed.png`, `T23-multiselect.png`, `T23-delete-confirm.png`, `T23-deleted.png` |

## 집계

- 총 23: PASS 18, BLOCKED 5 (T12, T15, T16, T17, T19).
- 수정 1: `lib/widgets/entry_view.dart` 열 clamp 2..8 → 1..24 (T06), 회귀 테스트 `test/entry_view_columns_test.dart`.
- 수정 2: `lib/data/remote_client.dart` FTP 제어 명령 직렬화 (T13).
- 수정 3: `lib/data/mega_client.dart` 링크 모드 `-9` → 유효하지 않은 링크 문구 (T16), 테스트 `test/mega_client_test.dart`.
- T19는 MuMu가 런타임 권한을 자동 부여해 거부 시나리오를 재현할 수 없음(환경 한계로 종료).

## 2026-11-05 P1/P2 UI 개선 실기 검증

MuMu Global 12 instance 11, `1.121.0+148` P1/P2 빌드. 증거 `docs/ui_matrix/after-p1p2/`.

| 항목 | 결과 | 근거 |
|---|---|---|
| P1-1 상단 인셋/가로 교차축 | PASS | 9해상도에서 첫 내용이 앱바 아래 0~16dp, 가로 스크롤 행이 상·하단 바 사이(1280×800) |
| P1-2 컴팩트 툴바 | PASS | 309/360/393dp 5+더보기 라벨 1줄·48dp, 601/683/1024/1280dp 8버튼 라벨 온전 |
| P1-3 적응형/레일 | PASS | 갤러리 4/5/6열, 홈 2/3/4열, ≥900dp 레일, 설정 683dp 한 단·1024dp+ 2단 |
| P1-4 스와이프 충돌 | PASS | 가로 갤러리 오른쪽 스와이프 3회 탭 변화 0, 세로에서는 홈으로 이동 |
| P1-5 글자 1.15/1.3 | PASS | 1.3→1.15 클램프, 툴바 라벨 1줄, 설정 제목 2줄 이내 |
| P2-1 날짜 칩 | PASS | 좌 12dp 인셋 pill, 가장자리 잘림 0 |
| P2-2 목록/설정 폭 | PASS | 설정 720(한 단)/2단, 네트워크 목록 840 중앙 |
| P2-3 스크러버 | PASS(코드) | 레일 48dp·핸들 56dp 히트, 가로 호스트 120~200dp 클램프 |
| 테스트 | PASS | `flutter test` 596건, `flutter analyze` 변경 파일 0 |
