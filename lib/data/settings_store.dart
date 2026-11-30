import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/material.dart';

import 'app_text.dart';
import 'home_cards.dart';
import 'local_sort.dart';

import '../theme.dart';

import 'package:shared_preferences/shared_preferences.dart';

/// How photos are ordered and grouped in the gallery timeline.
enum PhotoSort {
  createdNewest,
  createdOldest,
  modifiedNewest,
  modifiedOldest,
  nameAsc,
}

enum GalleryAxis { vertical, horizontal }

enum PhotoLabel { none, time, name }

/// 12·24열 밀집 배치에서 사진을 탭했을 때의 동작.
enum DenseTapAction { zoomIn, openNow }

/// 앨범·라이브러리·탐색기·히스토리·즐겨찾기 목록의 보기 방식.
///
/// [detail]·[compact]는 줌으로만 들어가는 상태라 사용자가 직접 고르지 않는다.
enum EntryViewMode { grid, staggered, detail, compact }

/// 엇갈림(스태거드) 배치 방식.
enum StaggerKind {
  /// 세로로 흐르는 물결(열마다 높이가 다름).
  vertical,

  /// 가로로 흐르는 물결(행마다 높이가 다름).
  horizontal,

  /// 양방(가로·세로가 섞인 모자이크).
  both,
}

/// 탐색기 탭을 직접 열었을 때 보여줄 기본 화면.
enum ExplorerRootMode {
  /// 내장 저장소 루트(폴더/파일을 블록으로).
  localRoot,

  /// 기기 사진 전체.
  devicePhotos,

  /// 마지막에 보던 위치.
  lastView,
}

/// 하단 탭 식별자.
class AppTab {
  static const String home = 'home';
  static const String explorer = 'explorer';
  static const String history = 'history';
  static const String favorites = 'favorites';

  /// 보이는 방식(테마·탭·갤러리·라벨·리더·미리보기)을 모은 커스텀 구성 탭.
  static const String custom = 'custom';

  static const List<String> all = <String>[
    home,
    explorer,
    history,
    favorites,
    custom,
  ];
}

/// App-wide user preferences (theme, gallery layout, reader defaults).
class SettingsStore extends ChangeNotifier {
  SettingsStore._();

  /// 갤러리에서 선택할 수 있는 열 개수 후보.
  static const List<int> galleryColumnOptions = <int>[
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    12,
    24,
  ];

  /// 동영상 더블탭 이동 초 후보.
  static const List<int> videoSeekOptions = <int>[5, 10, 30];

  /// 동영상 배속 후보(플레이어 메뉴와 같은 값).
  static const List<double> videoSpeedOptions = <double>[
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    2.0,
  ];

  static SettingsStore? _instance;

  static SettingsStore get instance {
    final SettingsStore? i = _instance;
    if (i == null) {
      throw StateError('SettingsStore.init() must be awaited before use');
    }
    return i;
  }

  /// 아직 초기화되지 않았을 수 있는 화면/테스트용. 없으면 null.
  static SettingsStore? get instanceOrNull => _instance;

  ThemeMode _themeMode = ThemeMode.system;

  /// 테마 프리셋(색·글자·컴포넌트 모양 묶음). 기본은 현재 모습 보존.
  AppThemePreset _themePreset = AppThemePreset.classic;

  /// 강조 색(시드) 인덱스. 0이 기본이며 현재 모습 보존.
  int _themeSeed = 0;

  /// 앱 전체 글자 크기 배율(1.0 = 기본). 시스템 글자 크기에 곱해 적용한다.
  double _uiTextScale = 1;

  /// 테마 전환 애니메이션(밝기·스타일·강조 색 변경을 부드럽게 보간). 기본 꺼짐.
  bool _themeAnimation = false;

  /// 카드·대화 상자·바텀시트 모서리 둥글기(0~28). -1이면 테마 프리셋 기본값을 따른다.
  double _cardRadius = -1;

  /// 카드·대화 상자 그림자 크기(0~8). -1이면 테마 프리셋 기본값을 따른다.
  double _cardElevation = -1;

  /// 다크 모드에서 배경을 완전한 검정(AMOLED)으로 쓸지 여부. 기본 꺼짐.
  bool _darkAmoled = false;

  /// 강조 색(시드) 채도 배율(0.4~1.6). 1.0이 기본(원래 색).
  double _seedSaturation = 1;

  /// 내비게이션 바·레일 인디케이터 모양([NavIndicatorShape] 인덱스). 0=알약.
  int _navIndicator = 0;

  /// 내비게이션(탭 바·레일) 라벨 표시 방식([NavLabelBehavior] 인덱스). 0=항상(현재 모습).
  int _navLabel = 0;

  /// 배경을 강조 색으로 물들이는 정도(0~0.12). 0이 기본(현재 모습).
  double _bgTint = 0;

  /// 터치 스플래시(리플) 효과 사용 여부. 기본 켜짐(현재 모습).
  bool _ripple = true;

  /// 강조 색의 명도(밝기) 배율(0.7~1.3). 1.0이 기본(현재 모습).
  double _seedLightness = 1;

  /// 아이콘 크기 배율(0.8~1.3). 1.0이 기본(현재 모습).
  double _iconScale = 1;

  /// UI 밀도(VisualDensity 수평·수직, -2~2). 0이 기본(현재 모습).
  double _density = 0;

  /// 내비게이션 바 높이(-1 = 프리셋 기본값, 56~96).
  double _navBarHeight = -1;

  /// 버튼 모서리 둥글기(-1 = 기본값, 0~28).
  double _buttonRadius = -1;

  /// 구분선 표시 여부. 기본 켜짐(현재 모습).
  bool _showDividers = true;

  /// 앱 바 높이(-1 = 프리셋 기본값, 48~96).
  double _appBarHeight = -1;

  /// 앱 바 제목 글자 크기(-1 = 프리셋 기본값, 16~30).
  double _appBarTitleSize = -1;

  /// 카드 테두리 표시 여부. 기본 꺼짐(현재 모습).
  bool _cardBorder = false;

  /// 내비게이션 라벨 글자 크기 배율(0.7~1.3). 1.0이 기본(현재 모습).
  double _navLabelScale = 1;

  /// 상단 탭 바 라벨 글자 크기 배율(0.7~1.3). 1.0이 기본(현재 모습).
  double _tabLabelScale = 1;

  /// 슬라이더 트랙 높이(2~8dp). 4가 기본(현재 모습).
  double _sliderTrackHeight = 4;

  /// 카드 바깥 여백 배율(0.8~1.3). 1.0이 기본(현재 모습).
  double _cardMarginScale = 1;

  /// 스낵바 모서리 둥글기(0~28). -1이면 프리셋 기본값(현재 모습).
  double _snackBarRadius = -1;

  /// FAB 모서리 둥글기(0~28). -1이면 프리셋 기본값(현재 모습).
  double _fabRadius = -1;

  /// 앱바 스크롤 시 그림자(0~8dp). -1이면 프리셋 기본값(현재 모습).
  double _appBarScrolledElevation = -1;

  /// 칩 모서리 둥글기(0~28). -1이면 프리셋 기본값(현재 모습).
  double _chipRadius = -1;

  /// 바텀시트 모서리 둥글기(0~32). -1이면 프리셋 기본값(현재 모습).
  double _bottomSheetRadius = -1;

  /// 내비게이션 바 그림자(0~8dp). -1이면 프리셋 기본값(현재 모습).
  double _navBarElevation = -1;

  /// 다이얼로그 모서리 둥글기(0~36). -1이면 프리셋 기본값(현재 모습).
  double _dialogRadius = -1;

  /// 스낵바 그림자(0~12dp). -1이면 프리셋 기본값(현재 모습).
  double _snackBarElevation = -1;

  /// 앱 표시 언어(시스템 따름 / 한국어 / English).
  AppLanguage _appLanguage = AppLanguage.system;
  int _galleryColumns = 4;
  GalleryAxis _galleryAxis = GalleryAxis.vertical;
  bool _readerTwoPage = false;
  bool _readerCrop = false;

  // 동영상 플레이어 기본값. 플레이어를 열 때 한 번 읽고, 세션 중 바꾼 값은
  // 그 화면 안에서만 유지한다(새로 열면 다시 이 값에서 시작).
  int _videoSeekSeconds = 10;
  double _videoDefaultSpeed = 1.0;
  int _videoAutoHideSeconds = 3;
  bool _videoHold2x = true;
  bool _videoResume = true;
  bool _videoAutoplayNext = false;
  bool _videoLoop = false;
  bool _videoMuted = false;
  bool _videoFill = false;

  /// 책 미리보기 화면에서 보여줄 다음 페이지 수(1~8).
  int _bookPreviewCount = 3;

  /// 외부 앱에서 연 책을 미리보기로 열지 여부.
  /// 기본 false = 리딩모드, true = 기존 미리보기 화면(옵트인).
  bool _externalBookPreview = false;

  /// 리딩모드로 연 단일 파일(그 외 파일)도 히스토리에 기록할지.
  bool _recordOtherFiles = false;
  PhotoSort _photoSort = PhotoSort.createdNewest;
  Set<String> _galleryAlbumIds = <String>{};
  String _fsMode = ''; // '' | 'saf' | 'direct'
  String _safUri = '';
  String _safName = '';
  PhotoLabel _photoLabel = PhotoLabel.time;
  PhotoLabel _photoLabelLast = PhotoLabel.time;
  int _photoLabelSeconds = 2;
  int _photoLabelMinColumns =
      0; // 0 = every density, N = show at N columns and above
  int _scrubberHandleSeconds = 2;

  /// 미리보기 스트립을 자유롭게 흐르게 할지(끄면 항목에 붙는다).
  bool _previewStripFlow = true;
  int _scrubberEdgeZonePercent = 15;

  /// 스크러버 감도 곡선(0=지수, 1=제곱, 2=세제곱).
  int _scrubberCurveIndex = 0;

  /// 가장자리 고정 구간을 무시하고 화면 전체 폭에 곡선을 펴는가.
  bool _scrubberIgnoreEdgeZone = false;
  double _scrubberMinSensitivityPercent = 0.01;
  DenseTapAction _denseTapAction = DenseTapAction.zoomIn;
  EntryViewMode _entryViewMode = EntryViewMode.grid;
  int _entryColumns = 4;

  /// 엇갈림 배치 방식.
  StaggerKind _entryStaggerKind = StaggerKind.vertical;

  /// 줌으로 자세히/간결에 들어가기 전의 타일 보기 방식(되돌아올 때 복원).
  EntryViewMode _lastTileMode = EntryViewMode.grid;

  /// 폴더 기록이 없을 때 쓰는 전역 기본 정렬 기준.
  LocalSortBy _gallerySortBy = LocalSortBy.name;

  /// 폴더 기록이 없을 때 쓰는 전역 기본 정렬 방향(오름차순).
  bool _gallerySortAsc = true;

  /// 폴더별 설정을 기억하는 개수 상한(50~2000).
  int _folderPrefsLimit = 300;

  ExplorerRootMode _explorerRootMode = ExplorerRootMode.localRoot;

  /// 갤러리모드에서 폴더와 파일 영역을 나눠 보여줄지.
  bool _gallerySplitFolders = true;

  /// 종류별로 이름 라벨을 감출 줌 단계(열 수). 0 = 감추지 않음.
  ///
  /// - folder: 폴더
  /// - book: 책파일·텍스트
  /// - supported: 앱에서 열 수 있는 파일(사진·동영상 등)
  /// - unsupported: 그 밖의 파일(연결프로그램으로 넘기는 것)
  /// 네트워크에서 동시에 받아올 파일 수(2~12).
  int _networkConcurrency = 8;

  /// 네트워크 캐시 상한(MB, 50~2000).
  int _thumbCacheMb = 200;

  /// 네이티브 로그인(`google_sign_in`)에 넘기는 **웹 애플리케이션** OAuth
  /// 클라이언트 ID(`serverClientId`).
  ///
  /// 안드로이드는 이 값이 없으면 계정 선택창 흐름이 서버 클라이언트 ID를
  /// 요구하며 실패한다. 비어 있으면 네이티브 대신 루프백 폴백을 쓴다.
  String _gdriveServerClientId = '';

  /// 네이티브(계정 선택창) 로그인으로 연결돼 있는가.
  ///
  /// 루프백(브라우저) 연결은 [gdriveRefreshToken]으로 판단하므로 이 값은
  /// 네이티브 경로에만 쓴다.
  bool _gdriveNative = false;

  /// Google Drive 설치형 앱(loopback) OAuth 클라이언트 ID.
  ///
  /// 사용자가 클라우드 콘솔에서 만든 '데스크톱 앱' 클라이언트의 ID다.
  String _gdriveClientId = '';

  /// OAuth 클라이언트 시크릿.
  ///
  /// **평문**으로 [SharedPreferences]에 저장한다(다른 네트워크 자격 증명과
  /// 같은 수준 — 별도 파일/암호화 없음).
  String _gdriveClientSecret = '';

  /// OAuth 리프레시 토큰. **평문**으로 저장한다(연결 해제 시 지운다).
  String _gdriveRefreshToken = '';

  /// 연결된 Google 계정(표시용 이메일/이름). 연결 전이면 ''.
  String _gdriveAccount = '';

  /// MEGA 세션 ID(base64url). 계정 모드에서 로그인을 재사용한다.
  String _megaSessionId = '';

  /// MEGA 마스터 키(base64url, 16바이트). 노드 키/속성 복호에 쓴다.
  ///
  /// Google Drive의 리프레시 토큰처럼 **평문**으로 저장한다(다른 네트워크
  /// 자격 증명과 같은 수준).
  String _megaMasterKey = '';

  /// 위 세션을 만든 MEGA 이메일. 이메일이 일치할 때만 재사용한다.
  String _megaSessionEmail = '';

  /// 다른 탭에서 더 뒤로 갈 곳이 없으면 홈 탭으로 돌아간다(기본 켜짐).
  bool _backToHome = true;

  /// 라벨 글자 크기 배율(1.0 = 기본). 탭마다 따로 조절할 수도 있다.
  double _labelFontScale = 1;
  double _labelFontScaleGallery = 1;
  double _labelFontScaleFavorites = 1;
  bool _labelFontPerTab = false;

  int _labelMinColumnsFolder = 0;
  int _labelMinColumnsBook = 0;
  int _labelMinColumnsSupported = 0;
  int _labelMinColumnsUnsupported = 0;

  /// 라벨 배경이 밝으면 글자색을 뒤집어 쓸지(옵션).
  bool _invertLabelOnBright = false;

  /// 갤러리모드에서 사진·동영상 타일의 이름 라벨을 켤지(하단 툴바 토글).
  bool _galleryContentLabels = true;

  /// 타일 모양을 항목의 원본 비율에 따라 바꿀지(하단 툴바 토글).
  ///
  /// null이면 자동(보기 방식 기본값)이다.
  bool? _galleryAspectTiles;
  List<String> _explorerLastPathIds = <String>[];
  List<String> _explorerLastPathNames = <String>[];
  String _explorerLastRootId = ''; // 로컬 소스 루트 id(선택)
  double _explorerLastScroll = 0;

  List<String> _tabOrder = <String>[...AppTab.all];
  Set<String> _hiddenTabs = <String>{};
  String _startTabId = AppTab.home;
  bool _startWithLastTab = false;
  String _lastTabId = AppTab.home;

  List<String> _homeOrder = <String>[...HomeCardId.all];
  Set<String> _homeHidden = <String>{};

  ThemeMode get themeMode => _themeMode;

  /// 테마 프리셋.
  AppThemePreset get themePreset => _themePreset;

  /// 강조 색(시드) 인덱스([kSeedColors] 기준).
  int get themeSeed => _themeSeed;

  /// 앱 전체 글자 크기 배율([setUiTextScale]로 조절).
  double get uiTextScale => _uiTextScale;

  /// 테마 전환 애니메이션 사용 여부.
  bool get themeAnimation => _themeAnimation;

  /// 카드 모서리 둥글기([setCardRadius]로 조절). -1이면 프리셋 기본값.
  double get cardRadius => _cardRadius;

  /// 카드·대화 상자 그림자 크기([setCardElevation]로 조절). -1이면 프리셋 기본값.
  double get cardElevation => _cardElevation;

  /// 다크 모드 완전한 검정(AMOLED) 배경 사용 여부.
  bool get darkAmoled => _darkAmoled;

  /// 강조 색 채도 배율([setSeedSaturation]로 조절). 1.0이면 원래 색.
  double get seedSaturation => _seedSaturation;

  /// 내비게이션 바·레일 인디케이터 모양.
  NavIndicatorShape get navIndicatorShape {
    final int len = NavIndicatorShape.values.length;
    return NavIndicatorShape.values[(_navIndicator < 0 || _navIndicator >= len)
        ? 0
        : _navIndicator];
  }

  /// 내비게이션(탭 바·레일) 라벨 표시 방식.
  NavLabelBehavior get navLabelBehavior {
    final int len = NavLabelBehavior.values.length;
    return NavLabelBehavior.values[(_navLabel < 0 || _navLabel >= len)
        ? 0
        : _navLabel];
  }

  /// 배경 틴트(강조 색 물들이기) 정도([setBgTint]로 조절). 0이면 원래 배경.
  double get bgTint => _bgTint;

  /// 터치 스플래시(리플) 효과 사용 여부.
  bool get ripple => _ripple;

  /// 강조 색 명도(밝기) 배율([setSeedLightness]로 조절). 1.0이면 원래 색.
  double get seedLightness => _seedLightness;

  /// 아이콘 크기 배율([setIconScale]로 조절). 1.0이면 원래 크기.
  double get iconScale => _iconScale;

  /// UI 밀도(-2~2, [setDensity]로 조절). 0이면 현재 모습.
  double get density => _density;

  /// 내비게이션 바 높이(-1이면 프리셋 기본값).
  double get navBarHeight => _navBarHeight;

  /// 버튼 모서리 둥글기(-1이면 기본값).
  double get buttonRadius => _buttonRadius;

  /// 구분선 표시 여부.
  bool get showDividers => _showDividers;

  /// 앱 바 높이(-1이면 프리셋 기본값).
  double get appBarHeight => _appBarHeight;

  /// 앱 바 제목 글자 크기(-1이면 프리셋 기본값).
  double get appBarTitleSize => _appBarTitleSize;

  /// 카드 테두리 표시 여부.
  bool get cardBorder => _cardBorder;

  /// 내비게이션 라벨 글자 크기 배율([setNavLabelScale]로 조절). 1.0이면 원래 크기.
  double get navLabelScale => _navLabelScale;

  /// 상단 탭 바 라벨 글자 크기 배율([setTabLabelScale]로 조절). 1.0이면 원래 크기.
  double get tabLabelScale => _tabLabelScale;

  /// 슬라이더 트랙 높이([setSliderTrackHeight]로 조절). 4가 기본.
  double get sliderTrackHeight => _sliderTrackHeight;

  /// 카드 여백 배율([setCardMarginScale]로 조절). 1.0이면 원래 여백.
  double get cardMarginScale => _cardMarginScale;

  /// 스낵바 모서리 둥글기(-1=프리셋 기본값).
  double get snackBarRadius => _snackBarRadius;

  /// FAB 모서리 둥글기(-1=프리셋 기본값).
  double get fabRadius => _fabRadius;

  /// 앱바 스크롤 시 그림자(-1=프리셋 기본값).
  double get appBarScrolledElevation => _appBarScrolledElevation;

  /// 칩 모서리 둥글기(-1=프리셋 기본값).
  double get chipRadius => _chipRadius;

  /// 바텀시트 모서리 둥글기(-1=프리셋 기본값).
  double get bottomSheetRadius => _bottomSheetRadius;

  /// 내비게이션 바 그림자(-1=프리셋 기본값).
  double get navBarElevation => _navBarElevation;

  /// 다이얼로그 모서리 둥글기(-1=프리셋 기본값).
  double get dialogRadius => _dialogRadius;

  /// 스낵바 그림자(-1=프리셋 기본값).
  double get snackBarElevation => _snackBarElevation;

  AppLanguage get appLanguage => _appLanguage;

  void setAppLanguage(AppLanguage v) {
    if (_appLanguage == v) return;
    _appLanguage = v;
    _persist();
    notifyListeners();
  }

  int get galleryColumns => _galleryColumns;
  GalleryAxis get galleryAxis => _galleryAxis;
  bool get readerTwoPage => _readerTwoPage;
  bool get readerCrop => _readerCrop;

  int get videoSeekSeconds => _videoSeekSeconds;
  double get videoDefaultSpeed => _videoDefaultSpeed;

  /// 컨트롤 자동 숨김 시간(초). 0이면 숨기지 않는다.
  int get videoAutoHideSeconds => _videoAutoHideSeconds;
  bool get videoHold2x => _videoHold2x;
  bool get videoResume => _videoResume;
  bool get videoAutoplayNext => _videoAutoplayNext;
  bool get videoLoop => _videoLoop;
  bool get videoMuted => _videoMuted;
  bool get videoFill => _videoFill;

  /// 책 미리보기에서 함께 보여줄 다음 페이지 수(1~8).
  int get bookPreviewCount => _bookPreviewCount;

  /// 외부 앱에서 연 책을 미리보기로 열지 여부(기본 false = 리딩모드).
  bool get externalBookPreview => _externalBookPreview;
  bool get recordOtherFiles => _recordOtherFiles;
  PhotoSort get photoSort => _photoSort;

  /// Album ids the gallery loads from. Empty = every photo (the "all" path).
  Set<String> get galleryAlbumIds => _galleryAlbumIds;
  String get fsMode => _fsMode;
  String get safUri => _safUri;
  String get safName => _safName;

  PhotoLabel get photoLabel => _photoLabel;
  int get photoLabelSeconds => _photoLabelSeconds;

  /// Minimum gallery columns at which photo labels appear. 0 shows them at all densities.
  int get photoLabelMinColumns => _photoLabelMinColumns;
  int get scrubberHandleSeconds => _scrubberHandleSeconds;
  int get scrubberEdgeZonePercent => _scrubberEdgeZonePercent;

  /// 스크러버 감도 곡선(0=지수, 1=제곱, 2=세제곱).
  int get scrubberCurveIndex => _scrubberCurveIndex;

  /// 가장자리 고정 구간을 무시하는가.
  bool get scrubberIgnoreEdgeZone => _scrubberIgnoreEdgeZone;
  double get scrubberMinSensitivityPercent => _scrubberMinSensitivityPercent;
  DenseTapAction get denseTapAction => _denseTapAction;
  EntryViewMode get entryViewMode => _entryViewMode;
  int get entryColumns => _entryColumns;

  /// 엇갈림 배치 방식.
  StaggerKind get entryStaggerKind => _entryStaggerKind;

  /// 줌으로 자세히/간결에 들어갔다 나올 때 돌아갈 타일 보기 방식.
  EntryViewMode get lastTileMode => _lastTileMode;

  /// 폴더 기록이 없을 때 쓰는 전역 기본 정렬 기준.
  LocalSortBy get gallerySortBy => _gallerySortBy;

  /// 폴더 기록이 없을 때 쓰는 전역 기본 정렬 방향(오름차순).
  bool get gallerySortAsc => _gallerySortAsc;

  /// 폴더별 설정을 기억하는 개수 상한(50~2000).
  int get folderPrefsLimit => _folderPrefsLimit;

  ExplorerRootMode get explorerRootMode => _explorerRootMode;

  /// 갤러리모드에서 폴더와 파일을 나눠 보여줄지.
  bool get gallerySplitFolders => _gallerySplitFolders;

  /// 사진·동영상 타일 이름 라벨 표시 여부.
  bool get galleryContentLabels => _galleryContentLabels;

  /// 타일 모양을 항목의 원본 비율에 따라 바꿀지.
  ///
  /// - `true`: 원본 비율 / `false`: 정사각(1:1) / `null`: 자동(모드 기본값 —
  ///   grid는 정사각, 나머지 보기 방식은 원본 비율).
  bool? get galleryAspectTiles => _galleryAspectTiles;

  /// 라벨 배경이 밝으면 글자색을 뒤집을지.
  bool get invertLabelOnBright => _invertLabelOnBright;

  /// 종류별 라벨 감춤 단계(열 수). 0 = 감추지 않음.
  /// 네트워크 동시 요청 수(2~12).
  int get networkConcurrency => _networkConcurrency;

  /// 네트워크 캐시 상한(MB).
  int get thumbCacheMb => _thumbCacheMb;

  /// 네이티브 로그인에 넘기는 웹 애플리케이션 OAuth 클라이언트 ID.
  String get gdriveServerClientId => _gdriveServerClientId;

  /// 네이티브(계정 선택창) 로그인으로 연결돼 있는가.
  bool get gdriveNative => _gdriveNative;

  /// Google Drive 클라이언트 ID(설치형 앱).
  String get gdriveClientId => _gdriveClientId;

  /// Google Drive 클라이언트 시크릿(평문 저장).
  String get gdriveClientSecret => _gdriveClientSecret;

  /// Google Drive 리프레시 토큰(평문 저장).
  String get gdriveRefreshToken => _gdriveRefreshToken;

  /// 연결된 Google 계정 표시(이메일/이름). 연결 전이면 ''.
  String get gdriveAccount => _gdriveAccount;

  /// Google Drive에 연결되어 있는가(네이티브 로그인 또는 루프백 리프레시 토큰).
  bool get gdriveConnected => _gdriveRefreshToken.isNotEmpty || _gdriveNative;

  /// MEGA 세션 ID(base64url). 없으면 ''.
  String get megaSessionId => _megaSessionId;

  /// MEGA 마스터 키(base64url, 16바이트). 없으면 ''.
  String get megaMasterKey => _megaMasterKey;

  /// MEGA 세션을 만든 이메일.
  String get megaSessionEmail => _megaSessionEmail;

  /// 재사용 가능한 MEGA 세션이 있는가(세 필드가 모두 채워짐).
  bool get megaSessionConnected =>
      _megaSessionId.isNotEmpty &&
      _megaMasterKey.isNotEmpty &&
      _megaSessionEmail.isNotEmpty;

  /// 뒤로가기로 더 갈 곳이 없을 때 홈 탭으로 돌아가는가.
  bool get backToHome => _backToHome;

  /// 탭마다 따로 조절하는가(끄면 하나의 값이 모든 탭에 적용된다).
  bool get labelFontPerTab => _labelFontPerTab;

  /// 갤러리 탭에 적용될 라벨 글자 배율.
  double get galleryLabelFontScale =>
      _labelFontPerTab ? _labelFontScaleGallery : _labelFontScale;

  /// 즐겨찾기 탭에 적용될 라벨 글자 배율.
  double get favoritesLabelFontScale =>
      _labelFontPerTab ? _labelFontScaleFavorites : _labelFontScale;

  /// 전체(모든 탭) 라벨 글자 배율.
  double get labelFontScale => _labelFontScale;

  /// 갤러리 탭 라벨 글자 배율(탭별 조절용).
  double get labelFontScaleGallery => _labelFontScaleGallery;

  /// 즐겨찾기 탭 라벨 글자 배율(탭별 조절용).
  double get labelFontScaleFavorites => _labelFontScaleFavorites;

  int get labelMinColumnsFolder => _labelMinColumnsFolder;
  int get labelMinColumnsBook => _labelMinColumnsBook;
  int get labelMinColumnsSupported => _labelMinColumnsSupported;
  int get labelMinColumnsUnsupported => _labelMinColumnsUnsupported;

  /// 기기 사진 갤러리에서 사진 라벨을 켤지(끄면 PhotoLabel.none).
  bool get photoLabelsEnabled => _photoLabel != PhotoLabel.none;
  String get explorerLastRootId => _explorerLastRootId;
  List<String> get explorerLastPathIds => _explorerLastPathIds;
  List<String> get explorerLastPathNames => _explorerLastPathNames;
  double get explorerLastScroll => _explorerLastScroll;

  List<String> get tabOrder => _tabOrder;
  Set<String> get hiddenTabs => _hiddenTabs;
  String get startTabId => _startTabId;
  bool get startWithLastTab => _startWithLastTab;
  String get lastTabId => _lastTabId;

  List<String> get homeOrder => _homeOrder;
  Set<String> get hiddenHomeCards => _homeHidden;

  /// 홈 구성에서 실제로 그릴 카드 ID(순서 유지).
  List<String> get visibleHomeCards => <String>[
    for (final String id in _homeOrder)
      if (!_homeHidden.contains(id)) id,
  ];

  List<String> homeCardsIn(HomeCardSection section) => <String>[
    for (final String id in _homeOrder)
      if (homeCardSpec(id)?.section == section) id,
  ];

  /// tabOrder 순서를 유지하며 home은 항상 포함하고 나머지는 숨김 제외.
  List<String> get visibleTabs {
    final List<String> out = <String>[];
    for (final String id in _tabOrder) {
      if (id == AppTab.home || !_hiddenTabs.contains(id)) out.add(id);
    }
    if (!out.contains(AppTab.home)) out.insert(0, AppTab.home);
    return out;
  }

  /// AppTab.all 밖의 항목은 버리고 빠진 항목은 뒤에 붙여 정규화한다.
  static List<String> normalizeTabOrder(Iterable<String> order) {
    final List<String> out = <String>[];
    for (final String id in order) {
      if (AppTab.all.contains(id) && !out.contains(id)) out.add(id);
    }
    for (final String id in AppTab.all) {
      if (!out.contains(id)) out.add(id);
    }
    return out;
  }

  /// 후보 목록에서 v에 가장 가까운 열 개수로 스냅한다.
  static int snapColumns(int v) {
    int best = galleryColumnOptions.first;
    for (final int option in galleryColumnOptions) {
      if ((option - v).abs() < (best - v).abs()) best = option;
    }
    return best;
  }

  static Future<void> init() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final SettingsStore s = SettingsStore._();
    s._themeMode = ThemeMode.values[(p.getInt('themeMode') ?? 0).clamp(0, 2)];
    final int savedThemePreset = p.getInt('themePreset') ?? 0;
    s._themePreset =
        savedThemePreset >= 0 && savedThemePreset < AppThemePreset.values.length
        ? AppThemePreset.values[savedThemePreset]
        : AppThemePreset.classic;
    final int savedThemeSeed = p.getInt('themeSeed') ?? 0;
    s._themeSeed =
        savedThemeSeed >= 0 && savedThemeSeed < kSeedColors.length
        ? savedThemeSeed
        : 0;
    s._uiTextScale = _uiScale(p.getDouble('uiTextScale'));
    s._themeAnimation = p.getBool('themeAnimation') ?? false;
    s._cardRadius = _cardRadiusVal(p.getDouble('cardRadius'));
    s._cardElevation = _cardElevationVal(p.getDouble('cardElevation'));
    s._darkAmoled = p.getBool('darkAmoled') ?? false;
    s._seedSaturation = _seedSatVal(p.getDouble('seedSaturation'));
    final int savedNavIndicator = p.getInt('navIndicator') ?? 0;
    s._navIndicator =
        savedNavIndicator >= 0 &&
            savedNavIndicator < NavIndicatorShape.values.length
        ? savedNavIndicator
        : 0;
    final int savedNavLabel = p.getInt('navLabel') ?? 0;
    s._navLabel =
        savedNavLabel >= 0 && savedNavLabel < NavLabelBehavior.values.length
        ? savedNavLabel
        : 0;
    s._bgTint = _bgTintVal(p.getDouble('bgTint'));
    s._ripple = p.getBool('ripple') ?? true;
    s._seedLightness = _seedLightnessVal(p.getDouble('seedLightness'));
    s._iconScale = _iconScaleVal(p.getDouble('iconScale'));
    s._density = _densityVal(p.getDouble('density'));
    s._navBarHeight = _navBarHeightVal(p.getDouble('navBarHeight'));
    s._buttonRadius = _buttonRadiusVal(p.getDouble('buttonRadius'));
    s._showDividers = p.getBool('showDividers') ?? true;
    s._appBarHeight = _appBarHeightVal(p.getDouble('appBarHeight'));
    s._appBarTitleSize = _appBarTitleSizeVal(p.getDouble('appBarTitleSize'));
    s._cardBorder = p.getBool('cardBorder') ?? false;
    s._navLabelScale = _navLabelScaleVal(p.getDouble('navLabelScale'));
    s._tabLabelScale = _tabLabelScaleVal(p.getDouble('tabLabelScale'));
    s._sliderTrackHeight = _sliderTrackHeightVal(
      p.getDouble('sliderTrackHeight'),
    );
    s._cardMarginScale = _cardMarginScaleVal(p.getDouble('cardMarginScale'));
    s._snackBarRadius = _snackBarRadiusVal(p.getDouble('snackBarRadius'));
    s._fabRadius = _fabRadiusVal(p.getDouble('fabRadius'));
    s._appBarScrolledElevation = _appBarScrolledElevationVal(
      p.getDouble('appBarScrolledElevation'),
    );
    s._chipRadius = _chipRadiusVal(p.getDouble('chipRadius'));
    s._bottomSheetRadius = _bottomSheetRadiusVal(p.getDouble('bottomSheetRadius'));
    s._navBarElevation = _navBarElevationVal(p.getDouble('navBarElevation'));
    s._dialogRadius = _dialogRadiusVal(p.getDouble('dialogRadius'));
    s._snackBarElevation = _snackBarElevationVal(
      p.getDouble('snackBarElevation'),
    );
    s._appLanguage =
        AppLanguage.values[(p.getInt('appLanguage') ?? 0).clamp(
          0,
          AppLanguage.values.length - 1,
        )];
    s._galleryColumns = snapColumns(p.getInt('galleryColumns') ?? 4);
    s._galleryAxis =
        GalleryAxis.values[(p.getInt('galleryAxis') ?? 0).clamp(
          0,
          GalleryAxis.values.length - 1,
        )];
    s._readerTwoPage = p.getBool('readerTwoPage') ?? false;
    s._readerCrop = p.getBool('readerCrop') ?? false;
    s._videoSeekSeconds = snapVideoSeek(p.getInt('videoSeekSeconds') ?? 10);
    s._videoDefaultSpeed = clampVideoSpeed(
      p.getDouble('videoDefaultSpeed') ?? 1.0,
    );
    s._videoAutoHideSeconds = (p.getInt('videoAutoHideSeconds') ?? 3).clamp(
      0,
      10,
    );
    s._videoHold2x = p.getBool('videoHold2x') ?? true;
    s._videoResume = p.getBool('videoResume') ?? true;
    s._videoAutoplayNext = p.getBool('videoAutoplayNext') ?? false;
    s._videoLoop = p.getBool('videoLoop') ?? false;
    s._videoMuted = p.getBool('videoMuted') ?? false;
    s._videoFill = p.getBool('videoFill') ?? false;
    s._bookPreviewCount = (p.getInt('bookPreviewCount') ?? 3).clamp(1, 8);
    s._externalBookPreview = p.getBool('externalBookPreview') ?? false;
    s._recordOtherFiles = p.getBool('recordOtherFiles') ?? false;
    s._photoSort =
        PhotoSort.values[(p.getInt('photoSort') ?? 0).clamp(
          0,
          PhotoSort.values.length - 1,
        )];
    s._galleryAlbumIds =
        (p.getStringList('galleryAlbumIds') ?? const <String>[]).toSet();
    s._fsMode = p.getString('fsMode') ?? '';
    s._safUri = p.getString('safUri') ?? '';
    s._safName = p.getString('safName') ?? '';
    s._photoLabel =
        PhotoLabel.values[(p.getInt('photoLabel') ?? 0).clamp(
          0,
          PhotoLabel.values.length - 1,
        )];
    s._photoLabelSeconds = (p.getInt('photoLabelSeconds') ?? 2).clamp(0, 10);
    s._photoLabelMinColumns = (p.getInt('photoLabelMinColumns') ?? 0).clamp(
      0,
      24,
    );
    s._scrubberHandleSeconds = (p.getInt('scrubberHandleSeconds') ?? 2).clamp(
      0,
      10,
    );
    s._previewStripFlow = p.getBool('previewStripFlow') ?? true;
    s._scrubberCurveIndex = (p.getInt('scrubberCurveIndex') ?? 0).clamp(0, 2);
    s._scrubberIgnoreEdgeZone = p.getBool('scrubberIgnoreEdgeZone') ?? false;
    s._scrubberEdgeZonePercent = (p.getInt('scrubberEdgeZonePercent') ?? 15)
        .clamp(0, 45);
    final Object? storedSensitivity =
        p.get('scrubberMinSensitivityPercent') ??
        p.get('scrubberMinSensitivity');
    s._scrubberMinSensitivityPercent =
        (storedSensitivity is num ? storedSensitivity.toDouble() : 0.01)
            .clamp(0.01, 100.0)
            .toDouble();
    s._denseTapAction =
        DenseTapAction.values[(p.getInt('denseTapAction') ?? 0).clamp(
          0,
          DenseTapAction.values.length - 1,
        )];
    s._entryViewMode =
        EntryViewMode.values[(p.getInt('entryViewMode') ?? 0).clamp(
          0,
          EntryViewMode.values.length - 1,
        )];
    s._entryColumns = (p.getInt('entryColumns') ?? 4).clamp(2, 8);
    s._entryStaggerKind =
        StaggerKind.values[(p.getInt('entryStaggerKind') ??
                StaggerKind.vertical.index)
            .clamp(0, StaggerKind.values.length - 1)];
    s._gallerySortBy =
        LocalSortBy.values[(p.getInt('gallerySortBy') ?? 0).clamp(
          0,
          LocalSortBy.values.length - 1,
        )];
    s._gallerySortAsc = p.getBool('gallerySortAsc') ?? true;
    s._folderPrefsLimit = (p.getInt('folderPrefsLimit') ?? 300).clamp(50, 2000);
    final EntryViewMode storedMode =
        EntryViewMode.values[(p.getInt('lastTileMode') ??
                EntryViewMode.grid.index)
            .clamp(0, EntryViewMode.values.length - 1)];
    s._lastTileMode = (storedMode == EntryViewMode.staggered)
        ? EntryViewMode.staggered
        : EntryViewMode.grid;
    final List<String> lastIds =
        p.getStringList('explorerLastPathIds') ?? const <String>[];
    final List<String> lastNames =
        p.getStringList('explorerLastPathNames') ?? const <String>[];
    final int lastLen = lastIds.length < lastNames.length
        ? lastIds.length
        : lastNames.length;
    s._explorerLastPathIds = lastIds.sublist(0, lastLen);
    s._explorerLastPathNames = lastNames.sublist(0, lastLen);
    s._explorerLastRootId = p.getString('explorerLastRootId') ?? '';
    s._explorerLastScroll = p.getDouble('explorerLastScroll') ?? 0;
    s._explorerRootMode =
        ExplorerRootMode.values[(p.getInt('explorerRootMode') ??
                ExplorerRootMode.localRoot.index)
            .clamp(0, ExplorerRootMode.values.length - 1)];
    s._gallerySplitFolders = p.getBool('gallerySplitFolders') ?? true;
    s._galleryContentLabels = p.getBool('galleryContentLabels') ?? true;
    s._galleryAspectTiles = p.getBool('galleryAspectTiles');
    s._invertLabelOnBright = p.getBool('invertLabelOnBright') ?? false;
    s._networkConcurrency = (p.getInt('networkConcurrency') ?? 8).clamp(2, 12);
    s._thumbCacheMb = (p.getInt('thumbCacheMb') ?? 200).clamp(50, 2000);
    s._gdriveServerClientId = p.getString('gdriveServerClientId') ?? '';
    s._gdriveNative = p.getBool('gdriveNative') ?? false;
    s._gdriveClientId = p.getString('gdriveClientId') ?? '';
    s._gdriveClientSecret = p.getString('gdriveClientSecret') ?? '';
    s._gdriveRefreshToken = p.getString('gdriveRefreshToken') ?? '';
    s._gdriveAccount = p.getString('gdriveAccount') ?? '';
    s._megaSessionId = p.getString('megaSessionId') ?? '';
    s._megaMasterKey = p.getString('megaMasterKey') ?? '';
    s._megaSessionEmail = p.getString('megaSessionEmail') ?? '';
    s._backToHome = p.getBool('backToHome') ?? true;
    s._labelFontScale = _scale(p.getDouble('labelFontScale'));
    s._labelFontScaleGallery = _scale(p.getDouble('labelFontScaleGallery'));
    s._labelFontScaleFavorites = _scale(p.getDouble('labelFontScaleFavorites'));
    s._labelFontPerTab = p.getBool('labelFontPerTab') ?? false;
    s._labelMinColumnsFolder = (p.getInt('labelMinColumnsFolder') ?? 0).clamp(
      0,
      24,
    );
    s._labelMinColumnsBook = (p.getInt('labelMinColumnsBook') ?? 0).clamp(
      0,
      24,
    );
    s._labelMinColumnsSupported = (p.getInt('labelMinColumnsSupported') ?? 0)
        .clamp(0, 24);
    s._labelMinColumnsUnsupported =
        (p.getInt('labelMinColumnsUnsupported') ?? 0).clamp(0, 24);
    s._photoLabelLast =
        PhotoLabel.values[(p.getInt('photoLabelLast') ?? PhotoLabel.time.index)
            .clamp(0, PhotoLabel.values.length - 1)];
    final List<String> storedOrder =
        p.getStringList('tabOrder') ?? const <String>[];
    s._tabOrder = storedOrder.isEmpty
        ? <String>[...AppTab.all]
        : normalizeTabOrder(storedOrder);
    s._hiddenTabs = (p.getStringList('hiddenTabs') ?? const <String>[]).toSet()
      ..remove(AppTab.home);
    final String startId = p.getString('startTabId') ?? AppTab.home;
    s._startTabId = AppTab.all.contains(startId) ? startId : AppTab.home;
    s._startWithLastTab = p.getBool('startWithLastTab') ?? false;
    final String lastId = p.getString('lastTabId') ?? AppTab.home;
    s._lastTabId = AppTab.all.contains(lastId) ? lastId : AppTab.home;
    s._homeOrder = normalizeHomeOrder(
      p.getStringList('homeOrder') ?? HomeCardId.all,
    );
    s._homeHidden = (p.getStringList('homeHidden') ?? const <String>[])
        .where(HomeCardId.all.contains)
        .toSet();
    if (s.visibleHomeCards.isEmpty) s._homeHidden.clear();
    _instance = s;
  }

  void setExplorerRootMode(ExplorerRootMode v) {
    if (_explorerRootMode == v) return;
    _explorerRootMode = v;
    _persist();
    notifyListeners();
  }

  void setGallerySplitFolders(bool v) {
    if (_gallerySplitFolders == v) return;
    _gallerySplitFolders = v;
    _persist();
    notifyListeners();
  }

  void setGalleryContentLabels(bool v) {
    if (_galleryContentLabels == v) return;
    _galleryContentLabels = v;
    _persist();
    notifyListeners();
  }

  /// 타일 모양을 설정한다(null이면 자동).
  void setGalleryAspectTiles(bool? v) {
    if (_galleryAspectTiles == v) return;
    _galleryAspectTiles = v;
    _persist();
    notifyListeners();
  }

  /// 라벨 글자 배율을 0.7~1.8로 자른다(0이하/비정상 값은 1).
  static double _scale(double? v) {
    if (v == null || !v.isFinite || v <= 0) return 1;
    return v.clamp(0.7, 1.8);
  }

  /// 앱 전체 글자 배율을 0.8~1.3으로 자른다(비정상 값은 1).
  static double _uiScale(double? v) {
    if (v == null || !v.isFinite || v <= 0) return 1;
    return v.clamp(0.8, 1.3);
  }

  /// 카드 모서리 둥글기를 0~28로 자른다(음수·비정상 값은 -1 = 프리셋 기본값).
  static double _cardRadiusVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 28);
  }

  /// 강조 색 채도 배율을 0.4~1.6으로 자른다(비정상 값은 1 = 원래 색).
  static double _seedSatVal(double? v) {
    if (v == null || !v.isFinite || v <= 0) return 1;
    return v.clamp(0.4, 1.6);
  }

  /// 카드 그림자 크기를 0~8로 자른다(음수·비정상 값은 -1 = 프리셋 기본값).
  static double _cardElevationVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 8);
  }

  /// 배경 틴트를 0~0.12로 자른다(비정상 값은 0 = 원래 배경).
  static double _bgTintVal(double? v) {
    if (v == null || !v.isFinite || v <= 0) return 0;
    return v.clamp(0, 0.12);
  }

  /// 강조 색 명도를 0.7~1.3으로 자른다(비정상 값은 1 = 원래 색).
  static double _seedLightnessVal(double? v) {
    if (v == null || !v.isFinite) return 1;
    return v.clamp(0.7, 1.3);
  }

  /// 아이콘 크기 배율을 0.8~1.3으로 자른다(비정상 값은 1 = 원래 크기).
  static double _iconScaleVal(double? v) {
    if (v == null || !v.isFinite) return 1;
    return v.clamp(0.8, 1.3);
  }

  /// UI 밀도를 -2~2로 자른다(비정상 값은 0 = 현재 모습).
  static double _densityVal(double? v) {
    if (v == null || !v.isFinite) return 0;
    return v.clamp(-2.0, 2.0);
  }

  /// 내비게이션 바 높이를 -1 또는 56~96으로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _navBarHeightVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(56, 96);
  }

  /// 버튼 모서리를 -1 또는 0~28로 자른다(비정상 값은 -1 = 기본값).
  static double _buttonRadiusVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 28);
  }

  /// 앱 바 높이를 -1 또는 48~96으로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _appBarHeightVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(48, 96);
  }

  /// 앱 바 제목 크기를 -1 또는 16~30으로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _appBarTitleSizeVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(16, 30);
  }

  /// 내비 라벨 글자 배율을 0.7~1.3으로 자른다(비정상 값은 1 = 원래 크기).
  static double _navLabelScaleVal(double? v) {
    if (v == null || !v.isFinite) return 1;
    return v.clamp(0.7, 1.3);
  }

  /// 탭 라벨 글자 배율을 0.7~1.3으로 자른다(비정상 값은 1 = 원래 크기).
  static double _tabLabelScaleVal(double? v) {
    if (v == null || !v.isFinite) return 1;
    return v.clamp(0.7, 1.3);
  }

  /// 슬라이더 트랙 높이를 2~8로 자른다(비정상 값은 4 = 현재 모습).
  static double _sliderTrackHeightVal(double? v) {
    if (v == null || !v.isFinite) return 4;
    return v.clamp(2, 8);
  }

  /// 카드 여백 배율을 0.8~1.3으로 자른다(비정상 값은 1 = 원래 여백).
  static double _cardMarginScaleVal(double? v) {
    if (v == null || !v.isFinite) return 1;
    return v.clamp(0.8, 1.3);
  }

  /// 스낵바 모서리 둥글기를 -1 또는 0~28로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _snackBarRadiusVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 28);
  }

  /// FAB 모서리 둥글기를 -1 또는 0~28로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _fabRadiusVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 28);
  }

  /// 앱바 스크롤 그림자를 -1 또는 0~8로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _appBarScrolledElevationVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 8);
  }

  /// 칩 모서리 둥글기를 -1 또는 0~28로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _chipRadiusVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 28);
  }

  /// 바텀시트 모서리 둥글기를 -1 또는 0~32로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _bottomSheetRadiusVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 32);
  }

  /// 내비게이션 바 그림자를 -1 또는 0~8로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _navBarElevationVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 8);
  }

  /// 다이얼로그 모서리 둥글기를 -1 또는 0~36으로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _dialogRadiusVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 36);
  }

  /// 스낵바 그림자를 -1 또는 0~12로 자른다(비정상 값은 -1 = 프리셋 기본값).
  static double _snackBarElevationVal(double? v) {
    if (v == null || !v.isFinite || v < 0) return -1;
    return v.clamp(0, 12);
  }

  /// 전체(모든 탭) 라벨 글자 배율.
  void setLabelFontScale(double v) => _setLabelFont(
    v,
    () => _labelFontScale,
    (double n) => _labelFontScale = n,
  );

  /// 갤러리 탭 라벨 글자 배율(탭별 조절용).
  void setLabelFontScaleGallery(double v) => _setLabelFont(
    v,
    () => _labelFontScaleGallery,
    (double n) => _labelFontScaleGallery = n,
  );

  /// 즐겨찾기 탭 라벨 글자 배율(탭별 조절용).
  void setLabelFontScaleFavorites(double v) => _setLabelFont(
    v,
    () => _labelFontScaleFavorites,
    (double n) => _labelFontScaleFavorites = n,
  );

  /// 탭마다 따로 조절할지(끄면 하나의 값이 모든 탭에 적용).
  /// 뒤로가기로 더 갈 곳이 없을 때 홈 탭으로 돌아가기.
  void setBackToHome(bool v) {
    if (_backToHome == v) return;
    _backToHome = v;
    _persist();
    notifyListeners();
  }

  /// 네트워크 캐시 상한(MB, 50~2000).
  void setThumbCacheMb(int v) {
    final int next = v.clamp(50, 2000);
    if (_thumbCacheMb == next) return;
    _thumbCacheMb = next;
    _persist();
    notifyListeners();
  }

  /// 네트워크 동시 요청 수(2~12).
  void setNetworkConcurrency(int v) {
    final int next = v.clamp(2, 12);
    if (_networkConcurrency == next) return;
    _networkConcurrency = next;
    _persist();
    notifyListeners();
  }

  /// 네이티브 로그인에 넘기는 웹 애플리케이션 OAuth 클라이언트 ID.
  void setGdriveServerClientId(String v) {
    if (_gdriveServerClientId == v) return;
    _gdriveServerClientId = v;
    _persist();
    notifyListeners();
  }

  /// 네이티브(계정 선택창) 로그인 연결 표시.
  void setGdriveNative(bool v) {
    if (_gdriveNative == v) return;
    _gdriveNative = v;
    _persist();
    notifyListeners();
  }

  /// Google Drive 클라이언트 ID.
  void setGdriveClientId(String v) {
    if (_gdriveClientId == v) return;
    _gdriveClientId = v;
    _persist();
    notifyListeners();
  }

  /// Google Drive 클라이언트 시크릿(평문 저장).
  void setGdriveClientSecret(String v) {
    if (_gdriveClientSecret == v) return;
    _gdriveClientSecret = v;
    _persist();
    notifyListeners();
  }

  /// Google Drive 리프레시 토큰(평문 저장). 빈 값이면 연결 해제 상태가 된다.
  void setGdriveRefreshToken(String v) {
    if (_gdriveRefreshToken == v) return;
    _gdriveRefreshToken = v;
    _persist();
    notifyListeners();
  }

  /// 연결된 Google 계정 표시(이메일/이름). 빈 값이면 표시하지 않는다.
  void setGdriveAccount(String v) {
    if (_gdriveAccount == v) return;
    _gdriveAccount = v;
    _persist();
    notifyListeners();
  }

  /// MEGA 세션(세션 ID/마스터 키/이메일)을 한 번에 저장한다.
  ///
  /// [masterKeyBase64]는 16바이트 마스터 키의 base64url이다.
  void setMegaSession({
    required String sessionId,
    required String masterKeyBase64,
    required String email,
  }) {
    if (_megaSessionId == sessionId &&
        _megaMasterKey == masterKeyBase64 &&
        _megaSessionEmail == email) {
      return;
    }
    _megaSessionId = sessionId;
    _megaMasterKey = masterKeyBase64;
    _megaSessionEmail = email;
    _persist();
    notifyListeners();
  }

  /// MEGA 세션을 지운다(만료/로그인 실패 시).
  void clearMegaSession() {
    if (_megaSessionId.isEmpty &&
        _megaMasterKey.isEmpty &&
        _megaSessionEmail.isEmpty) {
      return;
    }
    _megaSessionId = '';
    _megaMasterKey = '';
    _megaSessionEmail = '';
    _persist();
    notifyListeners();
  }

  void setLabelFontPerTab(bool v) {
    if (_labelFontPerTab == v) return;
    _labelFontPerTab = v;
    _persist();
    notifyListeners();
  }

  void _setLabelFont(
    double v,
    double Function() read,
    void Function(double) apply,
  ) {
    final double next = _scale(v);
    if (read() == next) return;
    apply(next);
    _persist();
    notifyListeners();
  }

  void setInvertLabelOnBright(bool v) {
    if (_invertLabelOnBright == v) return;
    _invertLabelOnBright = v;
    _persist();
    notifyListeners();
  }

  void setLabelMinColumnsFolder(int v) => _setLabelMin(
    v,
    () => _labelMinColumnsFolder,
    (int n) => _labelMinColumnsFolder = n,
  );
  void setLabelMinColumnsBook(int v) => _setLabelMin(
    v,
    () => _labelMinColumnsBook,
    (int n) => _labelMinColumnsBook = n,
  );
  void setLabelMinColumnsSupported(int v) => _setLabelMin(
    v,
    () => _labelMinColumnsSupported,
    (int n) => _labelMinColumnsSupported = n,
  );
  void setLabelMinColumnsUnsupported(int v) => _setLabelMin(
    v,
    () => _labelMinColumnsUnsupported,
    (int n) => _labelMinColumnsUnsupported = n,
  );

  void _setLabelMin(int v, int Function() read, void Function(int) apply) {
    final int next = v.clamp(0, 24);
    if (read() == next) return;
    apply(next);
    _persist();
    notifyListeners();
  }

  /// 기기 사진 라벨 켜기/끄기(끄면 none, 켜면 마지막으로 쓰던 종류).
  void setPhotoLabelsEnabled(bool on) {
    if (on) {
      if (_photoLabel != PhotoLabel.none) return;
      _photoLabel = _photoLabelLast == PhotoLabel.none
          ? PhotoLabel.time
          : _photoLabelLast;
    } else {
      if (_photoLabel == PhotoLabel.none) return;
      _photoLabelLast = _photoLabel;
      _photoLabel = PhotoLabel.none;
    }
    _persist();
    notifyListeners();
  }

  void setFsSource(String mode, {String uri = '', String name = ''}) {
    _fsMode = mode;
    _safUri = uri;
    _safName = name;
    _persist();
    notifyListeners();
  }

  void setPhotoSort(PhotoSort v) {
    if (_photoSort == v) return;
    _photoSort = v;
    _persist();
    notifyListeners();
  }

  void setThemeMode(ThemeMode v) {
    if (_themeMode == v) return;
    _themeMode = v;
    _persist();
    notifyListeners();
  }

  /// 테마 프리셋을 바꾼다(즉시 적용·저장).
  void setThemePreset(AppThemePreset v) {
    if (_themePreset == v) return;
    _themePreset = v;
    _persist();
    notifyListeners();
  }

  /// 강조 색(시드)을 바꾼다(즉시 적용·저장).
  void setThemeSeed(int v) {
    if (_themeSeed == v) return;
    _themeSeed = v;
    _persist();
    notifyListeners();
  }

  /// 앱 전체 글자 크기 배율을 바꾼다(즉시 적용·저장).
  void setUiTextScale(double v) {
    final double next = _uiScale(v);
    if (_uiTextScale == next) return;
    _uiTextScale = next;
    _persist();
    notifyListeners();
  }

  /// 테마 전환 애니메이션을 켜고 끈다(즉시 적용·저장).
  void setThemeAnimation(bool v) {
    if (_themeAnimation == v) return;
    _themeAnimation = v;
    _persist();
    notifyListeners();
  }

  /// 다크 모드 완전한 검정(AMOLED) 배경을 켜고 끈다(즉시 적용·저장).
  void setDarkAmoled(bool v) {
    if (_darkAmoled == v) return;
    _darkAmoled = v;
    _persist();
    notifyListeners();
  }

  /// 강조 색(시드) 채도를 정한다(0.4~1.6배, 1.0=원래 색·즉시 적용·저장).
  void setSeedSaturation(double v) {
    final double next = _seedSatVal(v);
    if (_seedSaturation == next) return;
    _seedSaturation = next;
    _persist();
    notifyListeners();
  }

  /// 내비게이션 바·레일 인디케이터 모양을 바꾼다(즉시 적용·저장).
  void setNavIndicatorShape(NavIndicatorShape v) {
    if (_navIndicator == v.index) return;
    _navIndicator = v.index;
    _persist();
    notifyListeners();
  }

  /// 내비게이션(탭 바·레일) 라벨 표시 방식을 바꾼다(즉시 적용·저장).
  void setNavLabelBehavior(NavLabelBehavior v) {
    if (_navLabel == v.index) return;
    _navLabel = v.index;
    _persist();
    notifyListeners();
  }

  /// 배경 틴트(강조 색 물들이기)를 정한다(0~0.12, 0=원래 배경·즉시 적용·저장).
  void setBgTint(double v) {
    final double next = _bgTintVal(v);
    if (_bgTint == next) return;
    _bgTint = next;
    _persist();
    notifyListeners();
  }

  /// 터치 스플래시(리플) 효과를 켜고 끈다(즉시 적용·저장).
  void setRipple(bool v) {
    if (_ripple == v) return;
    _ripple = v;
    _persist();
    notifyListeners();
  }

  /// 강조 색 명도(밝기)를 정한다(0.7~1.3, 1.0=원래 색·즉시 적용·저장).
  void setSeedLightness(double v) {
    final double next = _seedLightnessVal(v);
    if (_seedLightness == next) return;
    _seedLightness = next;
    _persist();
    notifyListeners();
  }

  /// 아이콘 크기 배율을 정한다(0.8~1.3, 1.0=원래 크기·즉시 적용·저장).
  void setIconScale(double v) {
    final double next = _iconScaleVal(v);
    if (_iconScale == next) return;
    _iconScale = next;
    _persist();
    notifyListeners();
  }

  /// UI 밀도를 정한다(-2~2, 0=현재 모습·즉시 적용·저장).
  void setDensity(double v) {
    final double next = _densityVal(v);
    if (_density == next) return;
    _density = next;
    _persist();
    notifyListeners();
  }

  /// 내비게이션 바 높이를 정한다(-1 = 프리셋 기본값, 56~96·즉시 적용·저장).
  void setNavBarHeight(double v) {
    final double next = _navBarHeightVal(v);
    if (_navBarHeight == next) return;
    _navBarHeight = next;
    _persist();
    notifyListeners();
  }

  /// 버튼 모서리 둥글기를 정한다(-1 = 기본값, 0~28·즉시 적용·저장).
  void setButtonRadius(double v) {
    final double next = _buttonRadiusVal(v);
    if (_buttonRadius == next) return;
    _buttonRadius = next;
    _persist();
    notifyListeners();
  }

  /// 구분선 표시를 켜고 끈다(즉시 적용·저장).
  void setShowDividers(bool v) {
    if (_showDividers == v) return;
    _showDividers = v;
    _persist();
    notifyListeners();
  }

  /// 앱 바 높이를 정한다(-1 = 프리셋 기본값, 48~96·즉시 적용·저장).
  void setAppBarHeight(double v) {
    final double next = _appBarHeightVal(v);
    if (_appBarHeight == next) return;
    _appBarHeight = next;
    _persist();
    notifyListeners();
  }

  /// 앱 바 제목 글자 크기를 정한다(-1 = 프리셋 기본값, 16~30·즉시 적용·저장).
  void setAppBarTitleSize(double v) {
    final double next = _appBarTitleSizeVal(v);
    if (_appBarTitleSize == next) return;
    _appBarTitleSize = next;
    _persist();
    notifyListeners();
  }

  /// 카드 테두리 표시를 켜고 끈다(즉시 적용·저장).
  void setCardBorder(bool v) {
    if (_cardBorder == v) return;
    _cardBorder = v;
    _persist();
    notifyListeners();
  }

  /// 내비게이션 라벨 글자 크기 배율을 정한다(0.7~1.3, 1.0=원래 크기·즉시 적용·저장).
  void setNavLabelScale(double v) {
    final double next = _navLabelScaleVal(v);
    if (_navLabelScale == next) return;
    _navLabelScale = next;
    _persist();
    notifyListeners();
  }

  /// 상단 탭 바 라벨 글자 크기 배율을 정한다(0.7~1.3, 1.0=원래 크기·즉시 적용·저장).
  void setTabLabelScale(double v) {
    final double next = _tabLabelScaleVal(v);
    if (_tabLabelScale == next) return;
    _tabLabelScale = next;
    _persist();
    notifyListeners();
  }

  /// 슬라이더 트랙 높이를 정한다(2~8, 4=현재 모습·즉시 적용·저장).
  void setSliderTrackHeight(double v) {
    final double next = _sliderTrackHeightVal(v);
    if (_sliderTrackHeight == next) return;
    _sliderTrackHeight = next;
    _persist();
    notifyListeners();
  }

  /// 카드 여백 배율을 정한다(0.8~1.3, 1.0=원래 여백·즉시 적용·저장).
  void setCardMarginScale(double v) {
    final double next = _cardMarginScaleVal(v);
    if (_cardMarginScale == next) return;
    _cardMarginScale = next;
    _persist();
    notifyListeners();
  }

  /// 스낵바 모서리 둥글기를 정한다(-1 = 프리셋 기본값, 0~28로 제한·즉시 적용·저장).
  void setSnackBarRadius(double v) {
    final double next = _snackBarRadiusVal(v);
    if (_snackBarRadius == next) return;
    _snackBarRadius = next;
    _persist();
    notifyListeners();
  }

  /// FAB 모서리 둥글기를 정한다(-1 = 프리셋 기본값, 0~28로 제한·즉시 적용·저장).
  void setFabRadius(double v) {
    final double next = _fabRadiusVal(v);
    if (_fabRadius == next) return;
    _fabRadius = next;
    _persist();
    notifyListeners();
  }

  /// 앱바 스크롤 시 그림자를 정한다(-1 = 프리셋 기본값, 0~8로 제한·즉시 적용·저장).
  void setAppBarScrolledElevation(double v) {
    final double next = _appBarScrolledElevationVal(v);
    if (_appBarScrolledElevation == next) return;
    _appBarScrolledElevation = next;
    _persist();
    notifyListeners();
  }

  /// 칩 모서리 둥글기를 정한다(-1 = 프리셋 기본값, 0~28로 제한·즉시 적용·저장).
  void setChipRadius(double v) {
    final double next = _chipRadiusVal(v);
    if (_chipRadius == next) return;
    _chipRadius = next;
    _persist();
    notifyListeners();
  }

  /// 바텀시트 모서리 둥글기를 정한다(-1 = 프리셋 기본값, 0~32로 제한·즉시 적용·저장).
  void setBottomSheetRadius(double v) {
    final double next = _bottomSheetRadiusVal(v);
    if (_bottomSheetRadius == next) return;
    _bottomSheetRadius = next;
    _persist();
    notifyListeners();
  }

  /// 내비게이션 바 그림자를 정한다(-1 = 프리셋 기본값, 0~8로 제한·즉시 적용·저장).
  void setNavBarElevation(double v) {
    final double next = _navBarElevationVal(v);
    if (_navBarElevation == next) return;
    _navBarElevation = next;
    _persist();
    notifyListeners();
  }

  /// 다이얼로그 모서리 둥글기를 정한다(-1 = 프리셋 기본값, 0~36으로 제한·즉시 적용·저장).
  void setDialogRadius(double v) {
    final double next = _dialogRadiusVal(v);
    if (_dialogRadius == next) return;
    _dialogRadius = next;
    _persist();
    notifyListeners();
  }

  /// 스낵바 그림자를 정한다(-1 = 프리셋 기본값, 0~12로 제한·즉시 적용·저장).
  void setSnackBarElevation(double v) {
    final double next = _snackBarElevationVal(v);
    if (_snackBarElevation == next) return;
    _snackBarElevation = next;
    _persist();
    notifyListeners();
  }

  /// 카드 모서리 둥글기를 정한다(-1 = 프리셋 기본값, 0~28로 제한·즉시 적용·저장).
  void setCardRadius(double v) {
    final double next = _cardRadiusVal(v);
    if (_cardRadius == next) return;
    _cardRadius = next;
    _persist();
    notifyListeners();
  }

  /// 카드·대화 상자 그림자 크기를 정한다(-1 = 프리셋 기본값, 0~8로 제한·즉시 적용·저장).
  void setCardElevation(double v) {
    final double next = _cardElevationVal(v);
    if (_cardElevation == next) return;
    _cardElevation = next;
    _persist();
    notifyListeners();
  }

  void setGalleryColumns(int v) {
    final int c = snapColumns(v);
    if (_galleryColumns == c) return;
    _galleryColumns = c;
    _persist();
    notifyListeners();
  }

  void setGalleryAxis(GalleryAxis v) {
    if (_galleryAxis == v) return;
    _galleryAxis = v;
    _persist();
    notifyListeners();
  }

  void setGalleryAlbumIds(Iterable<String> ids) {
    final Set<String> next = ids.toSet();
    if (setEquals(next, _galleryAlbumIds)) return;
    _galleryAlbumIds = next;
    _persist();
    notifyListeners();
  }

  void setPhotoLabel(PhotoLabel v) {
    if (_photoLabel == v) return;
    _photoLabel = v;
    if (v != PhotoLabel.none) _photoLabelLast = v;
    _persist();
    notifyListeners();
  }

  void setPhotoLabelSeconds(int v) {
    final int c = v.clamp(0, 10);
    if (_photoLabelSeconds == c) return;
    _photoLabelSeconds = c;
    _persist();
    notifyListeners();
  }

  void setPhotoLabelMinColumns(int v) {
    final int c = v.clamp(0, 24);
    if (_photoLabelMinColumns == c) return;
    _photoLabelMinColumns = c;
    _persist();
    notifyListeners();
  }

  void setDenseTapAction(DenseTapAction v) {
    if (_denseTapAction == v) return;
    _denseTapAction = v;
    _persist();
    notifyListeners();
  }

  void setEntryViewMode(EntryViewMode v) {
    if (_entryViewMode == v) return;
    _entryViewMode = v;
    // 타일 보기(그리드/엇갈림)를 고르면 되돌아올 방식으로도 기억한다.
    if (v == EntryViewMode.grid || v == EntryViewMode.staggered) {
      _lastTileMode = v;
    }
    _persist();
    notifyListeners();
  }

  /// 사용자가 고를 수 있는 보기(그리드/엇갈림 가로·세로·양방)를 한 번에 지정한다.
  void setTileView({required bool staggered, StaggerKind? kind}) {
    if (kind != null) _entryStaggerKind = kind;
    final EntryViewMode mode = staggered
        ? EntryViewMode.staggered
        : EntryViewMode.grid;
    _lastTileMode = mode;
    _entryViewMode = mode;
    _persist();
    notifyListeners();
  }

  void setEntryStaggerKind(StaggerKind v) {
    if (_entryStaggerKind == v) return;
    _entryStaggerKind = v;
    if (_entryViewMode != EntryViewMode.staggered) {
      _entryViewMode = EntryViewMode.staggered;
      _lastTileMode = EntryViewMode.staggered;
    }
    _persist();
    notifyListeners();
  }

  void setEntryColumns(int v) {
    final int c = v.clamp(2, 8);
    if (_entryColumns == c) return;
    _entryColumns = c;
    _persist();
    notifyListeners();
  }

  /// 폴더 기록이 없을 때 쓰는 전역 기본 정렬을 한 번에 지정한다.
  void setGallerySort(LocalSortBy by, bool asc) {
    if (_gallerySortBy == by && _gallerySortAsc == asc) return;
    _gallerySortBy = by;
    _gallerySortAsc = asc;
    _persist();
    notifyListeners();
  }

  /// 폴더별 설정을 기억하는 개수 상한(50~2000).
  void setFolderPrefsLimit(int v) {
    final int next = v.clamp(50, 2000);
    if (_folderPrefsLimit == next) return;
    _folderPrefsLimit = next;
    _persist();
    notifyListeners();
  }

  /// 탐색기에서 폴더를 옮길 때마다 저장되므로 리빌드를 유발하지 않고 저장만 한다.
  void setExplorerLastView({
    required List<String> ids,
    required List<String> names,
    required String rootId,
    required double scroll,
  }) {
    final int n = ids.length < names.length ? ids.length : names.length;
    final List<String> nextIds = ids.sublist(0, n);
    final List<String> nextNames = names.sublist(0, n);
    if (listEquals(nextIds, _explorerLastPathIds) &&
        listEquals(nextNames, _explorerLastPathNames) &&
        _explorerLastRootId == rootId &&
        _explorerLastScroll == scroll) {
      return;
    }
    _explorerLastPathIds = nextIds;
    _explorerLastPathNames = nextNames;
    _explorerLastRootId = rootId;
    _explorerLastScroll = scroll;
    _persist();
  }

  /// 줌아웃: 8열에서 더 좁히면 자세히 → 간결 목록으로.
  void zoomOutEntries() {
    if (_entryViewMode == EntryViewMode.detail) {
      _entryViewMode = EntryViewMode.compact;
    } else if (_entryViewMode == EntryViewMode.compact) {
      return;
    } else if (_entryColumns < 8) {
      _entryColumns += 1;
    } else {
      // 자세히로 넘어가기 전에 지금 타일 방식을 기억한다.
      _lastTileMode = _entryViewMode;
      _entryViewMode = EntryViewMode.detail;
    }
    _persist();
    notifyListeners();
  }

  /// 줌인: 간결 → 자세히 → (기억해 둔) 그리드/엇갈림 8..2열 순서로.
  void zoomInEntries() {
    if (_entryViewMode == EntryViewMode.compact) {
      _entryViewMode = EntryViewMode.detail;
    } else if (_entryViewMode == EntryViewMode.detail) {
      // 그리드로 되돌리지 않고, 들어가기 전 방식을 그대로 복원한다.
      _entryViewMode = (_lastTileMode == EntryViewMode.staggered)
          ? EntryViewMode.staggered
          : EntryViewMode.grid;
      _entryColumns = 8;
    } else if (_entryColumns > 2) {
      _entryColumns -= 1;
    } else {
      return;
    }
    _persist();
    notifyListeners();
  }

  /// 미리보기 스트립 흐름 방식(자유 스크롤 / 항목에 붙기).
  bool get previewStripFlow => _previewStripFlow;

  void setPreviewStripFlow(bool v) {
    if (_previewStripFlow == v) return;
    _previewStripFlow = v;
    _persist();
    notifyListeners();
  }

  void setScrubberHandleSeconds(int v) {
    final int c = v.clamp(0, 10);
    if (_scrubberHandleSeconds == c) return;
    _scrubberHandleSeconds = c;
    _persist();
    notifyListeners();
  }

  /// 스크러버 감도 곡선(0=지수, 1=제곱, 2=세제곱).
  void setScrubberCurveIndex(int v) {
    final int next = v.clamp(0, 2);
    if (_scrubberCurveIndex == next) return;
    _scrubberCurveIndex = next;
    _persist();
    notifyListeners();
  }

  /// 가장자리 고정 구간 무시 켜기/끄기.
  void setScrubberIgnoreEdgeZone(bool v) {
    if (_scrubberIgnoreEdgeZone == v) return;
    _scrubberIgnoreEdgeZone = v;
    _persist();
    notifyListeners();
  }

  void setScrubberEdgeZonePercent(int v) {
    final int value = v.clamp(0, 45);
    if (_scrubberEdgeZonePercent == value) return;
    _scrubberEdgeZonePercent = value;
    _persist();
    notifyListeners();
  }

  void setScrubberMinSensitivityPercent(double v) {
    final double value = v.clamp(0.01, 100.0).toDouble();
    if (_scrubberMinSensitivityPercent == value) return;
    _scrubberMinSensitivityPercent = value;
    _persist();
    notifyListeners();
  }

  void setReaderTwoPage(bool v) {
    if (_readerTwoPage == v) return;
    _readerTwoPage = v;
    _persist();
    notifyListeners();
  }

  void setReaderCrop(bool v) {
    if (_readerCrop == v) return;
    _readerCrop = v;
    _persist();
    notifyListeners();
  }

  /// 더블탭 이동 초(5/10/30). 목록 밖의 값은 가장 가까운 후보로 맞춘다.
  void setVideoSeekSeconds(int v) {
    final int next = snapVideoSeek(v);
    if (_videoSeekSeconds == next) return;
    _videoSeekSeconds = next;
    _persist();
    notifyListeners();
  }

  void setVideoDefaultSpeed(double v) {
    final double next = clampVideoSpeed(v);
    if (_videoDefaultSpeed == next) return;
    _videoDefaultSpeed = next;
    _persist();
    notifyListeners();
  }

  /// 자동 숨김 시간(0 = 끔, 최대 10초).
  void setVideoAutoHideSeconds(int v) {
    final int next = v.clamp(0, 10);
    if (_videoAutoHideSeconds == next) return;
    _videoAutoHideSeconds = next;
    _persist();
    notifyListeners();
  }

  void setVideoHold2x(bool v) {
    if (_videoHold2x == v) return;
    _videoHold2x = v;
    _persist();
    notifyListeners();
  }

  void setVideoResume(bool v) {
    if (_videoResume == v) return;
    _videoResume = v;
    _persist();
    notifyListeners();
  }

  void setVideoAutoplayNext(bool v) {
    if (_videoAutoplayNext == v) return;
    _videoAutoplayNext = v;
    _persist();
    notifyListeners();
  }

  void setVideoLoop(bool v) {
    if (_videoLoop == v) return;
    _videoLoop = v;
    _persist();
    notifyListeners();
  }

  void setVideoMuted(bool v) {
    if (_videoMuted == v) return;
    _videoMuted = v;
    _persist();
    notifyListeners();
  }

  void setVideoFill(bool v) {
    if (_videoFill == v) return;
    _videoFill = v;
    _persist();
    notifyListeners();
  }

  /// 5/10/30 중 [v]에 가장 가까운 값.
  static int snapVideoSeek(int v) {
    int best = videoSeekOptions.first;
    for (final int option in videoSeekOptions) {
      if ((option - v).abs() < (best - v).abs()) best = option;
    }
    return best;
  }

  /// 0.5~2.0으로 자른다(비정상 값은 1.0).
  static double clampVideoSpeed(double v) {
    if (!v.isFinite || v <= 0) return 1.0;
    return v.clamp(0.5, 2.0).toDouble();
  }

  void setBookPreviewCount(int v) {
    final int c = v.clamp(1, 8);
    if (_bookPreviewCount == c) return;
    _bookPreviewCount = c;
    _persist();
    notifyListeners();
  }

  /// 외부 앱에서 연 책의 미리보기 옵트인.
  void setExternalBookPreview(bool v) {
    if (_externalBookPreview == v) return;
    _externalBookPreview = v;
    _persist();
    notifyListeners();
  }

  void setRecordOtherFiles(bool v) {
    if (_recordOtherFiles == v) return;
    _recordOtherFiles = v;
    _persist();
    notifyListeners();
  }

  void setTabOrder(List<String> order) {
    final List<String> next = normalizeTabOrder(order);
    if (listEquals(next, _tabOrder)) return;
    _tabOrder = next;
    _persist();
    notifyListeners();
  }

  void setTabHidden(String id, bool hidden) {
    if (id == AppTab.home) return;
    if (_hiddenTabs.contains(id) == hidden) return;
    if (hidden) {
      _hiddenTabs.add(id);
    } else {
      _hiddenTabs.remove(id);
    }
    _persist();
    notifyListeners();
  }

  void setStartTabId(String id) {
    if (!AppTab.all.contains(id)) return;
    if (_startTabId == id) return;
    _startTabId = id;
    _persist();
    notifyListeners();
  }

  void setStartWithLastTab(bool v) {
    if (_startWithLastTab == v) return;
    _startWithLastTab = v;
    _persist();
    notifyListeners();
  }

  void setHomeOrder(List<String> order) {
    final List<String> next = normalizeHomeOrder(order);
    if (listEquals(next, _homeOrder)) return;
    _homeOrder = next;
    _persist();
    notifyListeners();
  }

  /// 홈 카드를 숨기거나 다시 표시한다. 최소 한 장은 남긴다.
  bool setHomeCardHidden(String id, bool hidden) {
    if (!HomeCardId.all.contains(id)) return false;
    if (_homeHidden.contains(id) == hidden) return true;
    if (hidden && visibleHomeCards.length <= 1) return false;
    if (hidden) {
      _homeHidden.add(id);
    } else {
      _homeHidden.remove(id);
    }
    _persist();
    notifyListeners();
    return true;
  }

  void resetHomeLayout() {
    if (listEquals(_homeOrder, HomeCardId.all) && _homeHidden.isEmpty) return;
    _homeOrder = <String>[...HomeCardId.all];
    _homeHidden = <String>{};
    _persist();
    notifyListeners();
  }

  /// 앱 종료 시마다 저장되므로 리빌드를 유발하지 않고 저장만 한다.
  void setLastTabId(String id) {
    if (!AppTab.all.contains(id)) return;
    if (_lastTabId == id) return;
    _lastTabId = id;
    _persist();
  }

  void _persist() {
    SharedPreferences.getInstance().then((SharedPreferences p) {
      p.setInt('themeMode', _themeMode.index);
      p.setInt('themePreset', _themePreset.index);
      p.setInt('themeSeed', _themeSeed);
      p.setDouble('uiTextScale', _uiTextScale);
      p.setBool('themeAnimation', _themeAnimation);
      p.setDouble('cardRadius', _cardRadius);
      p.setDouble('cardElevation', _cardElevation);
      p.setBool('darkAmoled', _darkAmoled);
      p.setDouble('seedSaturation', _seedSaturation);
      p.setInt('navIndicator', _navIndicator);
      p.setInt('navLabel', _navLabel);
      p.setDouble('bgTint', _bgTint);
      p.setBool('ripple', _ripple);
      p.setDouble('seedLightness', _seedLightness);
      p.setDouble('iconScale', _iconScale);
      p.setDouble('density', _density);
      p.setDouble('navBarHeight', _navBarHeight);
      p.setDouble('buttonRadius', _buttonRadius);
      p.setBool('showDividers', _showDividers);
      p.setDouble('appBarHeight', _appBarHeight);
      p.setDouble('appBarTitleSize', _appBarTitleSize);
      p.setBool('cardBorder', _cardBorder);
      p.setDouble('navLabelScale', _navLabelScale);
      p.setDouble('tabLabelScale', _tabLabelScale);
      p.setDouble('sliderTrackHeight', _sliderTrackHeight);
      p.setDouble('cardMarginScale', _cardMarginScale);
      p.setDouble('snackBarRadius', _snackBarRadius);
      p.setDouble('fabRadius', _fabRadius);
      p.setDouble('appBarScrolledElevation', _appBarScrolledElevation);
      p.setDouble('chipRadius', _chipRadius);
      p.setDouble('bottomSheetRadius', _bottomSheetRadius);
      p.setDouble('navBarElevation', _navBarElevation);
      p.setDouble('dialogRadius', _dialogRadius);
      p.setDouble('snackBarElevation', _snackBarElevation);
      p.setInt('appLanguage', _appLanguage.index);
      p.setInt('galleryColumns', _galleryColumns);
      p.setInt('galleryAxis', _galleryAxis.index);
      p.setBool('readerTwoPage', _readerTwoPage);
      p.setBool('readerCrop', _readerCrop);
      p.setInt('videoSeekSeconds', _videoSeekSeconds);
      p.setDouble('videoDefaultSpeed', _videoDefaultSpeed);
      p.setInt('videoAutoHideSeconds', _videoAutoHideSeconds);
      p.setBool('videoHold2x', _videoHold2x);
      p.setBool('videoResume', _videoResume);
      p.setBool('videoAutoplayNext', _videoAutoplayNext);
      p.setBool('videoLoop', _videoLoop);
      p.setBool('videoMuted', _videoMuted);
      p.setBool('videoFill', _videoFill);
      p.setInt('bookPreviewCount', _bookPreviewCount);
      p.setBool('externalBookPreview', _externalBookPreview);
      p.setBool('recordOtherFiles', _recordOtherFiles);
      p.setInt('photoSort', _photoSort.index);
      p.setStringList('galleryAlbumIds', _galleryAlbumIds.toList());
      p.setString('fsMode', _fsMode);
      p.setString('safUri', _safUri);
      p.setString('safName', _safName);
      p.setInt('photoLabel', _photoLabel.index);
      p.setInt('photoLabelSeconds', _photoLabelSeconds);
      p.setInt('photoLabelMinColumns', _photoLabelMinColumns);
      p.setInt('scrubberHandleSeconds', _scrubberHandleSeconds);
      p.setBool('previewStripFlow', _previewStripFlow);
      p.setInt('scrubberCurveIndex', _scrubberCurveIndex);
      p.setBool('scrubberIgnoreEdgeZone', _scrubberIgnoreEdgeZone);
      p.setInt('scrubberEdgeZonePercent', _scrubberEdgeZonePercent);
      p.setDouble(
        'scrubberMinSensitivityPercent',
        _scrubberMinSensitivityPercent,
      );
      p.remove('scrubberMinSensitivity');
      p.setInt('denseTapAction', _denseTapAction.index);
      p.setInt('entryViewMode', _entryViewMode.index);
      p.setInt('entryColumns', _entryColumns);
      p.setInt('entryStaggerKind', _entryStaggerKind.index);
      p.setInt('gallerySortBy', _gallerySortBy.index);
      p.setBool('gallerySortAsc', _gallerySortAsc);
      p.setInt('folderPrefsLimit', _folderPrefsLimit);
      p.setInt('lastTileMode', _lastTileMode.index);
      p.setInt('explorerRootMode', _explorerRootMode.index);
      p.setBool('gallerySplitFolders', _gallerySplitFolders);
      p.setBool('galleryContentLabels', _galleryContentLabels);
      final bool? aspectTiles = _galleryAspectTiles;
      if (aspectTiles == null) {
        p.remove('galleryAspectTiles');
      } else {
        p.setBool('galleryAspectTiles', aspectTiles);
      }
      p.setBool('invertLabelOnBright', _invertLabelOnBright);
      p.setInt('networkConcurrency', _networkConcurrency);
      p.setInt('thumbCacheMb', _thumbCacheMb);
      p.setString('gdriveServerClientId', _gdriveServerClientId);
      p.setBool('gdriveNative', _gdriveNative);
      p.setString('gdriveClientId', _gdriveClientId);
      p.setString('gdriveClientSecret', _gdriveClientSecret);
      p.setString('gdriveRefreshToken', _gdriveRefreshToken);
      p.setString('gdriveAccount', _gdriveAccount);
      p.setString('megaSessionId', _megaSessionId);
      p.setString('megaMasterKey', _megaMasterKey);
      p.setString('megaSessionEmail', _megaSessionEmail);
      p.setBool('backToHome', _backToHome);
      p.setDouble('labelFontScale', _labelFontScale);
      p.setDouble('labelFontScaleGallery', _labelFontScaleGallery);
      p.setDouble('labelFontScaleFavorites', _labelFontScaleFavorites);
      p.setBool('labelFontPerTab', _labelFontPerTab);
      p.setInt('labelMinColumnsFolder', _labelMinColumnsFolder);
      p.setInt('labelMinColumnsBook', _labelMinColumnsBook);
      p.setInt('labelMinColumnsSupported', _labelMinColumnsSupported);
      p.setInt('labelMinColumnsUnsupported', _labelMinColumnsUnsupported);
      p.setInt('photoLabelLast', _photoLabelLast.index);
      p.setStringList('explorerLastPathIds', _explorerLastPathIds);
      p.setStringList('explorerLastPathNames', _explorerLastPathNames);
      p.setString('explorerLastRootId', _explorerLastRootId);
      p.setDouble('explorerLastScroll', _explorerLastScroll);
      p.setStringList('tabOrder', _tabOrder);
      p.setStringList('hiddenTabs', _hiddenTabs.toList());
      p.setString('startTabId', _startTabId);
      p.setBool('startWithLastTab', _startWithLastTab);
      p.setString('lastTabId', _lastTabId);
      p.setStringList('homeOrder', _homeOrder);
      p.setStringList('homeHidden', _homeHidden.toList());
    });
  }
}
