import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/editor/annotations.dart';
import 'package:qaree_pdf/editor/pdf_exporter.dart';

void main() {
  testWidgets('export signed PDF keeps pages and text', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      // توقيع وهمي
      final rec = ui.PictureRecorder();
      Canvas(rec).drawLine(const Offset(5, 30), const Offset(150, 10),
          Paint()..color = const Color(0xFF0D47A1)..strokeWidth = 4);
      final sig = await rec.endRecording().toImage(160, 40);

      final ink = InkAnnot(color: Colors.red, width: .004)
        ..points.addAll(const [Offset(.1, .1), Offset(.5, .2), Offset(.8, .1)]);
      final annots = <int, List<Annot>>{
        0: [
          ink,
          TextAnnot(const Offset(.1, .5), text: 'تمت الموافقة', color: Colors.blue),
          ImageAnnot(const Offset(.5, .8), image: sig),
        ],
      };
      final out = '${Directory.systemTemp.path}/signed_test.pdf';
      await PdfExporter.export(
          sourcePath: 'test/sample.pdf', annots: annots, outPath: out);

      final src = await PdfDocument.openFile('test/sample.pdf');
      final res = await PdfDocument.openFile(out);
      expect(res.pages.length, src.pages.length);
      // الصفحة الأولى أصبحت صورة، والثانية بقي نصها كما هو
      final t2 = await res.pages[1].loadText();
      final o2 = await src.pages[1].loadText();
      expect(o2!.fullText.length > 50, isTrue);
      expect(t2!.fullText, o2.fullText);
      final t1 = await res.pages[0].loadText();
      debugPrint('edited page text length: ${t1?.fullText.length ?? 0}');
      expect((res.pages[0].width - src.pages[0].width).abs() < 1, isTrue);
      // حفظ صورة للصفحة الأولى للمراجعة
      final img = await res.pages[0].render(fullWidth: 600, fullHeight: 600 * res.pages[0].height / res.pages[0].width, backgroundColor: 0xFFFFFFFF);
      final ui.Image uiImg = await img!.createImage();
      final png = await uiImg.toByteData(format: ui.ImageByteFormat.png);
      await File('${Directory.systemTemp.path}/signed_page1.png').writeAsBytes(png!.buffer.asUint8List());
      debugPrint('OUT ${File(out).lengthSync()} bytes, pages ${res.pages.length}');
      await src.dispose();
      await res.dispose();
    });
  });
}
