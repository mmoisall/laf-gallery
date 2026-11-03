/// 갤러리모드가 보여줄 범위.
enum GalleryScope {
  /// 기기 사진 전체(MediaStore 사진 화면).
  devicePhotos,

  /// 저장소를 폴더로 훑으면서 미디어만 보는 탐색기(갤모드).
  deviceMedia,

  /// 로컬 저장소의 한 폴더.
  folder,

  /// 저장된 SMB/FTP 서버.
  network,
}

/// 홈 등에서 탐색기 탭(갤러리모드)으로 보내는 열기 요청.
class GalleryRequest {
  final GalleryScope scope;

  /// [GalleryScope.folder]일 때 열 폴더 경로(없으면 저장소 루트).
  final String? path;

  const GalleryRequest.devicePhotos()
      : scope = GalleryScope.devicePhotos,
        path = null;

  /// 저장소를 폴더로 훑으면서 미디어만 보는 탐색기(갤모드).
  const GalleryRequest.deviceMedia()
      : scope = GalleryScope.deviceMedia,
        path = null;

  const GalleryRequest.folder([this.path]) : scope = GalleryScope.folder;

  /// 네트워크 서버([SavedServer.id])를 탐색기 갤러리모드로 연다.
  ///
  /// 서버 id는 [path]에 담아 셸의 상태 키로도 함께 쓴다.
  const GalleryRequest.network(String serverId)
      : scope = GalleryScope.network,
        path = serverId;

  @override
  String toString() => 'GalleryRequest($scope, $path)';
}
