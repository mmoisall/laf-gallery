# LAF Gallery — MuMu 실기 테스트 상태

## 2026-11-30 13:03 테마 버전 작업 (1.144.0+174, 커밋 1e26b1f)

- **다이얼로그 모서리 둥글기 슬라이더(0~36, 프리셋 기본값 토글)**: `dialogRadius` 저장(-1=프리셋 기본값). `withDialogRadius`로 `dialogTheme.shape`의 모서리만 변경(테두리 선 유지). M3 공통 기본 28(`defaultDialogRadius`). 라이트/다크 모두 적용.
- **스낵바 그림자 슬라이더(0~12dp, 프리셋 기본값 토글)**: `snackBarElevation` 저장(-1=프리셋 기본값). `withSnackBarElevation`으로 `snackBarTheme.elevation`만 변경(모양·배경색 유지). 공통 기본 6(`defaultSnackBarElevation`). 라이트/다크 모두 적용.
- **탭 라벨 크기 배율 슬라이더(70~130%, 기본 100%)**: `tabLabelScale` 저장. `withTabLabelScale`로 `tabBarTheme` 라벨 스타일 fontSize만 배율 적용하고, 커스텀 상단 탭 바(`home_shell._TabButton`) 라벨에도 배율 적용(1.0=현재 모습). 라이트/다크 모두 적용.
- 화면 설정 퀵 그리드에 프리셋 기본값 토글 2개, 슬라이더에 세 항목 추가(ko/en 문구 포함).
- 검증: `flutter test --concurrency=1` **714/714 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.


## 2026-11-30 11:00 테마 버전 작업 (1.143.0+173, 커밋 2e3f5a8)

- **칩 모서리 둥글기 슬라이더(0~28, 프리셋 기본값 토글)**: `chipRadius` 저장(-1=프리셋 기본값). `withChipRadius`로 `chipTheme.shape`의 모서리만 변경(테두리 선 유지). M3 공통 기본 8. 라이트/다크 모두 적용.
- **바텀시트 모서리 둥글기 슬라이더(0~32, 프리셋 기본값 토글)**: `bottomSheetRadius` 저장(-1=프리셋 기본값). `withBottomSheetRadius`로 `bottomSheetTheme.shape`의 모서리만 변경(테두리 선 유지). M3 공통 기본 28(`defaultBottomSheetRadius`). 라이트/다크 모두 적용.
- **내비게이션 바 그림자 슬라이더(0~8dp, 프리셋 기본값 토글)**: `navBarElevation` 저장(-1=프리셋 기본값). `withNavBarElevation`으로 `navigationBarTheme.elevation`만 변경(높이 등 나머지 유지). 라이트/다크 모두 적용.
- 화면 설정 퀵 그리드에 세 프리셋 기본값 토글, 슬라이더에 세 항목 추가(ko/en 문구 포함).
- 검증: `flutter test --concurrency=1` **710/710 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 10:52 테마 버전 작업 (1.142.0+172, 커밋 40a6873)

- **스낵바 모서리 둥글기 슬라이더(0~28, 프리셋 기본값 토글)**: `snackBarRadius` 저장(-1=프리셋 기본값). `withSnackBarRadius`로 `snackBarTheme.shape`의 모서리만 변경(테두리 선·배경색 유지). 라이트/다크 모두 적용.
- **FAB 모서리 둥글기 슬라이더(0~28, 프리셋 기본값 토글)**: `fabRadius` 저장(-1=프리셋 기본값). `withFabRadius`로 `floatingActionButtonTheme.shape`의 모서리만 변경(테두리 선 유지). M3 공통 기본 16(`defaultFabRadius`). 라이트/다크 모두 적용.
- **앱바 스크롤 그림자 슬라이더(0~8dp, 프리셋 기본값 토글)**: `appBarScrolledElevation` 저장(-1=프리셋 기본값). `withAppBarScrolledElevation`로 `appBarTheme.scrolledUnderElevation`만 변경(평상시 elevation 유지). 공통 기본 3(`defaultAppBarScrolledElevation`). 라이트/다크 모두 적용.
- 화면 설정 퀵 그리드에 세 프리셋 기본값 토글, 슬라이더에 세 항목 추가(ko/en 문구 포함).
- 검증: `flutter test --concurrency=1` **706/706 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 10:40 테마 버전 작업 (1.141.0+171, 커밋 a91baa5)

- **내비게이션 라벨 글자 크기 배율 슬라이더(70~130%, 기본 100%)**: `navLabelScale` 저장. `withNavLabelScale`로 내비게이션 바 `labelTextStyle`과 내비게이션 레일 선택/미선택 라벨 스타일의 `fontSize`만 배율 적용. 라이트/다크 모두 적용.
- **슬라이더 트랙 높이 슬라이더(2~8dp, 기본 4dp=현재 모습)**: `sliderTrackHeight` 저장. `withSliderTrackHeight`로 `sliderTheme.trackHeight`만 변경(`defaultSliderTrackHeight`=4). 라이트/다크 모두 적용.
- **카드 바깥 여백 배율 슬라이더(80~130%, 기본 100%)**: `cardMarginScale` 저장. `withCardMarginScale`로 `cardTheme.margin`(EdgeInsets)을 배율 적용, 카드 색·모양 유지(Material 기본 여백 4dp). 라이트/다크 모두 적용.
- 화면 설정 슬라이더에 세 항목 추가(ko/en 문구 포함).
- 검증: `flutter test --concurrency=1` **702/702 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 10:22 테마 버전 작업 (1.140.0+170, 커밋 178be48)

- **앱바 높이 슬라이더(48~96dp, 프리셋 기본값 토글)**: `appBarHeight` 저장(-1=프리셋 기본값). `withAppBarHeight`로 `appBarTheme.toolbarHeight`만 변경. 프리셋 기본값은 Material 기본(`defaultAppBarHeight`). 라이트/다크 모두 적용.
- **앱바 제목 크기 슬라이더(16~30sp, 프리셋 기본값 토글)**: `appBarTitleSize` 저장(-1=프리셋 기본값). `withAppBarTitleSize`로 `appBarTheme.titleTextStyle.fontSize`만 변경. 프리셋 기본은 컴팩트 19, 나머지 22(`presetAppBarTitleSize`). 라이트/다크 모두 적용.
- **카드 테두리 표시 토글(기본 꺼짐=현재 모습)**: `cardBorder` 저장. `withCardBorder`가 켜지면 카드·대화 상자 모양에 `outlineVariant` 테두리를 추가(기존 테두리 선은 유지). 라이트/다크 모두 적용.
- 화면 설정 퀵 그리드에 카드 테두리 토글, 슬라이더에 앱바 높이·앱바 제목 크기 추가(ko/en 문구 포함).
- 검증: `flutter test --concurrency=1` **698/698 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 10:09 테마 버전 작업 (1.139.0+169, 커밋 095cdce)

- **내비게이션 바 높이 슬라이더(48~96dp, 프리셋 기본값 토글)**: `navBarHeight` 저장(-1=프리셋 기본값). `withNavBarHeight`로 `navigationBarTheme.height`만 변경. 프리셋 기본 높이는 컴팩트만 64, 나머지 Material 기본 80(`presetNavBarHeight`). 라이트/다크 모두 적용.
- **버튼 모서리 둥글기 슬라이더(0~28, 기본값 토글)**: `buttonRadius` 저장(-1=기본값). `withButtonRadius`로 채움·외곽선·텍스트·엘리베이티드 버튼 모양을 통일(외곽선 테두리 선은 유지, 외곽선 버튼 기본 테두리 색은 강조 색 유지). M3 기본 20(`defaultButtonRadius`). 라이트/다크 모두 적용.
- **구분선 표시 토글(기본 켜짐=현재 모습)**: `showDividers` 저장. 꺼지면 `withDividers`가 `dividerColor`·`dividerTheme.color`를 투명으로. 라이트/다크 모두 적용.
- 화면 설정 퀵 그리드에 세 토글, 슬라이더에 앱바 높이·버튼 모서리 추가(ko/en 문구 포함).
- 검증: `flutter test --concurrency=1` **693/693 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 10:02 테마 버전 작업 (1.138.0+168, 커밋 3f5a64c)

- **강조 색 밝기(명도) 슬라이더(70~130%, 기본 100%)**: `seedLightness` 저장. `scaleSeedLightness`로 시드 색을 HSL로 변환해 명도만 배율 조정(색조·채도 유지, 1.0이면 원본 그대로 반환). 앱의 시드 계산과 프리셋 선택 시트 시드에 연동.
- **아이콘 크기 배율 슬라이더(80~130%, 기본 100%)**: `iconScale` 저장. `withIconScale`로 `iconTheme`·`primaryIconTheme` 크기를 배율 적용(나머지 테마 유지). 라이트/다크 모두 적용.
- **UI 밀도 슬라이더(-2~2, 기본 0=현재 모습)**: `density` 저장. `withDensity`로 `visualDensity` 수평·수직을 조정. 라이트/다크 모두 적용.
- 검증: `flutter test --concurrency=1` **688/688 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 09:51 테마 버전 작업 (1.137.0+167, 커밋 45b0323)

- **배경 틴트 슬라이더(0~12%, 기본 0%)**: `bgTint` 저장. `withBackgroundTint`로 스캐폴드·앱바·내비바·레일 배경만 시드 색으로 물들이고 카드·강조 색은 유지. AMOLED보다 먼저 적용해 완전한 검정은 검정 그대로 유지. 앱 라이트/다크 테마와 프리셋 선택 시트 미리보기에 모두 반영.
- **내비게이션 라벨 표시 선택(항상/선택한 항목만/숨김, 기본 항상=현재 모습)**: `NavLabelBehavior` + `withNavLabelBehavior`로 내비게이션 바 `labelBehavior`와 레일 `labelType` 변경. '항상'일 때는 레일을 건드리지 않음(확장 레일 기본 유지). 라이트/다크 모두 적용.
- **터치 효과(리플) 토글(기본 켜짐=현재 모습)**: `ripple` 저장. 꺼지면 `withRipple`이 `splashFactory`를 `NoSplash`로 교체. 라이트/다크 모두 적용.
- 화면 설정 퀵 그리드에 라벨 표시 선택·리플 토글, 슬라이더에 배경 틴트 추가(ko/en 문구 포함).
- 검증: `flutter test --concurrency=1` **682/682 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 09:40 테마 버전 작업 (1.136.0+166, 커밋 b20411d)

- **카드 그림자(입체감) 설정(0~8, 프리셋 기본값 토글)**: `cardElevation` 저장(-1=프리셋 기본값). `_withCardElevation`으로 카드·대화 상자 `elevation`만 변경(모양·테두리 유지). 프리셋 기본 그림자는 classic/compact/highContrast=0(현재 모습 유지), soft=2, vivid=4. 앱 라이트/다크 테마와 프리셋 선택 시트 미리보기(boxShadow)에 모두 반영.
- 화면 설정 퀵 그리드에 `카드 그림자 프리셋 기본값` 토글, 슬라이더(0~8) 추가(ko/en 문구 포함). 아이콘은 `Icons.shadow_outlined`가 이 Flutter 버전에 없어 `filter_none_outlined` 사용.
- 검증: `flutter test --concurrency=1` **676/676 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 09:41 테마 버전 작업 (1.135.0+165, 커밋 9a8ffd5)

- **강조 색 채도 슬라이더(40~160%, 기본 100%)**: `seedSaturation` 저장. 시드 색을 HSL로 변환해 채도만 배율 조정(`scaleSeedSaturation`, 색조·명도 유지). 앱의 라이트/다크 테마와 프리셋 선택 시트 미리보기에 모두 반영.
- **내비게이션 표시 모양 선택(알약/둥근 사각형/사각형, 기본 알약=현재 모습)**: `NavIndicatorShape` + `withNavIndicatorShape`으로 내비게이션 바·레일 인디케이터 모양 변경. 라이트/다크 모두 적용.
- 검증: `flutter test --concurrency=1` **672/672 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시.

## 2026-11-30 09:23 테마 버전 작업 (1.134.0+164, 커밋 496dc66)

- **다크 모드 완전한 검정(AMOLED)**: 설정에 `darkAmoled` 추가. 켜면 다크 테마의 배경 계열만 완전한 검정으로 바뀌고 카드·대화 상자 표면 색은 유지(프리셋/강조 색/모서리와 곂쳐 적용). 라이트 테마에는 영향 없음. `amoledDarkTheme()` 헬퍼를 `app.dart`에서 다크 테마에만 적용.
- 화면 설정 퀵 그리드에 `다크 모드 완전한 검정` 토글 추가(ko/en 문구 포함).
- 검증: `flutter test --concurrency=1` **666/666 통과**, `flutter analyze` 15건(기존 경고와 동일). MuMu 11 실기 미실시(에뮬레이터는 점검용으로만 기동, APK 설치·화면 확인 없음).

## 2026-11-13 19:18 MediaStore 원본 삭제 버그 수정 (1.126.3+156)

- **원인**: `_localPathOf`가 MediaStore 경로(`kind=media`)를 `ThumbDiskCache.put`으로 넘겼고, 캐시가 `readToCache`가 돌려준 **실제 사진 경로를 캐시로 rename/delete**. 메인갤러리·미디어탐색기에서 사진이 사라진 원인.
- **수정**: MediaStore 경로는 원본을 직접 사용(캐시 이동 없음). `ThumbDiskCache.put`은 원본을 절대 지우지 않고 복사만 수행. 시작 시 이전 버전이 옮긴 원본을 캐시에서 복구.
- 검증: `flutter test --concurrency=1` **637/637**, `flutter analyze` 15건(전부 기존 경고).
- 릴리즈: `1.126.3+156` APK, GitHub `v1.126.3`.

## 2026-11-13 16:24 APK 런처 아이콘 (1.126.2+155)

- APK 타일에 `PackageManager`로 런처 아이콘을 추출해 표시. 아이콘이 없거나 깨진 APK는 기존 `APK` 라벨 타일로 폴백.
- 아이콘 추출은 네이티브 백그라운드 스레드 + Dart 메모리 캐시. 304MB APK도 manifest/리소스만 읽는다.
- 검증: `flutter test --concurrency=1` **635/635**, `flutter analyze` 15건(전부 기존 경고).
- 릴리즈: `1.126.2+155` APK, GitHub `v1.126.2`.

## 2026-11-13 16:08 APK 진입 크래시 수정 (1.126.1+154)

- 원인: 타일 라벨 대비(`LabelContrast`)가 이미지 여부를 확인하지 않고 모든 파일 경로를 `ImageDescriptor`로 디코드 시도. Download 폴더의 304MB `KakaoTalk-*.apk`를 이미지로 읽다가 OOM/네이티브 크래시.
- 수정: `LabelContrast`는 이미지(`.jpg/.png/...` 또는 표지 캐시 `.img`)만 디코드. `EntryItem.thumbPath`도 `FileKind.image`에만 설정.
- 검증: `flutter test test/label_contrast_test.dart test/device_gallery_open_test.dart` 9/9 통과.
- 릴리즈: `1.126.1+154` APK, GitHub `v1.126.1`.

## 2026-11-13 15:26 기기 사진 갤러리 통합 (1.126.0+153)

- 메인갤러리·앨범·미디어 탐색기를 `GalleryModeScreen` + `MediaStoreFsSource`로 통일. 기기 사진은 사진·동영상 권한만 요청하고 전체 파일 접근은 요구하지 않는다.
- 기기 사진 전용 `GalleryScreen`을 제거하고 열기 경로를 단순화. 사진 목록은 `canMutate=false`로 이름 변경·삭제·폴더 만들기를 비활성화.
- 검증: `flutter test --concurrency=1` **632/632**, `flutter analyze` 15건(전부 기존 경고, 변경 파일 0).
- 릴리즈: `1.126.0+153` release APK 빌드, GitHub `v1.126.0` 배포.

## 2026-11-13 11:15 Settings 정리·갤러리 탭 (1.125.0+152)

- Settings에서 다른 탭과 중복되는 `커스텀 탭` 카드와 갤러리 제어를 제거. `화면·테마 / 탭 구성 / 갤러리·라벨 / 폴더·미리보기 / 리더·동영상`만 유지.
- `갤러리·라벨`을 **그리드 / 라벨 / 스크롤** 3탭 화면으로 분리. 그리드(열·보기·정렬·탭 동작), 라벨(반전·탭별 크기·사진 라벨·숨김 열), 스크롤(방향·스크러버)을 각각 배치.
- `미리보기를 자유롭게 흐르기`를 Settings에서 제거하고, 책/폴더 미리보기 우상단 `⋮` 메뉴로 이동.
- 설정 퀵 카드 2열·`i` 설명 유지. 탭 구성의 표시 토글은 눈 아이콘 버튼으로 변경.
- 검증: `flutter test --concurrency=1` **640/640**, MuMu 11에 `1.125.0+152` 설치·실행. 설정/갤러리 탭 화면 실기 확인.

## 2026-11-13 09:06 Custom=개인 대시보드 / Settings=퀵 카드 (1.124.0+151)

- **정정**: 1.123의 `홈/탭/갤러리 구성 보드`는 사용자 의도와 달랐다. Custom 탭은 **그 탭 자체에 내 바로가기를 추가·정렬하는 개인 대시보드**로 교체.
- **Custom 탭**: 빈 상태 → `항목 추가`(즐겨찾기/히스토리/앨범/라이브러리 + 즐겨찾기 폴더·파일 바로가기). 카드 탭으로 열기, 편집 모드에서 드래그 정렬·삭제, `customTabItems` JSON 저장.
- **Settings 빠른 설정**: 6개 2열 퀵 카드(언어/그 외 파일 기록/밝은 배경 반전/탭별 라벨/외부 미리보기/미리보기 흐름). 카드 탭=토글·선택 시트, 설명은 `i` 버튼.
- **표시 설정**: 화면·테마/갤러리·라벨/폴더·미리보기/리더·동영상/커스텀 탭을 2열 카드로. 테마·리더·동영상·미리보기의 토글/드롭다운도 카드형으로 전환, 슬라이더는 유지.
- 검증: `flutter test --concurrency=1` **640/640**, 변경 파일 `flutter analyze` 0.
- 실기: `1.124.0+151` MuMu 11 설치·실행, 설정 퀵 카드·Custom 빈 상태/추가 시트/카드 확인.

## 2026-11-13 01:33 Custom 구성 보드 / Settings 분류 허브 (1.123.0+150)

> 1.124에서 Custom은 개인 대시보드로 교체됨(위 09:06). 이 항목은 기록용.

- **Custom 탭**: 설정 목록이 아니라 `홈 / 탭 / 갤러리` 구성 보드. 홈 카드 표시/숨김·순서, 탭 표시/순서, 갤러리 보기/열/스크롤/라벨/타일 모양을 미리보기와 함께 직접 조절.
- **홈 구성 저장**: `homeOrder`/`homeHidden` 추가(prefs), HomeScreen이 즉시 반영. 최소 1장은 남기고 `초기화` 지원.
- **Settings**: `빠른 설정` + `표시 설정`(화면·테마 / 갤러리·라벨 / 폴더·미리보기 / 리더·동영상) + `저장공간`으로 분류. 표시 설정 링크는 해당 섹션만 여는 상세 화면(`DisplaySettingsScreen`)으로 이동.
- 기존 Custom 설정 화면은 `DisplaySettingsScreen`으로 이동. `SettingsSurfaceCard`가 ListTile 잉크 표면을 제공하도록 수정.
- 검증: `flutter test --concurrency=1` **638/638 통과**, 변경 파일 `flutter analyze` 0(기존 lib 경고 12건 유지).
- 실기: MuMu 11에 `1.123.0+150` 설치·실행, Custom 3보드와 Settings 분류 화면 확인.

## 2026-11-13 00:38 1.122.0+149 빌드·설치 (MuMu 11)

- 릴리스 APK 빌드(87.3MB) 후 `adb -s 127.0.0.1:16736 install -r` 성공. 앱 강제 종료 후 재실행.
- 설치 확인: `versionName 1.122.0`, `versionCode 149`; 설정 화면 표기 `LAF Gallery · 1.122.0`.
- 실기 확인: Custom 앱바가 상단 탭 바 아래에 표시되고, 테마 드롭다운이 `시스템`으로 통일됨. Settings 퀵카드/720dp 폭 정상.
- 이전 `1.121.0+148` 대비 사용자 설정은 `install -r`로 보존.

## 2026-11-13 00:15 Custom 탭 P2 정리 (완료, 위젯 검증)

- Custom AppBar가 셸 상단 탭 바 높이(`ShellInsets`)를 존중하도록 수정. 탭 바에 제목이 가리지 않음.
- 중복 `스크롤 방향` 행 제거, 테마 표기를 `시스템`으로 통일, `갤러리 행/열 개수`→`갤러리 열 개수`·부제 `N열`로 정리.
- 좁은 폭에서 탭 라벨/`기본 화면` 제목이 단어 중간에서 줄바꿈하지 않도록 1줄 ellipsis 처리.
- 확장 폭 2단의 오른쪽 옵션 목록을 720dp로 제한(바깥 941dp 중앙 정렬).
- 검증: `flutter test test/custom_screen_test.dart` 13/13, `test/settings_screen_test.dart` 5/5 통과. 변경 파일 `flutter analyze` 0.
- 실기 미검증: MuMu 미가동. `adaptive_shell_test` 2건은 11-11 홈 카드 개편으로 `Card` Finder가 낡아 실패(이번 변경과 무관).

## 2026-11-12 21:30 화면비 매트릭스 재개 시도 (블로커, 미실행)

- `adb devices` 빈 목록, MuMu 프로세스(`MuMuManager`/`MuMuNxDevice`)·`127.0.0.1:16xxx` 리스너 없음.
- 지침대로 에뮬레이터 신규 기동 안 함 → 화면비 매트릭스 테스트 0건 실행.
- 다음: MuMu instance 11 기동 + `adb connect 127.0.0.1:16736` 확인 후 `docs/UI_IMPROVEMENTS.md` 6.3 표의 9해상도 재측정.
- 코드/문서/설정 변경 없음.

## 2026-11-08 동영상 플레이어 P1 (완료, 실제 재생 미검증)

- 구현: `VideoPositionStore`(`videoPos:<path>` ms; pause/dispose/영상 전환/5초 간격 저장, 5초~95%만 이어보기), `SettingsStore` 동영상 기본값 9종 + prefs 영속화, 완료 시 자동 다음 재생(한 영상 반복이 켜지면 동작 안 함), 잠자기 타이머(끔/15/30/60분, 만료 pause+SnackBar, dispose/전환 시 취소), 유틸리티 메뉴(다른 앱/경로 복사/정보/공유), 더블탭 초·자동 숨김 초·길게 2배속 설정화, Custom `동영상` 섹션(`custom_video_*` 키).
- 검증: `flutter analyze lib` 새 오류 0(기존 warning/info 12건 유지). `test/video_position_store_test.dart`(신규 6건), `test/custom_screen_test.dart`(16건, 309~1280 폭 overflow 포함), `test/reading_mode_test.dart`(기본값 적용 포함), `test/reading_settings_test.dart` 통과.
- 전체 `flutter test`: 병렬 실행에서 `gallery_mode` 4건이 부하 의존으로 흔들렸으나, `--concurrency=1` 직렬 실행 **620/620 통과**. `reading_*` 14건은 `SettingsStore.instanceOrNull` 가드로 수정 완료.
- 실제 재생 미검증: 에뮬레이터 미가동으로 `VideoPlayerController.initialize`/재생/완료 감지→다음 페이지 자동 재생/잠자기 만료 pause/공유 시트/화면 채우기는 실기기에서 확인하지 못했다. 저장·복원 규칙, 설정 저장·적용, 다음 인덱스 판정은 단위/위젯 테스트로 검증.
- 보존: Custom 탭 숨김 복구, 리더 기본값, `lastTabId`, `EntryView` ClipRect 변경 없음. 사용자 미디어/설정 파일 미변경(테스트는 mock prefs/temp 파일만 사용).

## 2026-11-07 Custom 탭 실기 QA (완료, 코드 수정 없음)

- 릴리스 `1.121.0+148` 빌드·설치 후 MuMu instance 11에서 Custom 탭 전체 기능을 조작.
  논리 309×549~1280×800, 라이트/다크, 글자 1.0/1.15/1.3.
- 결과: **P0 0 / P1 4 / P2 10**. 매트릭스 PASS 5 + 폭 기준 대체검증 2(가로 1024·1280은 MuMu 회전 제약).
- P1: 숨긴 탭 앱 내 복구 불가, 리더 `2페이지`·`여백 자르기` 설정 무효(소비처 0),
  `마지막 탭으로 시작`이 dispose에서만 저장되어 실사용 미동작, 엇갈림 양방 라벨 겹침.
- P2: 중복 `스크롤 방향` 행, Custom AppBar가 탭 바에 가려짐, 테마/열 단위 표기 불일치,
  309dp 단어 중간 줄바꿈, 12/24열 라벨 잘림, 1.3배 미지원(1.15 클램프), 타일 비율/간격/여백 옵션 부재 등.
- 리포트: `docs/CUSTOM_QA_REPORT.md` · 증거: `docs/test_evidence/custom-qa-2026-11-07/`
- 원복: prefs 원본 복원, `wm size/density reset`(540×960@220), font_scale 1.0,
  `root_permission=false`, VM 종료. 테스트 미디어(`qa_comic*.cbz`) 삭제.
- 검증: 코드 수정 0건, `flutter analyze` 18건(전부 기존 test 경고). 릴리스 APK 스모크 통과.

## 2026-11-07 책 갤러리 계층화 (완료, 실기 미검증)

- 갤러리모드의 책 파일은 `BookGalleryScreen`으로 직접 열고, 아카이브 경로와 PDF 100페이지 단위로 폴더 탐색한다. `startPage`는 해당 묶음을 열어 페이지를 표시한다.
- 확인: 변경 파일 `flutter analyze` 0건, 전체 `flutter test` 602건 통과.
- 실제 앱 빌드·실기 테스트는 요청 범위에서 제외. 테스트 미디어는 임시 폴더 사용; 사용자 미디어·설정은 변경하지 않음.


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

## 2026-11-08 Custom QA P1 수정

- 숨긴 탭을 Custom 목록에 흐리게 남겨 스위치로 복구 가능하게 함(`tabOrder` 전체 순회). 회귀 테스트 추가.
- `readerTwoPage`/`readerCrop`을 저장값 없는 새 콘텐츠에만 기본값으로 적용. 콘텐츠별 저장값은 보존. 회귀 테스트 추가.
- `lastTabId`를 탭 선택/스와이프 즉시 저장(강제 종료 대비).
- 모자이크 타일 본체를 `ClipRect`로 잘라 라벨이 이웃 타일 밖으로 새지 않게 함.
- `flutter analyze lib`: 새 오류 0(기존 경고 12). 관련 테스트 `custom_screen_test`/`reading_mode_test`/`entry_view_*` **66건 통과**.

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
