import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'annotations.dart';
import '../platform/fs.dart';
import '../platform/pdf_source.dart';

/// يحفظ ملف PDF جديدًا:
/// - الصفحات بدون تعديل تبقى كما هي تمامًا (النص قابل للبحث والنسخ).
/// - الصفحات المعدّلة تُرسم كصورة عالية الدقة مع التعديلات فوقها.
class PdfExporter {
  static const double _scale = 2.5; // ≈180 نقطة في البوصة، واضحة عند الطباعة

  static Future<void> export({
    required String sourcePath,
    required Map<int, List<Annot>> annots, // رقم الصفحة يبدأ من 0
    required String outPath,
    void Function(double progress)? onProgress,
  }) async {
    final src = await openPdf(sourcePath);
    final temps = <PdfDocument>[];
    try {
      final pages = <PdfPage>[];
      final edited = annots.entries.where((e) => e.value.isNotEmpty).length;
      var done = 0;
      for (var i = 0; i < src.pages.length; i++) {
        final page = src.pages[i];
        final list = annots[i];
        if (list == null || list.isEmpty) {
          pages.add(page);
          continue;
        }
        final jpeg = await _renderPage(page, list);
        final doc = await PdfDocument.createFromJpegData(
          jpeg,
          width: page.width,
          height: page.height,
          sourceName: 'edited_${i}_${DateTime.now().microsecondsSinceEpoch}',
        );
        temps.add(doc);
        pages.add(doc.pages.first);
        onProgress?.call(++done / (edited + 1));
      }

      final out = await PdfDocument.createNew(sourceName: outPath);
      temps.add(out);
      out.pages = pages;
      final bytes = await out.encodePdf();
      await Fs.write(outPath, bytes);
      onProgress?.call(1);
    } finally {
      for (final d in temps) {
        await d.dispose();
      }
      await src.dispose();
    }
  }

  static Future<Uint8List> _renderPage(PdfPage page, List<Annot> list) async {
    final w = (page.width * _scale).round();
    final h = (page.height * _scale).round();
    final rendered = await page.render(
      fullWidth: w.toDouble(),
      fullHeight: h.toDouble(),
      backgroundColor: 0xFFFFFFFF,
    );
    if (rendered == null) throw Exception('تعذّر تجهيز الصفحة');
    final base = await rendered.createImage();
    rendered.dispose();

    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = Colors.white,
    );
    canvas.drawImage(base, Offset.zero, Paint());
    paintAnnots(canvas, Size(w.toDouble(), h.toDouble()), list);
    final composed = await rec.endRecording().toImage(w, h);
    base.dispose();

    final data = await composed.toByteData(format: ui.ImageByteFormat.rawRgba);
    composed.dispose();
    final image = img.Image.fromBytes(
      width: w,
      height: h,
      bytes: data!.buffer,
      numChannels: 4,
    );
    return img.encodeJpg(image, quality: 88);
  }
}
