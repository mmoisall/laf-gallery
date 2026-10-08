/// 경로에서 담긴 폴더를 뽑는 공용 도우미.
///
/// 즐겨찾기·기록·미리보기처럼 여러 화면이 같은 규칙으로 폴더를 계산해야 한다.
/// 구분자는 원래 문자열 그대로 둔다(경로를 식별자로 쓸 때 값이 달라지지 않게).
///
/// 경로가 없으면 빈 문자열.
String parentOf(String path) {
  for (int i = path.length - 1; i > 0; i--) {
    final String ch = path[i];
    if (ch == '/' || ch == '\\') return path.substring(0, i);
  }
  return '';
}
