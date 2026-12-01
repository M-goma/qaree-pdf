
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'fs.dart';

/// يفتح ملف PDF من مساره على أي منصة (على الويب يُقرأ من مخزن المتصفح)
Future<PdfDocument> openPdf(String path) async => kIsWeb
    ? PdfDocument.openData(await Fs.read(path), sourceName: path)
    : PdfDocument.openFile(path);

/// مرجع للعارض
PdfDocumentRef pdfRef(String path) => kIsWeb
    ? PdfDocumentRefByLoader((_) => openPdf(path),
        key: PdfDocumentRefKey(path, [Fs.modified(path)?.millisecondsSinceEpoch]))
    : PdfDocumentRefFile(path);

/// صورة من ملف على أي منصة
class FsImage extends StatelessWidget {
  const FsImage(this.path, {super.key, this.fit});
  final String path;
  final BoxFit? fit;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
        future: Fs.read(path),
        builder: (_, s) => s.hasData
            ? Image.memory(s.data!, fit: fit, gaplessPlayback: true)
            : const SizedBox.shrink(),
      );
}
