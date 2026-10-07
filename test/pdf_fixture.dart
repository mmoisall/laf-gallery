import 'dart:io';
import 'dart:typed_data';

/// 최소 PDF(페이지 여러 장)를 만든다.
///
/// pdfium이 실제로 열 수 있도록 xref 오프셋까지 정확히 계산한다.
Uint8List buildPdf(int pageCount) {
  final StringBuffer sb = StringBuffer();
  final List<int> offsets = <int>[];
  // 객체 번호: 1=Catalog, 2=Pages, 3..=각 페이지, 그 뒤 Contents, 마지막 Font.
  final int fontNum = 3 + pageCount * 2;
  void obj(int num, String body) {
    while (offsets.length < num) {
      offsets.add(0);
    }
    offsets[num - 1] = sb.length;
    sb.write('$num 0 obj\n$body\nendobj\n');
  }

  final List<int> kids = <int>[
    for (int i = 0; i < pageCount; i++) 3 + i * 2,
  ];
  obj(1, '<</Type/Catalog/Pages 2 0 R>>');
  obj(
    2,
    '<</Type/Pages/Kids[${kids.map((int k) => '$k 0 R').join(' ')}]'
    '/Count $pageCount>>',
  );
  for (int i = 0; i < pageCount; i++) {
    final int pageNum = 3 + i * 2;
    final int contentNum = pageNum + 1;
    obj(
      pageNum,
      '<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 400]'
      '/Contents $contentNum 0 R/Resources<</Font<</F1 $fontNum 0 R>>>>>>',
    );
    final String text = 'Page ${i + 1}';
    final String stream = 'BT /F1 24 Tf 30 200 Td ($text) Tj ET';
    obj(
      contentNum,
      '<</Length ${stream.length}>>\nstream\n$stream\nendstream',
    );
  }
  obj(fontNum, '<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>');

  final int xrefAt = sb.length;
  final StringBuffer xref = StringBuffer();
  xref.write('xref\n0 ${fontNum + 1}\n');
  xref.write('0000000000 65535 f \n');
  for (int i = 0; i < fontNum; i++) {
    xref.write('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  xref.write('trailer\n<</Size ${fontNum + 1}/Root 1 0 R>>\n');
  xref.write('startxref\n$xrefAt\n%%EOF\n');

  return Uint8List.fromList(
    <int>[...'%PDF-1.4\n'.codeUnits, ...sb.toString().codeUnits,
        ...xref.toString().codeUnits],
  );
}

/// 임시 폴더에 PDF 파일을 만들고 경로를 돌려준다.
String writePdf(Directory dir, String name, int pageCount) {
  final File f = File('${dir.path}${Platform.pathSeparator}$name');
  f.writeAsBytesSync(buildPdf(pageCount));
  return f.path;
}
