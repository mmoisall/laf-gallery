# LAF Gallery — 커스텀 요소 확장 + 커스텀 구성 탭 계획

작성: 2026-11-07  
범위: `lib/data/settings_store.dart`, `lib/screens/settings_screen.dart`, `lib/screens/home_shell.dart`, `lib/theme.dart`, `lib/widgets/entry_view.dart`, `lib/data/reading_settings.dart`, `lib/data/folder_prefs_store.dart`

## 0. 결론

지금 커스텀 값은 `SettingsStore`와 `settings_screen.dart`에 넓게 흩어져 있고, 탭 구성·화면·탐색기·리딩·미리보기 설정이 시스템/계정 설정과 섞여 있다.

목표는 두 가지다.

1. **커스텀 요소를 늘린다** — 테마, 홈 카드, 타일/간격/모서리, 라벨, 툴바·제스처, 리더, 성능까지 약 40개 옵션 추가.
2. **별도 `Custom` 탭을 만든다** — 미리보기 중심의 “커스텀 구성” 화면. 시스템/계정/클라우드는 `Settings`에 남긴다.

핵심 원칙: **기존 동작을 기본값으로 유지**하고, 모든 신규 옵션은 `SettingsStore`에 버전 있는 형태로 저장한다.

---

## 1. 현재 커스텀 요소 인벤토리

| 영역 | 현재 존재 | 저장 위치 |
| --- | --- | --- |
| 테마 | 시스템/라이트/다크 | `SettingsStore.themeMode` |
| 언어 | 시스템/한국어/English | `appLanguage` |
| 탭 | 탭 순서·표시/숨김 | `tabOrder`, `visibleTabs` |
| 갤러리 | 열 1~24, 세로/가로, 그리드/엇갈림, 엇갈림 방식 | `galleryColumns`, `galleryAxis`, `entryViewMode`, `entryStaggerKind` |
| 밀집 탭 | 확대/바로 열기 | `denseTapAction` |
| 라벨 | 표시/시간/이름, 초, 열 임계값, 탭별 글자 크기, 밝은 배경 반전 | `photoLabel*`, `labelFont*`, `invertLabelOnBright` |
| 스크러버 | 표시 시간, 곡선, 가장자리 무시, 최소 감도 | `scrubber*` |
| 리더 | 2페이지, 여백 자르기 | `readerTwoPage`, `readerCrop` |
| 미리보기 | 장수, 자유 흐름 | `bookPreviewCount`, `previewStripFlow` |
| 폴더 | 폴더별 정렬·보기 기억, 기억 개수 | `folder_prefs_store.dart` |
| 데이터 | 캐시 MB, 네트워크 동시 수 | `thumbCacheMb`, `networkConcurrency` |
| 동작 | 뒤로가기 시 홈, 마지막 탭 | `backToHome`, `lastTabId` |

이미 많은 기능이 있으므로, “더 많이”보다 **찾기 쉽게 묶고, 미리보기로 즉시 확인**하는 것이 핵심이다.

---

## 2. 새 정보 구조

### 2-1. 탭

`AppTab`에 `custom`을 추가한다.

```
Home | Explorer | History | Favorites | Custom
```

- 기본 위치: Favorites 뒤.
- `visibleTabs`/`tabOrder` 기존 저장값과 호환. 기존 사용자에게는 `Custom`을 **기본 표시**하되, 설정에서 숨길 수 있게 한다.
- `Settings`는 상단/홈의 시스템 설정 진입점으로 유지. Custom 탭은 “보이는 방식”만 담당.

### 2-2. Custom 탭 화면

**모바일**
```
┌ Custom ─────────────────────────────┐
│ [미리보기: Home / Gallery / Reader] │
│ [프리셋: 미니멀 | 포토월 | 정보형]  │
├ 테마 · 색상                         │
│  시드 색 [●]  다크/라이트/시스템    │
│  모서리 [──●──]  밀도 [──●──]       │
├ 홈                                  │
│  카드 표시/순서 [편집]              │
│  홈 열 [2|3|4]  카드 스타일         │
├ 갤러리                              │
│  열 [1..24]  타일 비율 [원본|정사각]│
│  간격 [──●──]  여백 [──●──]         │
│  엇갈림/스크롤/스크러버             │
├ 라벨                                │
│  내용/초/글자 크기/숨김 열          │
├ 툴바 · 제스처                       │
│  버튼 편집/순서, 탭 전환, 더블탭    │
├ 리더                                │
│  배경/전환/탭 영역/2페이지          │
└ 고급 · 프리셋 관리 ------------------┘
```

**태블릿/가로**
- 좌측: 섹션 레일.
- 중앙: 옵션 목록.
- 우측: **실시간 미리보기**(Home 카드, Gallery 타일, Reader 페이지).
- 하단: `초기화`, `프리셋 저장`, `적용`(즉시 적용이 기본).

### 2-3. 기존 Settings와의 분담

Custom 탭으로 이동:
- 탭 구성, 화면(테마/열/보기), 탐색기(라벨/스크러버/밀집 탭), 폴더별 설정, 리딩, 미리보기.

Settings에 유지:
- 언어, 계정/클라우드, 네트워크/캐시, 업데이트, 정보, 데이터 백업/복원.

Settings에는 `커스텀 구성 열기` 링크만 남긴다.

---

## 3. 추가할 커스텀 요소

### 3-1. 테마/색

| 옵션 | 값 | 기본 |
| --- | --- | --- |
| 테마 모드 | 시스템/라이트/다크 | 시스템 |
| 시드 색 | 팔레트 10종 + 사용자 색 | 기존 `kSeed` |
| 다이나믹 컬러 | on/off (Android 12+) | off |
| 표면 스타일 | 플랫/글래스 | 플랫 |
| 모서리 반경 | 0~28dp | 20 |
| 밀도 | 여유/보통/촘촘 | 보통 |
| 모션 | 전체/축소/끔 | 전체 |
| 배경 | 단색/그라데이션 | 단색 |

`theme.dart`의 `kPalettes`를 실제 사용자 선택에 연결한다.

### 3-2. 홈

- 홈 카드 **표시/숨김 + 순서** (현재 12개 위젯).
- 카드 폭/높이(1칸/2칸), 카드 스타일(플랫/이미지 배경).
- 홈 열 수(2/3/4), 최대 콘텐츠 폭.
- 빠른 링크 항목 편집.
- KDE 위젯 접기/펼치기 기본값.
- 최근 알림/큐 위젯 표시 여부.

### 3-3. 갤러리/타일

| 옵션 | 값 |
| --- | --- |
| 열 | 1~24 (기존) |
| 스크롤 축 | 세로/가로 |
| 보기 | 그리드/엇갈림/자세히/간결 |
| 엇갈림 | 세로/가로/양방 |
| 타일 비율 | 원본/정사각/4:5/16:9 |
| 타일 간격 | 0~16dp |
| 바깥 여백 | 0~24dp |
| 모서리 | 0~24dp |
| 최대 폭 | 제한 없음/1200/1600 |
| 라벨 오버레이 | 없음/하단/상단/블러 |
| 스크러버 | 위치/높이/곡선/가장자리/감도 |
| 썸네일 품질 | 자동/고화질/절약 |

### 3-4. 라벨

- 내용: 없음/시간/이름/시간+이름.
- 시간 포맷, 초 표시, 사라짐 시간.
- 탭별 글자 크기(현재 갤러리/즐겨찾기만) → **홈/탐색기/히스토리까지 확장**.
- 종류별 숨김 열(폴더/책/지원/미지원) 유지.
- 배경/외곽선/불투명도, 밝은 배경 반전.
- 긴 이름 말줄임(1줄/2줄).

### 3-5. 툴바/내비/제스처

- 하단/상단 내비 위치.
- 탭 순서·표시(기존) + Custom 탭 포함.
- 툴바 버튼 **표시/순서/더보기 이동**.
- 검색/선택/정렬/보기 버튼 중 무엇을 고정할지.
- 더블탭 동작: 확대/열기/즐겨찾기.
- 롱프레스: 선택 모드/컨텍스트 메뉴.
- 스와이프: 탭 전환/뒤로가기/비활성.
- 당겨서 새로고침 on/off.

### 3-6. 리더

- 2페이지/1페이지, 여백 자르기, 맞춤(폭/화면/사용자).
- 배경(검정/회색/흰색/사용자), 페이지 간격, 전환 효과.
- 컨트롤 자동 숨김, 탭 영역(좌/우/중앙), 밝기.
- 읽기 방향(좌→우/우→좌).

### 3-7. 성능/고급

- 썸네일 캐시 MB, 네트워크 동시 수(기존).
- 미리보기 해상도/프리페치.
- 애니메이션 품질.
- 설정 JSON 내보내기/가져오기.
- 전체 초기화(확인 2단계).

---

## 4. 데이터 모델

`SettingsStore`를 유지하되, UI 구성만 `AppearanceConfig`로 묶는다.

```dart
class AppearanceConfig {
  final int version; // 1
  final String themeMode;
  final int seedPalette;
  final bool dynamicColor;
  final double cornerRadius;
  final String density;
  final GalleryConfig gallery;
  final LabelConfig labels;
  final HomeConfig home;
  final ReaderConfig reader;
  final List<String> tabOrder;
  final List<String> visibleTabs;
  // ...
}
```

- `SettingsStore`는 기존 getter/setter를 유지하고, 내부에서 `AppearanceConfig`를 읽고 쓴다.
- SharedPreferences 키는 기존 키를 그대로 사용해 **마이그레이션 없이** 읽는다. 신규 키만 `ui.*` 네임스페이스.
- `resolve()` 우선순위:
  1. 임시 미리보기
  2. 폴더별 설정
  3. 탭별 설정
  4. 프리셋
  5. 전역 기본값
- 프리셋은 `customPresets` JSON 목록. 기본 3종은 코드에 내장.

---

## 5. 구현 단계

### P0 — Custom 탭 골격 + 기존 설정 이동
- `AppTab.custom` 추가, `_tabMeta` 아이콘/라벨.
- `CustomScreen` 신규. 기존 테마/탭/갤러리/라벨/리더/미리보기 섹션을 그대로 옮긴다.
- 모바일/태블릿 레이아웃, `Settings`에는 링크만.
- 기존 키·동작·기본값 유지. 설정 화면 회귀 테스트.
- 수용: 기존 설정이 모두 Custom에서 조작 가능, 저장/재시작 후 유지, 360~1280dp 무 overflow.

### P1 — 테마/타일/홈 확장
- 시드 색/다이나믹 컬러/모서리/밀도.
- 타일 간격/여백/비율/최대 폭, 홈 카드 표시/순서.
- 라벨 탭별 확장, 툴바 버튼 편집.
- 수용: 테마·타일 변경이 즉시 미리보기와 실제 화면에 반영, 다크/라이트 대비 유지.

### P2 — 프리셋/제스처/리더/내보내기
- 3종 프리셋 + 사용자 프리셋, JSON import/export.
- 제스처/리더 시각 옵션, 애니메이션.
- 수용: 프리셋 적용/복원, 설정 초기화, 2기기에서 JSON 호환.

---

## 6. 화면 배치 제안

- `lib/screens/custom_screen.dart` 신규.
- `lib/widgets/custom_section.dart` — 공통 섹션/슬라이더/색 선택.
- `lib/widgets/custom_preview.dart` — Home/Gallery/Reader 미리보기.
- `lib/data/appearance_config.dart` — 모델/직렬화/프리셋.
- `home_shell.dart`의 `_tabMeta`와 `AppTab.all`에 `custom` 추가.
- `settings_screen.dart`의 표시 설정 섹션을 `CustomScreen`으로 추출.

### Custom 탭 내비게이션

- 모바일: 상단 가로 스크롤 섹션 칩 + 하단 `프리셋`.
- 태블릿: 좌측 섹션 리스트 + 우측 미리보기.
- 변경 즉시 적용. `되돌리기` 1회 제공(마지막 변경).
- 초기화는 확인 다이얼로그 2단계.

---

## 7. 테스트/검증

- `AppearanceConfig` round-trip, 누락 키 기본값, 버전 마이그레이션.
- 기존 `SettingsStore` 키가 그대로 읽히는지.
- Custom 탭 진입/탭 순서/숨김, 딥링크.
- 360×640, 390×844, 540×960, 720×1280, 1280×800, 1024×768.
- 다크/라이트, font scale 0.85/1.15/1.3, 가로/세로.
- 미리보기 변경이 실제 Home/Gallery/Reader에 반영되는지.
- 프리셋 적용/초기화/JSON import/export.
- `flutter analyze` 0, `flutter test` 전체 통과.

---

## 8. 리스크와 가드레일

- **옵션 과다**: 기본은 접고, 프리셋/검색/최근 변경 우선. 고급은 접힌 섹션.
- **미리보기 성능**: 변경 debounce 150ms, 실제 위젯 재사용, 큰 이미지 회피.
- **기존 사용자 설정 손실**: 기존 키 유지, 신규 키만 추가, 마이그레이션 테스트.
- **탭 혼잡**: Custom 탭은 기본 표시하되 `visibleTabs`로 숨김 허용. 모바일에서는 5탭까지.
- **접근성**: 시드 색/라벨 배경 대비 검사, 최소 대비 미달 시 경고.
- **폴더별 설정 충돌**: 우선순위 표시(전역/탭/폴더)와 “이 폴더만” 배지.
- **성능 옵션 오해**: 캐시/동시 수는 데이터 설정으로 두고 Custom에서는 읽기 전용 요약만.

---

## 9. 권장 순서

1. P0 Custom 탭 골격 + 기존 설정 이동 (동작 변경 0)
2. P1 테마/타일/홈/라벨/툴바 확장 + 미리보기
3. P2 프리셋/제스처/리더/JSON
4. 실기 9해상도 + 다크/라이트 + 글자 배율 검증
5. 문서/스크린샷 갱신
