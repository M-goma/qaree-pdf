import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/editor/annotations.dart';
import 'package:qaree_pdf/editor/page_text.dart';
import 'package:qaree_pdf/editor/pdf_exporter.dart';

Future<void> _font(String family, String path) async {
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

void main() {
  testWidgets('replace existing text', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      await _font('NotoSansArabic', 'assets/fonts/NotoSansArabic.ttf');
      await _font('NotoNaskhArabic', 'assets/fonts/NotoNaskhArabic.ttf');
      final doc = await PdfDocument.openFile('test/sample.pdf');
      final page = doc.pages[0];
      final g = await PageTextGeometry.load(page);
      expect(g.isEmpty, isFalse);
      final r = await page.render(fullWidth: page.width * 2, fullHeight: page.height * 2, backgroundColor: 0xFFFFFFFF);
      final img = await r!.createImage();
      final px = (await PagePixels.from(img))!;

      ReplaceAnnot make(TextPick p, String text, {bool bold = false}) {
        final (bg, fg) = px.sample(p.rect);
        final fontPx = p.rect.height / p.lines * page.height * 0.86;
        return ReplaceAnnot(p.rect.topLeft, size: p.rect.size, text: text,
            background: bg, color: fg, fontSize: fontPx / page.width, lines: p.lines, bold: bold);
      }

      final title = g.region(const Rect.fromLTRB(0.4, 0.03, 0.99, 0.09))!;
      // كلمة واحدة من السطر الأول للفقرة
      final para = g.region(const Rect.fromLTRB(0.02, 0.10, 0.99, 0.125))!;
      debugPrint('title ${title.rect} lines=${title.lines}; para ${para.rect} lines=${para.lines}');
      final (_, titleFg) = px.sample(title.rect);
      debugPrint('title color $titleFg');
      expect(titleFg.r > titleFg.b, isTrue); // العنوان أحمر
      final annots = <int, List<Annot>>{
        0: [
          make(title, 'الباب الأول: مهارات القراءة', bold: true),
          make(para, 'هذا السطر تم تعديله من داخل التطبيق ليظهر كأنه مكتوب في الملف الأصلي.'),
        ],
      };
      final out = '${Directory.systemTemp.path}/replaced.pdf';
      await PdfExporter.export(sourcePath: 'test/sample.pdf', annots: annots, outPath: out);
      final res = await PdfDocument.openFile(out);
      final p0 = res.pages[0];
      final rr = await p0.render(fullWidth: 900, fullHeight: 900 * p0.height / p0.width, backgroundColor: 0xFFFFFFFF);
      final ui.Image oi = await rr!.createImage();
      final png = await oi.toByteData(format: ui.ImageByteFormat.png);
      File('/tmp/replaced.png').writeAsBytesSync(png!.buffer.asUint8List());
      await res.dispose();
      await doc.dispose();
    });
  });
}
