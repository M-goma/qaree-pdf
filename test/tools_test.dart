import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/services/pdf_tools.dart';

void main() {
  final tmp = Directory.systemTemp.createTempSync('tools');

  testWidgets('merge keeps all pages in order and their text', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final out = '${tmp.path}/merged.pdf';
      await PdfTools.merge(['test/sample.pdf', 'test/sample.pdf'], outPath: out);
      final src = await PdfDocument.openFile('test/sample.pdf');
      final m = await PdfDocument.openFile(out);
      expect(m.pages.length, src.pages.length * 2);
      final a = await src.pages[2].loadText();
      final b = await m.pages[src.pages.length + 2].loadText();
      expect(b!.fullText, a!.fullText);
      await src.dispose();
      await m.dispose();
    });
  });

  testWidgets('merge rejects a single file and broken files', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      expect(() => PdfTools.merge(['test/sample.pdf']), throwsA(isA<PdfToolException>()));
      final bad = File('${tmp.path}/bad.pdf')..writeAsStringSync('not a pdf');
      await expectLater(PdfTools.merge(['test/sample.pdf', bad.path], outPath: '${tmp.path}/x.pdf'),
          throwsA(isA<PdfToolException>()));
    });
  });

  testWidgets('images become pages with the right shape', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final portrait = img.Image(width: 1200, height: 1600)..clear(img.ColorRgb8(200, 30, 30));
      final landscape = img.Image(width: 3000, height: 2000)..clear(img.ColorRgb8(30, 30, 200));
      final p1 = '${tmp.path}/p.jpg', p2 = '${tmp.path}/l.png';
      File(p1).writeAsBytesSync(img.encodeJpg(portrait));
      File(p2).writeAsBytesSync(img.encodePng(landscape));
      final out = '${tmp.path}/images.pdf';
      await PdfTools.imagesToPdf([p1, p2], outPath: out);
      final d = await PdfDocument.openFile(out);
      expect(d.pages.length, 2);
      expect(d.pages[0].width, closeTo(595, 1));
      expect(d.pages[0].height, closeTo(595 * 1600 / 1200, 2));
      expect(d.pages[1].height, closeTo(595 * 2000 / 3000, 2));
      await d.dispose();
    });
  });

  testWidgets('rearrange: delete, reorder, rotate, extract', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final src = await PdfDocument.openFile('test/sample.pdf');
      final texts = [for (final p in src.pages) (await p.loadText())!.fullText];
      final out = '${tmp.path}/re.pdf';
      // الصفحة 3 أولًا، ثم 1 مدوّرة 90°، وحذف الباقي
      await PdfTools.rearrange('test/sample.pdf', [(2, 0), (0, 1)], out);
      final d = await PdfDocument.openFile(out);
      expect(d.pages.length, 2);
      expect((await d.pages[0].loadText())!.fullText, texts[2]);
      expect(d.pages[1].rotation, PdfPageRotation.clockwise90);
      // بعد التدوير يتبادل العرض والارتفاع
      expect(d.pages[1].width, closeTo(src.pages[0].height, 1));
      await d.dispose();
      await src.dispose();
      expect(() => PdfTools.rearrange('test/sample.pdf', [], out), throwsA(isA<PdfToolException>()));
    });
  });

  testWidgets('camera orientation (EXIF) is respected and manual rotation works', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      // صورة مخزّنة بالعرض (1600×1200) لكن الكاميرا سجّلت أنها رأسية (EXIF = 6)
      final raw = img.Image(width: 1600, height: 1200)..clear(img.ColorRgb8(240, 240, 240));
      raw.exif.imageIfd.orientation = 6;
      final p = '${tmp.path}/exif.jpg';
      File(p).writeAsBytesSync(img.encodeJpg(raw));
      final out1 = '${tmp.path}/exif.pdf';
      await PdfTools.imagesToPdf([p], outPath: out1);
      final d1 = await PdfDocument.openFile(out1);
      expect(d1.pages[0].height > d1.pages[0].width, isTrue, reason: 'يجب أن تظهر رأسية كما في الكاميرا');
      await d1.dispose();
      // تدوير يدوي مرة واحدة (90°) يجعلها بالعرض
      final out2 = '${tmp.path}/exif_rot.pdf';
      await PdfTools.imagesToPdf([p], outPath: out2, quarters: [1]);
      final d2 = await PdfDocument.openFile(out2);
      expect(d2.pages[0].width > d2.pages[0].height, isTrue);
      await d2.dispose();
    });
  });
}
