# LAF Gallery — Custom 탭 실기 QA 리포트

작성: 2026-11-07 (야간 세션)
대상: `com.laf.laf_gallery`, `1.121.0+148` (release, `flutter build apk --release` → 87.0 MB)
기기: MuMu Global 12 **instance 11** (Android 12, 물리 540×960@220), adb `127.0.0.1:16736`
증거: `docs/test_evidence/custom-qa-2026-11-07/`

원칙: 코드 수정 없음(리포트/증거만). 테스트 중 바꾼 앱 설정은 종료 시 원본
`FlutterSharedPreferences-before.xml`로 복원했고, 기기 해상도·density·글자 배율·회전·루트 설정도
테스트 전 값으로 되돌린 뒤 VM을 종료했다.

---

## 1. 결론

- **P0 0건** — 크래시/ANR/RenderFlex 예외 없음. logcat 마지막 4,000줄에 `FATAL`, `ANR in com.laf`,
  `E/flutter` 없음(`logcat.txt`).
- **P1 4건**
  1. 탭 숨김 후 앱 안에서 복구 불가(한 방향).
  2. 리더의 `기본 2페이지 보기`·`여백 자르기 기본 켜기`가 저장만 되고 리더에 반영되지 않음.
  3. `마지막에 보던 탭으로 시작`이 실사용(강제 종료/일반 종료)에서 동작하지 않음.
  4. 엇갈림 **양방**에서 타일 라벨이 이웃 타일과 겹침.
- **P2 10건** — 중복 행, 앱바 가림, 라벨/단위 불일치, 좁은 폭 줄바꿈, 라벨 잘림,
  1.3배 미지원, 타일 비율/간격/여백 옵션 부재, 스크러버 겹침, 확장 폭 간격 과다 등.
- 매트릭스: **PASS 5 / 대체검증 PASS 2 / FAIL 0** (1024×768·1280×800은 환경상 정확한 가로
  비율을 만들 수 없어 **폭 기준**으로 대체 검증, 아래 4절).
- 기능 체크리스트: **PASS 7 / PARTIAL 3 / FAIL 3** (5절).

---

## 2. 매트릭스 (논리 해상도)

`wm size <WxH>; wm density 160`으로 논리 크기를 만들고 `dumpsys window displays`의
`cur=` 값이 요청값과 같은 것을 확인한 뒤 캡처했다. 라이트/다크 각각 캡처.

| 논리 크기 | 결과 | 근거 / 비고 |
| --- | --- | --- |
| 309×549 | PASS | `M2-309x549-*`. 넘침 없음. `즐겨찾 기`, `기본 화/면`처럼 단어 중간 줄바꿈(P2). |
| 360×640 | PASS | `M2-360x640-*`. 넘침 없음. |
| 390×844 | PASS | `M2-390x844-*`. 넘침 없음. |
| 540×960 | PASS | `M2-540x960-*`. 넘침 없음. |
| 720×1280 | PASS | `M2-720x1280-*`. medium 폭이라 1단 유지, 라벨↔컨트롤 간격이 크게 벌어짐(P2). |
| 1024×768 | **BLOCKED(정확 비율)** / 폭 1024 PASS | MuMu가 앱 전면 시 회전을 되돌려 `cur=768×1024`가 됨. `wm density 120`으로 **논리 폭 1024**(1024×1365)를 만들어 2단 레이아웃 검증: `T41`(라이트), `T44`(다크). |
| 1280×800 | **BLOCKED(정확 비율)** / 폭 1280 PASS | 같은 이유로 `wm density 96` → **논리 폭 1280**(1280×1706). `T42`(라이트), `T43`(다크). |

- 테마: 라이트/다크 모두 전 크기에서 대비 이상 없음. `시스템 설정 따름`은 기기 night=yes에서
  다크로 표시(`T00-launch-new.png`).
- 글자 배율: `F-1.0`, `F-1.15`, `F-1.3`. **1.15와 1.3 캡처가 픽셀 단위로 동일** —
  `lib/app.dart:44-47`의 `withClampedTextScaling(maxScaleFactor: 1.15)` 때문. 1.3 요구는 미지원(P2).

## 3. 화면/테마/탭

| 항목 | 결과 | 증거 |
| --- | --- | --- |
| 테마 라이트 즉시 적용 | PASS | `T03-custom-390x844-light.png` |
| 테마 재시작 복원 | PASS | `T03-restart-light.png`, `T17-restart-custom-24.png` |
| 시스템/다크 | PASS | `T00-launch-new.png`, `M2-*-dark-top.png` |
| 탭 순서 위/아래 변경, 즉시 반영 | PASS | `T04-tab-order-up3.png` (상단 탭 바 순서도 변경) |
| 탭 숨김 | PASS(숨김 자체) | `T05-hide-history.png` — 행과 탭이 사라지고 prefs `hiddenTabs=["history"]` |
| **숨긴 탭 복원** | **FAIL (P1)** | 숨기면 `_tabConfig`가 `visibleTabs`만 그리므로 행 자체가 사라지고, 앱 안에 복원 UI가 없음. Settings에도 없음. |
| 시작 탭 = 커스텀 | PASS | `T02`, 이후 재시작도 커스텀 |
| 마지막 탭으로 시작 | **FAIL (P1)** | `startWithLastTab=true` + 탐색기 방문 + 재시작 → 홈. prefs `lastTabId`가 계속 `home`. |

## 4. 갤러리/탐색기

| 항목 | 결과 | 증거 |
| --- | --- | --- |
| 열 1 / 4 / 7 / 12 / 24 | PASS | `T10-gallery-1col.png`, `T21-photo-4col.png`, `T12-gallery-7col-labels.png`, `T20-photo-12col.png`, `T19-photo-24col.png`, `T17-gallery-24col-native.png` |
| 세로/가로 스크롤 | PASS(동작) | `T31-gallery-horizontal.png` |
| 그리드 / 엇갈림 세로 / 가로 / 양방 | 세로·가로 PASS, **양방 FAIL(P1)** | `T28`, `T29`, `T30` — 양방에서 `Music`/`Downloads`/`prefs-test.xml` 라벨이 이웃 타일과 겹침 |
| 타일 비율 / 간격 / 여백 | **FAIL(미구현)** | `custom_screen.dart`·`settings_store.dart`에 노출된 설정 없음. `galleryAspectTiles`는 저장 키만 존재(`settings_store.dart:1183`). |
| 8열 폴더명 가독성 | P2 | `T52-explorer-root.png` — `laf_album`/`laf_smoke`가 둘 다 `laf...`로 잘려 구분 불가 |

## 5. 라벨

| 항목 | 결과 | 증거 |
| --- | --- | --- |
| 내용(시간) | PASS | `T22-labels-time-4col.png` — 스크롤 직후 타일 하단에 `23:13:27` |
| 사라짐 초(5초) | PASS | `T22-labels-hidden-after5s.png` — 5초 뒤 사라짐 |
| 글자 크기 180% | PASS | `T26-label-font-180-visible.png` — 4열에서 한 줄 유지 |
| 숨김 열 임계값 12 | PASS | 4열 `T23-label-threshold-4col.png`(라벨 없음) / 12열 `T24-label-threshold-12col.png`(라벨 있음, 잘림) |
| 밝은 배경 반전 | PASS | `T27-label-invert-on.png` — 흰 타일에서 어두운 글자 |
| 탭별 크기 따로 | PARTIAL | getter(`galleryLabelFontScale`) 경로 확인, 실기 개별 비교는 미실시 |

## 6. 스크러버 / 리더 / 미리보기 / 폴더

| 항목 | 결과 | 증거 |
| --- | --- | --- |
| 스크러버 표시(핸들) | PASS(표시) | `T22`, `T24` 우측 핸들 `화면 범위 39%` |
| 표시 시간/곡선/가장자리/감도 | PARTIAL | 4개 값 모두 소비처 확인(`gallery_scrubber.dart:196,277-282`). 감도·곡선의 체감 검증은 자동화 불가로 미실시 |
| 리더 2페이지 | **FAIL (P1)** | 설정 true + 새 책(`qa_comic_b.cbz`) 열기 → 여전히 1페이지: `T34-reader-two-page-setting-ignored.png`, `T36-reader-2page-fresh.png` |
| 리더 여백 자르기 | **FAIL (P1)** | `readerCrop`도 `lib/`에서 소비처 0 |
| 미리보기 장수 | PASS | 장수 3 `T35-preview-new-comic.png`(2·3페이지 겹침) vs 1 `T37-preview-1page.png`(1페이지 겹침) |
| 미리보기 자유 흐름 | PARTIAL | `previewStripFlow` 소비처 2곳 확인, 정지 캡처로 구분 불가 |
| 폴더별 보기 기억 | PARTIAL | 폴더 안에서 1열 보기로 바뀐 것 확인(`T54-folder-view-detail.png`). 뒤로가기 입력이 불안정해 재진입 비교는 미완 |

## 7. 개선점 우선순위 (2026-11-07 기준)

> 아래 목록은 발견 당시 기록이다. 수정 완료/남은 항목은 **7-1 후속 수정 상태**를 우선한다.

### P0 — 없음

### P1

1. **탭 숨김 복구 불가** (`custom_screen.dart:160-161`)
   - 재현: 커스텀 → 탭 구성 → 히스토리 스위치 끄기 → 목록에서 행이 사라짐 → 재시작해도 4탭.
   - 원인: 목록이 `s.visibleTabs`(숨김 제외)만 순회. `hiddenTabs`를 보여 주는 UI가 없음.
   - 수정 후보: `s.tabOrder` 전체를 순회하고 숨김 행을 흐리게 표시, 또는 "숨긴 탭" 하위 목록 +
     `setTabHidden(id,false)`. 테스트: 숨김→재표시 라운드트립 위젯 테스트.
2. **리더 2페이지/여백 자르기 무효** (`custom_screen.dart:665-681`)
   - `readerTwoPage`·`readerCrop`은 `settings_store.dart`에만 존재(소비처 0). 실기에서 true인데 1페이지.
   - 수정 후보: `ReadingSettingsStore` 기본값(신규 책)에 매핑하거나, 동작을 붙일 때까지 스위치 제거.
3. **마지막 탭 저장** (`home_shell.dart:107-108`)
   - `lastTabId`가 `dispose()`에서만 저장되어 강제 종료/프로세스 사망 시 갱신 안 됨.
     `backToHome=true`이면 뒤로가기 종료 시 항상 홈이 저장되어 사실상 무효.
   - 수정 후보: `_selectTab`/`_onPageChanged`에서 즉시 저장.
4. **엇갈림 양방 라벨 겹침** (`entry_view.dart` 스태거드 배치)
   - 재현: 목록 보기 → 엇갈림 양방, 392dp 폭. 폴더/파일 라벨이 아래 타일과 겹침(`T30`).
   - 수정 후보: 라벨 높이를 타일 높이 계산에 포함, 2줄 고정 높이 또는 `clipBehavior`.

### P2

1. 동일한 **스크롤 방향** 행이 두 번(`custom_screen.dart:315`, `:374`). 하나 제거.
2. 커스텀 탭의 `AppBar("커스텀 구성")`가 상단 탭 바에 가려짐(`custom_screen.dart:727`, ShellInsets 미사용).
   스크롤로 탭 바를 숨겨야 제목이 보임(`T09-custom-scroll1.png`).
3. 테마 표기 불일치: 세그먼트 `자동` vs 부제 `시스템 설정 따름`.
4. 열 설정 혼란: `목록 열 개수` 2~8(`settings_store.dart:502,936-937`) vs `갤러리 행/열 개수` 1~24,
   부제 `4개` vs 드롭다운 `4열`.
5. 309dp에서 `즐겨찾기`·`기본 화면`이 단어 중간에서 줄바꿈(`M2-309x549-*`).
6. 12/24열 라벨이 조각나고(`T19`, `T24`), 8열에서 폴더명이 3자로 잘려 항목 구분 불가(`T52`).
7. 글자 1.3 미지원(1.15 클램프, `app.dart:44-47`).
8. 타일 비율/간격/여백 커스터마이즈 미구현(3절 표).
9. 스크러버 핸들(`2026년`, `화면 범위 39%`)이 타일 위에 겹쳐 표시(`T19`, `T24`).
10. 확장 폭(1024/1280)에서 옵션 행이 화면 끝까지 늘어나 라벨과 컨트롤이 멀어짐
    (`T41`~`T44`). 우측 패널에 `kSettingsMaxWidth` 적용 필요.

## 7-1. 후속 수정 상태 (2026-11-13)

- **P1-1 숨긴 탭 복구**: `tabOrder` 전체를 순회하고 숨김 행을 흐리게 표시. 스위치로 재표시. (2026-11-08)
- **P1-2 리더 기본값**: 저장값이 없는 콘텐츠에만 `readerTwoPage`/`readerCrop`을 적용. 기존 콘텐츠 설정은 보존. (2026-11-08)
- **P1-3 마지막 탭**: `_selectTab`/`_onPageChanged`에서 즉시 `lastTabId` 저장. (2026-11-08)
- **P1-4 엇갈림 라벨**: 타일 본체 `ClipRect`로 라벨이 이웃 타일 밖으로 새지 않게 함. (2026-11-08)
- **P2-1 중복 스크롤 행**: 두 번째 `스크롤 방향` 행 제거.
- **P2-2 Custom AppBar**: `ShellInsets.stripOf`로 상단 탭 바 높이만큼 내림.
- **P2-3 테마 표기**: 세그먼트/드롭다운 모두 `시스템`.
- **P2-4 열 표기**: `갤러리 행/열 개수`→`갤러리 열 개수`, 부제 `N열`; 목록 열은 2~8 범위 유지.
- **P2-5 좁은 폭 줄바꿈**: 탭 라벨과 `기본 화면` 제목을 1줄 ellipsis 처리.
- **P2-10 확장 폭**: Custom 2단의 오른쪽 옵션 목록을 720dp로 제한.
- 남은 P2: 12/24열 라벨 밀도, 스크러버 핸들 겹침, 1.3배 클램프(의도), 타일 비율/간격/여백 커스터마이즈.
- 검증: `custom_screen_test` 13건·`settings_screen_test` 5건 통과, 변경 파일 analyze 0. 실기 미검증(MuMu 미가동).

## 7-2. 역할 분리 (2026-11-13, 1.124에서 정정)

- 기존 Custom 탭의 설정 목록은 `DisplaySettingsScreen`(표시 설정)으로 이동했다.
- **Custom 탭은 그 탭 자체를 꾸미는 개인 대시보드**다.
  - 기본 화면: 즐겨찾기 / 히스토리 / 앨범 / 라이브러리
  - 즐겨찾기에 담은 폴더·파일 바로가기
  - 빈 상태 → `항목 추가`, 편집 모드에서 드래그 정렬·삭제
  - `customTabItems` JSON으로 저장
- Settings는 `빠른 설정 / 표시 설정 / 저장공간`으로 분류. 빠른 설정은 2열 카드형 토글·선택이며, 설명이 있는 항목은 `i` 버튼으로 연다.
- 표시 설정의 테마·리더·동영상·미리보기 토글/드롭다운도 카드형으로 바꾸고 슬라이더는 유지.
- `install -r`로 기존 사용자 설정 보존.

## 7-3. 설정 정리 (2026-11-13, 1.125)

- Settings에서 다른 탭에서 바꿀 수 있는 `커스텀 탭` 링크와 갤러리 제어를 제거.
- `갤러리·라벨`은 **그리드 / 라벨 / 스크롤** 3탭으로 분리.
  - 그리드: 열, 목록 보기, 영역 구분, 정렬, 12·24열 탭
  - 라벨: 반전, 탭별 크기, 사진 라벨, 라벨 크기·숨김 열
  - 스크롤: 방향, 스크러버 표시/감도/곡선
- `미리보기를 자유롭게 흐르기`는 Settings에서 제거하고 책/폴더 미리보기 우상단 `⋮` 메뉴로 이동.

## 8. 재현 환경/절차

```powershell
# 빌드/설치
flutter build apk --release
adb -s 127.0.0.1:16736 install -r build/app/outputs/flutter-apk/app-release.apk
# 논리 해상도
adb shell "wm size 390x844; wm density 160"
adb shell "am force-stop com.laf.laf_gallery; am start -n com.laf.laf_gallery/.MainActivity"
# 글자 배율
adb shell "settings put system font_scale 1.3"
# 캡처
adb exec-out screencap -p > shot.png
```

- prefs 확인/복원은 테스트 동안만 `root_permission=true`로 `su` 사용 후 종료 시 `false`로 되돌림.
- uiautomator dump는 Flutter 접근성 서비스가 없어 `text=""`만 나옴(`ui-dump.xml`). 판정은
  스크린샷 + prefs XML로 수행.
- 테스트 중 만든 `qa_comic*.cbz`, `/sdcard/prefs-*.xml`은 삭제. 사용자 미디어(`DCIM`, `LAFtest`,
  `laf_smoke`)는 변경 없음.
- 원복 확인: `Physical size 540x960`, `density 220`, `font_scale 1.0`, themeMode 0, hiddenTabs [],
  galleryColumns 4, 5탭(`T99-restored-baseline.png`), VM 종료(`is_android_started=false`).

## 9. 검증

- 이번 라운드 코드 수정 **0건** — `git status` 목록은 세션 시작과 동일.
- `flutter analyze`: 18건(전부 `test/`의 기존 경고·info, 앱 코드 0). 전체 `flutter test`는
  코드 변경이 없어 실행하지 않음.
- 실기 스모크: 릴리스 APK 설치·실행, 커스텀 탭 진입, 테마/열/라벨/리더/미리보기 조작,
  재시작 복원, prefs 원복 확인.

## 10. 증거 목록

- 매트릭스: `M2-{309x549,360x640,390x844,540x960,720x1280}-{light-top,light-options,dark-top}.png`
- 확장 폭: `T41`(1024 light), `T42`(1280 light), `T43`(1280 dark), `T44`(1024 dark)
- 글자: `F-{1.0,1.15,1.3}-custom-390x844.png`
- 테마/탭: `T03-*`, `T04-*`, `T05-hide-history.png`, `T50`, `T51`
- 갤러리/라벨: `T10`, `T12`, `T17`, `T19`~`T24`, `T26`~`T31`, `T52`~`T54`
- 리더/미리보기: `T32`, `T33`, `T34-reader-two-page-setting-ignored.png`, `T35`~`T37`
- 로그/덤프: `logcat.txt`, `ui-dump.xml`, `device-backup/FlutterSharedPreferences-before.xml`
