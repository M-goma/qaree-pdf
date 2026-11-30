import 'package:flutter_test/flutter_test.dart';
import 'package:qaree_pdf/services/doc_kind.dart';

void main() {
  test('file types are detected from the name', () {
    expect(DocKind.of('عقد.PDF'), DocKind.pdf);
    expect(DocKind.of('/a/b/خطة.docx'), DocKind.docx);
    expect(DocKind.of('رواتب.xlsx'), DocKind.xlsx);
    expect(DocKind.of('عرض.pptx'), DocKind.pptx);
    expect(DocKind.of('قديم.doc'), DocKind.legacy);
    expect(DocKind.of('قديم.xls'), DocKind.legacy);
    expect(DocKind.of('صورة.png'), DocKind.unknown);
    expect(DocKind.docx.isOffice, isTrue);
    expect(DocKind.pdf.isOffice, isFalse);
  });
}
