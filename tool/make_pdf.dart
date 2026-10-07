// 검증용 다중 페이지 PDF를 만든다(에뮬레이터 스모크 테스트용).
// 사용: dart run tool/make_pdf.dart <출력경로> [페이지수]
import 'dart:io';

import '../test/pdf_fixture.dart';

void main(List<String> args) {
  final String out = args.isNotEmpty ? args[0] : 'build/laf_multi.pdf';
  final int pages = args.length > 1 ? int.parse(args[1]) : 6;
  final File f = File(out);
  f.parent.createSync(recursive: true);
  f.writeAsBytesSync(buildPdf(pages));
  stdout.writeln('wrote ${f.path} (${pages}p, ${f.lengthSync()} bytes)');
}
