import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../platform/env.dart';
import '../platform/fs.dart';
import '../platform/pdf_source.dart';
import 'local_library.dart';
import 'pdf_tools.dart';

enum WatermarkStyle {
  diagonal('مائل كبير'),
  tiled('متكرر'),
  corner('ختم صغير');

  const WatermarkStyle(this.label);
  final String label;
}

enum NumberFormatStyle {
  pageOfTotal('صفحة 1 من 10'),
  plain('1'),
  dashed('- 1 -');

  const NumberFormatStyle(this.label);
  final String label;
}

/// إعدادات العلامة المائية وأرقام الصفحات
class StampOptions {
  StampOptions({
    this.text = '',
    this.color = const Color(0xFFD32F2F),
    this.opacity = 0.22,
    this.style = WatermarkStyle.diagonal,
    this.numbers = false,
    this.numberFormat = NumberFormatStyle.pageOfTotal,
    this.startAt = 1,
  });
  String text;
  Color color;
  double opacity;
  WatermarkStyle style;
  bool numbers;
  NumberFormatStyle numberFormat;
  int startAt;

  bool get hasWatermark => text.trim().isNotEmpty;

  String numberLabel(int page, int total) => switch (numberFormat) {
        NumberFormatStyle.pageOfTotal => 'صفحة $page من $total',
        NumberFormatStyle.plain => '$page',
        NumberFormatStyle.dashed => '- $page -',
      };
}

/// يرسم العلامة المائية وأرقام الصفحات فوق صفحة بحجم [size] (يُستخدم للمعاينة وللحفظ)
void paintStamp(Canvas canvas, Size size, StampOptions o, {required int page, required int total}) {
  final unit = size.width / 595; // 1 = عرض صفحة A4 بالنقاط
  if (o.hasWatermark) {
    final color = o.color.withValues(alpha: o.opacity);
    ui.Paragraph para(double fontSize) {
      final b = ui.ParagraphBuilder(ui.ParagraphStyle(
        textAlign: TextAlign.center,
        textDirection: RegExp(r'[؀-ۿ]').hasMatch(o.text) ? TextDirection.rtl : TextDirection.ltr,
        fontFamily: 'NotoSansArabic',
        fontWeight: FontWeight.w800,
        fontSize: fontSize,
        maxLines: 2,
      ))
        ..pushStyle(ui.TextStyle(color: color, fontFamily: 'NotoSansArabic', fontWeight: FontWeight.w800, fontSize: fontSize))
        ..addText(o.text.trim());
      return b.build()..layout(ui.ParagraphConstraints(width: size.width * 1.2));
    }

    switch (o.style) {
      case WatermarkStyle.diagonal:
        // حجم الخط يناسب طول الكلام حتى لا يخرج عن الصفحة
        final fs = math.min(150 * unit, size.width * 1.35 / math.max(o.text.trim().length, 3));
        final p = para(fs);
        canvas.save();
        canvas.translate(size.width / 2, size.height / 2);
        canvas.rotate(-math.atan2(size.height, size.width));
        canvas.drawParagraph(p, Offset(-p.width / 2, -p.height / 2));
        canvas.restore();
      case WatermarkStyle.tiled:
        final p = para(26 * unit);
        final w = p.longestLine + 80 * unit, h = p.height + 90 * unit;
        canvas.save();
        canvas.translate(size.width / 2, size.height / 2);
        canvas.rotate(-math.pi / 6);
        final reach = math.sqrt(size.width * size.width + size.height * size.height) / 2 + w;
        var row = 0;
        for (var y = -reach; y < reach; y += h, row++) {
          for (var x = -reach + (row.isOdd ? w / 2 : 0); x < reach; x += w) {
            canvas.drawParagraph(p, Offset(x - p.width / 2, y));
          }
        }
        canvas.restore();
      case WatermarkStyle.corner:
        final p = para(18 * unit);
        final pad = 10 * unit;
        final r = Rect.fromLTWH(size.width - p.longestLine - 40 * unit - pad * 2, 24 * unit, p.longestLine + pad * 2, p.height + pad);
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, Radius.circular(8 * unit)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 * unit
            ..color = o.color.withValues(alpha: math.min(1, o.opacity * 3)),
        );
        final solid = para(18 * unit);
        canvas.drawParagraph(solid, Offset(r.center.dx - solid.width / 2, r.top + pad / 2));
    }
  }
  if (o.numbers) {
    final label = o.numberLabel(page + o.startAt - 1, total + o.startAt - 1);
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: TextAlign.center, textDirection: TextDirection.rtl, fontSize: 10 * unit))
      ..pushStyle(ui.TextStyle(color: const Color(0xFF444444), fontFamily: 'NotoSansArabic', fontSize: 10 * unit))
      ..addText(label);
    final p = b.build()..layout(ui.ParagraphConstraints(width: size.width));
    canvas.drawParagraph(p, Offset(0, size.height - 30 * unit));
  }
}

/// يحفظ نسخة من الملف بالعلامة المائية و/أو أرقام الصفحات
class PdfStamp {
  static const double _scale = 2.5; // ≈180 نقطة في البوصة: واضح عند الطباعة

  static Future<(String, String)> apply(String sourcePath, String name, StampOptions o,
      {void Function(int done, int total)? onProgress}) async {
    if (!o.hasWatermark && !o.numbers) throw PdfToolException('اكتب نص العلامة المائية أو فعّل أرقام الصفحات');
    final src = await openPdf(sourcePath);
    final docs = <PdfDocument>[src];
    try {
      final pages = <PdfPage>[];
      final total = src.pages.length;
      for (var i = 0; i < total; i++) {
        final page = src.pages[i];
        final w = (page.width * _scale).round(), h = (page.height * _scale).round();
        final r = await page.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xFFFFFFFF);
        if (r == null) throw PdfToolException('تعذّر تجهيز الصفحة ${i + 1}');
        final base = await r.createImage();
        r.dispose();
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);
        canvas.drawImage(base, Offset.zero, Paint());
        paintStamp(canvas, Size(w.toDouble(), h.toDouble()), o, page: i + 1, total: total);
        final out = await rec.endRecording().toImage(w, h);
        base.dispose();
        final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
        out.dispose();
        final jpeg = await compute(_jpeg, (data!.buffer.asUint8List(), w, h));
        final d = await PdfDocument.createFromJpegData(jpeg,
            width: page.width, height: page.height, sourceName: 'st_${i}_${DateTime.now().microsecondsSinceEpoch}');
        docs.add(d);
        pages.add(d.pages.first);
        onProgress?.call(i + 1, total);
      }
      final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
      final tag = o.hasWatermark ? o.text.trim() : 'مرقّم';
      final outPath = await LocalLibrary.newPath('$base ($tag).pdf');
      final doc = await PdfDocument.createNew(sourceName: outPath);
      docs.add(doc);
      doc.pages = pages;
      await Fs.write(outPath, await doc.encodePdf());
      return (outPath, baseName(outPath));
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
  }

  static Uint8List _jpeg((Uint8List, int, int) a) =>
      img.encodeJpg(img.Image.fromBytes(width: a.$2, height: a.$3, bytes: a.$1.buffer, numChannels: 4), quality: 88);
}
