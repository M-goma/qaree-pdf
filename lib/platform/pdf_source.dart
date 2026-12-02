
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'fs.dart';

/// كلمات سر الملفات المحمية (في الذاكرة فقط أثناء فتح التطبيق، ولا تُحفظ أبدًا)
class PdfPasswords {
  static final _map = <String, String>{};
  static String? of(String path) => _map[path];
  static void set(String path, String pw) => _map[path] = pw;
  static bool isProtected(String path) => _map.containsKey(path);
}

/// يفتح ملف PDF من مساره على أي منصة (على الويب يُقرأ من مخزن المتصفح)
Future<PdfDocument> openPdf(String path) async {
  final pw = PdfPasswords.of(path);
  PdfPasswordProvider? provider = pw == null ? null : () => pw;
  return kIsWeb
      ? PdfDocument.openData(await Fs.read(path), sourceName: path, passwordProvider: provider)
      : PdfDocument.openFile(path, passwordProvider: provider);
}

/// مرجع للعارض. [askPassword] يُستدعى لو الملف محمي بكلمة سر
PdfDocumentRef pdfRef(String path, {Future<String?> Function()? askPassword}) {
  Future<String?> provider() async {
    final pw = await askPassword?.call();
    if (pw != null) PdfPasswords.set(path, pw);
    return pw;
  }

  return kIsWeb
      ? PdfDocumentRefByLoader(
          (_) async => PdfDocument.openData(await Fs.read(path), sourceName: path, passwordProvider: provider),
          key: PdfDocumentRefKey(path, [Fs.modified(path)?.millisecondsSinceEpoch]))
      : PdfDocumentRefFile(path, passwordProvider: provider);
}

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
