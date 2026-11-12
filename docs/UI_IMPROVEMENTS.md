# UI 매트릭스·개선안 (v1.121.0+148, 2026-11-05)

> 폰용 요약 리포트: [HTML](../../../DocsPaseo/reports/2026-11-12_UI_LAF갤러리_개선안_폰리포트.html) · [PDF](../../../DocsPaseo/reports/2026-11-12_UI_LAF갤러리_개선안_폰리포트.pdf)

이번 라운드는 **여러 화면비/해상도에서 실제 앱을 구동**해 레이아웃을 측정하고,
사용자 제보(가로 스크롤 + 엇갈림에서 프레임 비율 반전·빈 공간)를 재현·수정한 기록이다.
디자인 변경(브레이크포인트·레이아웃 재설계)은 **제안만** 하고 코드는 건드리지 않았다.

**결과: P0 1건 수정, P1 5건, P2 3건.**

> **2026-11-05 후속 라운드: P1 5건 + P2 3건 구현 완료.**
> 실기 9해상도 재검증 완료. 증거는 `docs/ui_matrix/after-p1p2/`.
> 아래 1~5절은 문제 조사 기록이고, 구현 내용은 6절에 정리했다.

- 기준 빌드: `1.121.0+148` + 이번 라운드 P0 수정(`lib/widgets/entry_view.dart`)
- 기기: MuMu Global 12 instance 11 (Android 12), adb `127.0.0.1:16736`
- 앱 패키지: `com.laf.laf_gallery`
- 증거: `docs/ui_matrix/<해상도>/`, 이슈 전/후: `docs/ui_matrix/issue-horizontal-aspect/`
- 측정 도구: `adb shell screencap`, `uiautomator dump`(의미 트리) 기반 좌표 탭.
  화면 크기는 `wm size`/`wm density`, 가로 모드는 MuMu 인스턴스 해상도(회전)로 만들었다.
  (MuMu는 `wm size 1280x800`처럼 폭>높이 override를 주면 회전을 강제해 논리 크기가 뒤집힌다.
  그래서 가로는 인스턴스 실제 해상도 800×1280@213 + 회전 1 → 논리 1280×800로 측정했다.)

## 1. 테스트 매트릭스

| # | 해상도(px) | 밀도 | 논리 크기(dp) | 비율 | 화면 | 결과 |
|---|---|---|---|---|---|---|
| 1 | 540×960 | 220 | 393×698 | 9:16 | 홈·갤러리(가로/세로)·설정·네트워크·서버 다이얼로그·검색·다중선택·읽기·즐겨찾기 | PASS(이슈 P1-1/P1-2/P2-1/P2-3) |
| 2 | 720×1280 | 320 | 360×640 | 9:16 |同上 | PASS(이슈 P1-1/P1-2/P2-1) |
| 3 | 720×1440 | 320 | 360×720 | 1:2 | 홈·갤러리·설정·네트워크·서버 | PASS(이슈 P1-1/P1-2) |
| 4 | 720×1680 | 320 | 360×840 | 3:7 | 홈·갤러리·설정 | PASS(이슈 P1-1/P1-2) |
| 5 | 1080×1920 | 560 | 309×549 | 16:9 | 홈·갤러리·설정 | PASS(이슈 P1-2 심화: 초협소) |
| 6 | 800×1280 | 213 | 601×962 | 5:8 | 홈·갤러리·설정 | PASS(이슈 P1-3: 2열 고정) |
| 7 | 1024×768 | 160 | 1024×768 | 4:3 가로 | 홈·갤러리·설정·네트워크·서버 | PASS(이슈 P1-1/P1-3/P2-1/P2-2) |
| 8 | 1280×800 | 213 | 962×601 | 16:10 가로 | 홈·갤러리·설정·검색·다중선택·읽기·즐겨찾기·네트워크·서버 | PASS(이슈 P1-1/P1-3/P1-4) |
| 9 | 1024×1024 | 240 | 683×683 | 1:1 | 홈·갤러리·설정 | PASS(이슈 P1-1/P1-3) |
| 10 | 720×1280 | 320 | 360×640 | — | font_scale 0.85 / 1.15 / 1.3 | 1.15·1.3에서 P1-5 |
| 11 | 720×1280 | 320 | 360×640 | — | 테마 라이트/다크 | PASS |

> 1440×3120@560은 MuMu의 가상 해상도 상한(1080×1920) 때문에 실제로는 1080×1920@560
> (309×549dp)으로 측정했다. 초협소·고밀도 케이스로 유효하다.

### 화면별 체크 결과

| 화면 | PASS 항목 | 문제 |
|---|---|---|
| 홈 | 카드 8개 탭 이동, 설정 진입, 탭 전환 | 상단 죽은 여백, 확장 폭에서 카드가 화면 절반을 넘게 늘어남 |
| 갤러리(그리드/엇갈림) | 1~24열, 가로/세로 스크롤, (수정 후)프레임 비율, 스크러버 | 상단 인셋 비대칭, 가로 모드에서 상·하단 바에 내용이 가림 |
| 갤러리모드(읽기 진입) | 사진 열기, 페이지 넘김, 북마크 | — |
| 설정 | 모든 스위치/슬라이더 조작 | 확장 폭에서 한 줄이 1024dp까지 늘어남(가독성) |
| 서버 편집 다이얼로그 | FTP/SMB/WebDAV/GDrive/MEGA 전환, 입력 | 없음(확장 폭에서도 폭 560dp 유지) |
| 네트워크 목록 | 저장된 서버 4개 표시, 서버 추가 | — |
| 검색 | 툴바 검색 → 결과(“56개 결과”) | — |
| 다중선택 | 롱프레스 → 상단 선택 바(개수·즐겨찾기·삭제 등) | 롱프레스가 드래그로 오인되는 경우가 있음(자동화 한계) |
| 읽기 | 사진 전체 화면, 상단 페이지 표시 | — |
| 즐겨찾기 | 탭 이동, 목록 표시 | — |

## 2. 이슈 분류

### P0 — 깨짐

**P0-1. 가로 스크롤 + 엇갈림 배치에서 타일 프레임의 가로/세로가 뒤바뀜** (수정 완료)

- 증상: 세로 사진(600×1200)이 가로로 넓은 타일, 가로 사진(800×600)이 세로로 긴 타일로 그려져
  내용이 잘리고 타일 사이에 빈 공간/오버랩이 생긴다. 세로 스크롤에서는 정상.
- 재현: 갤러리 → 보기 방식 `엇갈림 세로`(또는 양방) → `가로 스크롤`. 720×1280, 1280×800, 1024×768에서 모두 재현.
- 원인: `EntryView`는 가로 스크롤일 때 흐름 좌표를 `transpose()`로 회전해 그리면서
  타일의 폭/높이도 함께 맞바꾼다. 그런데 흐름 배치(`packVertical`/`packJustifiedRows`/`packMosaic`)는
  비율을 `높이/너비`로 계산하므로, 전치 후 화면 프레임 비율이 `a`가 아니라 `1/a`가 되어야 할 것이
  `a`가 된다(사진이 90° 돌아간 모양).
- 수정: `layoutFlow`/`pack*`에 `invertAspect`를 추가하고, 가로 스크롤 경로에서만 비율을 뒤집어
  배치한다. 스크롤 위치 계산(`measureEntryViewScroll`)도 같은 값을 써서 스크러버와 일치시켰다.
  `lib/widgets/entry_view.dart` (+ 테스트 `test/entry_view_horizontal_aspect_test.dart`).
- 검증:
  - 실기기 3해상도 전/후: `issue-horizontal-aspect/before-720x1280-horizontal-scroll.png` →
    `after-720x1280-horizontal-scroll.png`, 같은 쌍이 `before/after-1280x800-horizontal.png`,
    `before/after-1024x768-horizontal.png`.
  - 세로 스크롤 비교: `before/after-*-vertical*.png`.
  - 회귀 테스트: 가로 축에서 세 가지 엇갈림 모두 프레임 `width/height == 1/aspect`,
    정렬 열이 화면 높이를 채우고 겹치지 않음, 세로 축은 기존 규칙 유지.
  - `flutter analyze` 변경 파일 0, `flutter test` 전체 578건 통과.

### P1 — 사용성

**P1-1. 스크롤 축에 따라 상단 인셋이 비대칭(세로: 큰 죽은 여백, 가로: 첫 행이 앱바에 가림)**

- 증거: `res-1024x768/gallery-vertical.png`(앱바 아래 약 130dp 빈 공간),
  `res-720x1280/gallery-vertical.png`(같은 현상), `res-1280x800/gallery-horizontal.png`
  (가로에서는 첫 행이 앱바 밑에서 잘림), `res-1024x768/home.png`(홈도 카드 위 ~90dp 빈 공간).
- 원인(추정): 셸 탭 바 높이(`ShellInsets.strip`)를 앱바 높이와 본문 스크롤 패딩에 **이중** 반영하고,
  `extendBodyBehindAppBar`와 `scrollPadding.top`이 축에 따라 다르게 적용된다. 가로 축은
  `SliverPadding`이 상/하 스크롤 여백을 교차축에 넣지만 `_flowWidth`는 화면 높이 전체를 써서
  열이 하단 툴바 밑으로 넘친다(측정: 1280×800에서 열 높이 794px vs 실제 가용 563px).
- 수정안: 상단 여백을 한 곳(`chromeInsets`)에서 계산해 두 축에 동일하게 적용하고,
  가로 축은 `Padding(top: bars.top, bottom: bars.bottom)`으로 뷰포트를 줄인 뒤
  `_flowWidth = 가용 높이`로 계산. `measureEntryViewScroll`도 같은 값.

**P1-2. 컴팩트 폭에서 하단 툴바 8버튼 라벨 잘림**

- 증거: `res-540x960/gallery-horizontal.png`(“가로 스…”, “생성일 …”, “타일 모…”),
  `res-720x1280/*`(360dp), `res-1080x1920-560dpi/*`(309dp에서 더 심함).
- 원인: 툴바가 8개 `Expanded` 고정. 버튼당 폭 = 화면/8(309dp에서 38dp).
- 수정안: `compact(<600dp)`에서는 `보기·스크롤`만 남기고 나머지를 오버플로 메뉴로,
  또는 2줄 배치 + 아이콘만. 라벨은 `maxLines: 1` 유지하되 최소 64dp 확보.

**P1-3. 확장 폭에서 적응형 레이아웃 부재**

- 증거: `res-1024x768/home.png`, `res-1024x1024/home.png`, `res-800x1280/home.png`
  (카드 2열 고정, 각 카드 300~490dp, 아래 큰 빈 공간), `res-1024x768/settings.png`
  (행이 1024dp 가로로 늘어남), `res-1024x768/gallery-vertical.png`(기본 4열 그대로).
- 원인: `HomeShell`은 상단 탭 바만, `home_screen`은 `Row(Expanded, Expanded)` 2열 고정,
  설정/목록은 `ListView` 전체 폭, 갤러리 기본 열 수는 4 고정.
- 수정안: 아래 3절의 breakpoints/열 수/최대 폭/레일.

**P1-4. 가로 스크롤 갤러리에서 오른쪽 스와이프가 셸 탭 전환을 먹음**

- 재현: 갤러리 가로 스크롤을 맨 앞(offset 0)으로 둔 뒤 오른쪽으로 스와이프하면
  갤러리가 닫히고 홈 탭으로 이동한다(본 라운드 자동화에서 3회 재현).
- 원인(추정): `HomeShell`의 탭 스와이프 제스처와 가로 스크롤 뷰의 overscroll이 경합.
- 수정안: 탭 스와이프를 탭 루트에서만 활성화하고, 가로 스크롤 자식이 있으면 비활성.

**P1-5. 글자 크기 1.15/1.3배에서 설정 행과 툴바가 깨짐**

- 증거: `font-scale-1.15/settings.png`, `font-scale-1.3/settings.png` — `언어`/`테마` 제목이
  한 글자 폭으로 세로 줄바꿈(“시스/템”)되고, `font-scale-1.3/gallery-horizontal.png`에서
  툴바 라벨(“가로 …”, “생성…”, “타일 …”)과 앱바 제목(“기기 사…”)이 잘린다.
  0.85는 `font-scale-0.85/`.
- 원인: `ListTile`의 `trailing` SegmentedButton이 고정 폭을 차지해 `title`의 가용 폭이 줄고,
  툴바 8버튼은 이미 컴팩트 폭에서 최소 폭이 부족하다(P1-2).
- 수정안: 컴팩트/1.15+에서 SegmentedButton을 드롭다운으로 바꾸고, 툴바는 오버플로 메뉴.
  전역 `textScaler`는 1.3으로 클램프.

### P2 — 폴리시

**P2-1. 날짜 칩이 좌측 가장자리에 겹침**

- 증거: `res-1024x768/gallery-vertical.png`(x=0에서 “2026년 11월” 잘림),
  `res-540x960/gallery-vertical.png`, `res-1280x800/gallery-horizontal.png`.
- 수정안: 칩을 콘텐츠 패딩 안(좌 12dp)으로 옮기고, 배경 pill + 최대 폭을 주어 타일 위에서도 읽히게.

**P2-2. 확장 폭 설정/목록의 가로 스캔 거리**

- 증거: `res-1024x768/settings.png`. 수정안: `ConstrainedBox(maxWidth: 840)` 중앙 정렬.

**P2-3. 스크러버 크기·히트 영역 고정**

- 코드: 세로 레일 폭 56dp, 핸들 폭 8dp, 가로 핸들 높이 하한 120dp(호스트 높이 72dp 초과),
  가로 레일 히트 48dp, 호스트 박스 200dp.
- 증거: `res-540x960/gallery-horizontal.png`(하단 좌측 핸들이 툴바와 인접),
  `res-1280x800/gallery-horizontal.png`.
- 수정안: 시각 크기는 유지하되 히트 영역 ≥48dp, 핸들 그립 12dp, 호스트 높이를 실제 가용 높이로 클램프.

## 3. 개선안 (설계)

### 3.1 브레이크포인트

```dart
// lib/widgets/breakpoints.dart (신규)
enum WindowClass { compact, medium, expanded }
WindowClass windowClassOf(double width) =>
    width < 600 ? WindowClass.compact
  : width < 900 ? WindowClass.medium
  : WindowClass.expanded;
```

### 3.2 열 수·타일 크기

- 갤러리 기본 열 수: compact 3, medium 4~5, expanded 6~8.
  `entryColumnsFor(width)`를 기본값으로 쓰고, 사용자 밀도(1~24)는 그 위에 배율로 적용.
- 엇갈림 가로(justified)는 `target = 가용 교차축 / columns` 그대로 두되,
  **가용 교차축 = 화면 높이 - 상단/하단 바 - 패딩**(P1-1 수정과 함께).
- 최소 타일 72dp, 최대 타일 220dp로 clamp해 초협소/확장 양쪽에서 과대·과소 방지.

### 3.3 최대 콘텐츠 폭

- 설정/네트워크/즐겨찾기 목록: `Center(child: ConstrainedBox(maxWidth: 840, child: ...))`.
- 홈 대시보드: `maxWidth: 1100` + expanded에서 3~4열 `Wrap`/`GridView(maxCrossAxisExtent: 320)`.
- 갤러리는 그리드 자체가 폭을 채우는 것이 자연스러우므로 최대 폭 대신 열 수로 제어.

### 3.4 태블릿/가로 내비게이션

- `expanded`에서 상단 탭 바 대신 `NavigationRail`(폭 80dp) + 콘텐츠.
  `HomeShell`의 `Stack` 위 오버레이 구조는 유지하되 `stripHeight`를 0으로.
- 설정은 2-pane(좌: 섹션 목록 320dp, 우: 상세)로 전환하면 가로 스캔이 줄어든다.
- medium은 상단 탭 유지, 대신 콘텐츠 최대 폭만 제한.

### 3.5 다이얼로그

- M3 `AlertDialog`는 기본 최대 560dp로 확장 폭에서도 적절했다(1024×768 실측).
  유지하되 `insetPadding`을 24dp로 명시하고, 내용이 길면 `SingleChildScrollView` +
  `ConstrainedBox(maxWidth: 560)`로 고정. 글자 1.3배에서도 스크롤 보장.

### 3.6 하단 바·안전 영역

- 하단 툴바는 `SafeArea(top: false)` + `MediaQuery.viewPadding.bottom`을 더해
  내비바/제스처 인셋을 확보(현재 스크롤 패딩은 `viewPadding.bottom + 48` 고정).
- 툴바 높이 52dp는 유지하되, 라벨이 잘리면 2줄 또는 오버플로 메뉴.

### 3.7 스크러버

- 세로: 레일 시각 폭 26dp 유지, 히트 폭 48dp, 핸들 56×56dp(그립 12dp).
- 가로: 호스트 200dp → 실제 가용 높이(툴바 위)로 클램프, 핸들 ≤ 72dp, 레일 히트 48dp.
- 두 축 모두 `IgnorePointer`로 본문 탭을 막지 않게(현재 가로 호스트 200dp 영역 주의).

### 3.8 텍스트 스케일

- 타일 라벨은 `labelFontScale`(사용자 설정)과 시스템 `textScaler`를 곱하되 상한 1.3.
- 툴바/설정의 고정 9~13px 텍스트는 최소 11px + `maxLines: 1` + ellipsis.
- 0.85/1.15/1.3 스크린샷으로 회귀 확인(`docs/ui_matrix/font-scale-*`).

## 4. 구현 계획

| 우선 | 작업 | 파일 | 난이도 | 위험 |
|---|---|---|---|---|
| P1 | 상단 인셋 단일화 + 가로 교차축 가용 높이 반영 | `lib/widgets/entry_view.dart`, `lib/screens/gallery_mode_screen.dart` | 중 | 중(스크롤 오프셋·스크러버 동기화) |
| P1 | breakpoints 유틸 + 홈 3~4열/최대 폭 | `lib/widgets/breakpoints.dart`(신규), `lib/screens/home_screen.dart` | 중 | 낮 |
| P1 | 확장 폭 NavigationRail | `lib/screens/home_shell.dart` | 상 | 중(탭 스택·인셋) |
| P1 | 컴팩트 툴바 오버플로 메뉴 | `lib/screens/gallery_screen.dart`, `gallery_mode_screen.dart` | 중 | 낮 |
| P1 | 탭 스와이프와 가로 스크롤 충돌 | `lib/screens/home_shell.dart`, `tab_stack.dart` | 중 | 중 |
| P2 | 설정/목록 최대 폭 | `settings_screen.dart`, `network_servers_screen.dart`, `favorites_screen.dart` | 하 | 낮 |
| P2 | 날짜 칩 위치/배경 | `gallery_mode_screen.dart` | 하 | 낮 |
| P2 | 스크러버 히트/크기 | `lib/widgets/gallery_scrubber.dart` | 중 | 낮 |
| P2 | 텍스트 스케일 클램프 | `entry_view.dart`, `settings_screen.dart`, 테마 | 중 | 중 |

## 5. 이번 라운드에서 고친 것 / 보류한 것

- **고침(P0)**: 가로 스크롤 엇갈림 비율 반전 — `entry_view.dart` + 회귀 테스트.
  실기 3해상도 전/후 스크린샷, `flutter analyze` 0, `flutter test` 578건 통과.
- **보류(디자인 변경)**: 브레이크포인트/레이아웃, 상단 인셋 재설계, 툴바 오버플로,
  스크러버 크기, 텍스트 스케일. 모두 위 표의 파일/난이도/위험으로 다음 라운드에 진행.
- **환경 한계**: MuMu가 폭>높이 `wm size`를 회전시켜 논리 크기를 뒤집고, 가상 해상도 상한이
  1080×1920이라 1440×3120은 1080×1920으로 측정했다. SMB/GDrive/MEGA 자격증명 없음.

## 6. P1/P2 구현 (2026-11-05 후속 라운드)

### 6.1 적용 내역

| 항목 | 구현 | 파일 |
|---|---|---|
| P1-1 상단 인셋 비대칭 | 레이아웃 뒤 **실제 바/본문 사각형으로 여백을 측정**해 이중 계산 제거. 가로 스크롤은 `scrollPadding`을 스크롤 내용이 아니라 뷰포트(교차축) `Padding`으로 적용하고, `_flowWidth`/`_approxExtent`/`measureEntryViewScroll`이 실제 가용 높이를 쓴다. | `widgets/chrome_insets.dart`(신규), `widgets/entry_view.dart`, `screens/gallery_screen.dart`, `screens/gallery_mode_screen.dart`, `screens/home_screen.dart` |
| P1-2 컴팩트 툴바 | <600dp 또는 글자 ≥1.15배에서 5개(보기·스크롤·정렬·줌 인·검색)+`더보기`. 모든 버튼 최소 터치 높이 48dp, 라벨 1줄 ellipsis(11px). 갤러리모드 툴바 아이콘도 48×48. | `screens/gallery_screen.dart`, `screens/gallery_mode_screen.dart` |
| P1-3 적응형 | `<600 / 600–899 / ≥900` 구간. 홈 2→3→4열, 갤러리 기본 4열→5·6열(사용자가 고른 밀도는 유지), 설정 최대 720·확장 2단, ≥900에서 `NavigationRail`(80dp), 홈 최대 폭 1200. | `widgets/breakpoints.dart`(신규), `screens/home_shell.dart`, `screens/home_screen.dart`, `screens/settings_screen.dart`, `screens/gallery_screen.dart`, `screens/gallery_mode_screen.dart` |
| P1-4 가로 스크롤/탭 스와이프 충돌 | 탐색기 탭이 가로 스크롤 갤러리일 때 셸 `PageView` 스와이프를 끈다(탭 이동은 탭 바/레일). 세로 갤러리에서는 스와이프 유지. | `screens/home_shell.dart` |
| P1-5 글자 1.15/1.3배 | 앱 전역 `textScaler`를 1.0~1.15로 클램프. 설정의 언어/테마는 좁은 폭·큰 글자·2단에서 드롭다운으로 전환, 행 제목은 줄바꿈/ellipsis 보장. 툴바 라벨 최소 11px·1줄. | `app.dart`, `screens/settings_screen.dart`, `screens/gallery_screen.dart` |
| P2-1 날짜 칩 | 그룹 머리글을 좌 12dp 안쪽으로 옮기고 배경 pill(최대 320dp, ellipsis) 적용. 가로 스크롤에서는 위쪽 정렬. | `widgets/entry_view.dart` |
| P2-2 확장 폭 가로 스캔 | 네트워크 목록 최대 840dp 중앙 정렬, 설정은 한 단 720dp(확장 2단). 홈은 1200dp. | `screens/network_servers_screen.dart`, `screens/settings_screen.dart`, `widgets/breakpoints.dart` |
| P2-3 스크러버 | 가로 호스트 높이를 실제 가용 높이로 클램프(120~200dp). 기존 레일 48dp·핸들 56dp 히트 유지. | `widgets/gallery_scrubber.dart` |

### 6.2 테스트

새 회귀 테스트:

- `test/breakpoints_test.dart` — 구간 경계, 홈 2/3/4열, 갤러리 4→5/6열, 사용자 밀도 보존.
- `test/chrome_insets_test.dart` — 겹침/비겹침, 상태 표시줄 포함 실제 바 높이 측정.
- `test/entry_view_cross_padding_test.dart` — 가로 스크롤에서 위/아래 여백을 뺀 높이 안에 그리드·엇갈림 타일이 들어간다.
- `test/gallery_inset_regression_test.dart` — 9개 논리 크기에서 그룹 머리글이 바 아래 0~16dp 안에서 시작(죽은 여백 없음).
- `test/gallery_swipe_conflict_test.dart` — 가로 갤러리에서는 탭 스와이프가 먹히지 않고, 세로에서는 동작.
- `test/adaptive_shell_test.dart` — 글자 1.3→1.15/0.85→1.0 클램프, ≥900 레일, 600~899 상단 탭, 홈 4열·설정 2단.

`flutter analyze` 변경 파일 0. `flutter test` 전체 통과(기존 578 + 신규 18 = 596).

### 6.3 실기 검증 (2026-11-05 19:00~, 완료)

MuMu Global 12 instance 11(Android 12, adb `127.0.0.1:16736`)에
`1.121.0+148` P1/P2 빌드를 설치해 9개 논리 해상도에서 확인했다.
가로는 `MuMuManager control -v 11 tool func --name rotate`로 창을 돌린 뒤
`wm size 768x1024@160` / `800x1280@213`으로 논리 1024×768 / 1280×800을 만들었다.
(Android가 width>height `wm size`를 뒤집어 `cur`가 세로로 남는 문제 회피.)

| # | 해상도(px) | 밀도 | 논리(dp) | 확인 |
|---|---|---|---|---|
| 1 | 540×960 | 220 | 393×698 | 내용이 바 바로 아래, 4열, 툴바 5+더보기 라벨 온전, 설정 드롭다운 |
| 2 | 720×1280 | 320 | 360×640 | 4열, 5+더보기, 날짜 칩 인셋/pill, 글자 1.15/1.3 클램프 |
| 3 | 720×1440 | 320 | 360×720 | 4열, 5+더보기, 세로/가로 모두 바 사이에 맞음 |
| 4 | 720×1680 | 320 | 360×840 | 4열, 5+더보기, 죽은 여백 없음 |
| 5 | 1080×1920 | 560 | 309×549 | 4열, 5+더보기, 제목 ellipsis, 라벨 잘림 0 |
| 6 | 800×1280 | 213 | 601×962 | 5열, 8버튼 툴바 라벨 온전, 홈 3열 |
| 7 | 1024×768 | 160 | 1024×768 | 레일, 6열, 8버튼, 설정 2단, 가로 스크롤이 상·하단 바 사이에 맞음 |
| 8 | 1280×800 | 213 | 1280×800 | 레일, 6열, 8버튼, 가로 스크롤 넘침 0, 스와이프로 탭 안 바뀜 |
| 9 | 1024×1024 | 240 | 683×683 | 5열, 8버튼, 홈 3열, 설정 한 단 |

- **P1-1**: 모든 해상도·두 축에서 첫 내용(날짜/그룹 칩)이 앱바 아래 0~16dp에서 시작.
  가로 스크롤 타일도 상단 바/하단 툴바를 넘지 않는다(1280×800에서 행 높이 625px = 가용 높이).
- **P1-2/P1-5**: <600dp는 5+더보기, ≥600dp는 8버튼. 309dp·393dp·1.3배에서 라벨 잘림 0,
  모든 버튼 48dp 높이. 1.3배는 1.15로 클램프되어 설정 제목(“시스템 설정 따름”)이 2줄로 유지.
- **P1-3**: 갤러리 393dp 4열 / 601dp 5열 / 1024·1280dp 6열. 홈은 2/3/4열,
  ≥900dp에서 상단 탭이 레일로 바뀌고, 설정은 683dp 한 단·1024dp 이상 2단.
- **P1-4**: 가로 스크롤 갤러리에서 오른쪽 스와이프 3회 → 탭 변화 없음.
  세로로 바꾼 뒤 같은 스와이프 → 홈 탭으로 이동(기존 동작 유지).
- **P2-1**: 날짜 칩이 좌 12dp 안쪽 pill로 표시되고 가장자리에서 잘리지 않음.
- **P2-3**: 스크러버는 레일 48dp·핸들 56dp 히트를 유지하고, 가로 호스트 높이가
  가용 높이(120~200dp)로 제한되어 툴바를 덮지 않는다(코드·기존 T07 증거 유지).

증거:

- after: `docs/ui_matrix/after-p1p2/res-<해상도>/` 의 `home/gallery-vertical/gallery-horizontal/settings.png`
- before: 같은 폴더의 `before-res-<해상도>-<화면>.png` (= 직전 라운드 `docs/ui_matrix/res-*/` 사본)
- 글자: `after-p1p2/font-scale-1.15/`, `font-scale-1.3/`

환경 한계(변경 없음): SMB/GDrive/MEGA 자격증명 없음. MuMu는 `wm size` 가로 override를
뒤집으므로 창 회전(`tool func rotate`)이 필요하다.
