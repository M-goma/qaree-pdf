import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// كل الإحداثيات نسبية (من 0 إلى 1) بالنسبة لعرض/ارتفاع الصفحة،
/// حتى تُرسم بنفس الشكل على الشاشة وعند التصدير بدقة أعلى.
sealed class Annot {
  /// نسخة مستقلة، تُستخدم لحفظ الخطوات (تراجع / إعادة)
  Annot clone();
}

/// خط حر (قلم) أو تظليل
class InkAnnot extends Annot {
  InkAnnot({required this.color, required this.width, this.highlight = false});
  final List<Offset> points = [];
  final Color color;
  final double width; // نسبة من عرض الصفحة
  final bool highlight;

  @override
  InkAnnot clone() =>
      InkAnnot(color: color, width: width, highlight: highlight)
        ..points.addAll(points);

  /// هل اللمسة قريبة من هذا الخط؟ (للممحاة)
  bool hitTest(Offset p, Size page, {double tolerance = 14}) {
    final r = width * page.width / 2 + tolerance;
    Offset px(Offset o) => Offset(o.dx * page.width, o.dy * page.height);
    if (points.length == 1) return (px(points.first) - p).distance <= r;
    for (var i = 1; i < points.length; i++) {
      final a = px(points[i - 1]), b = px(points[i]);
      final ab = b - a;
      final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
      final t = len2 == 0
          ? 0.0
          : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
      if ((a + ab * t - p).distance <= r) return true;
    }
    return false;
  }
}

/// عنصر يمكن تحريكه وتكبيره (نص أو صورة توقيع)
sealed class BoxAnnot extends Annot {
  BoxAnnot(this.pos);
  Offset pos; // الزاوية العلوية اليسرى
  Size box = Size.zero; // يُحسب عند الرسم، ويستخدم لتحديد العنصر باللمس
  void scaleBy(double f);

  Rect rect(Size page) => Rect.fromLTWH(
    pos.dx * page.width,
    pos.dy * page.height,
    box.width * page.width,
    box.height * page.height,
  );
}

class TextAnnot extends BoxAnnot {
  TextAnnot(
    super.pos, {
    required this.text,
    required this.color,
    this.size = 0.035,
  });
  String text;
  Color color;
  double size; // حجم الخط كنسبة من عرض الصفحة

  @override
  void scaleBy(double f) => size = (size * f).clamp(0.012, 0.2);

  @override
  TextAnnot clone() =>
      TextAnnot(pos, text: text, color: color, size: size)..box = box;
}

class ImageAnnot extends BoxAnnot {
  ImageAnnot(super.pos, {required this.image, this.width = 0.35});
  final ui.Image image;
  double width; // نسبة من عرض الصفحة

  @override
  void scaleBy(double f) => width = (width * f).clamp(0.05, 1.0);

  @override
  ImageAnnot clone() => ImageAnnot(pos, image: image, width: width)..box = box;
}

/// استبدال نص موجود في الملف: يغطي الكلام القديم بلون الخلفية ويكتب الجديد مكانه
class ReplaceAnnot extends BoxAnnot {
  ReplaceAnnot(
    super.pos, {
    required Size size,
    required this.text,
    required this.background,
    required this.color,
    required this.fontSize,
    this.serif = false,
    this.bold = false,
    this.lines = 1,
  }) {
    box = size;
  }

  String text; // فارغ = مسح فقط
  Color background;
  Color color;
  double fontSize; // نسبة من عرض الصفحة
  bool serif;
  bool bold;
  int lines;

  @override
  void scaleBy(double f) => fontSize = (fontSize * f).clamp(0.008, 0.2);

  @override
  ReplaceAnnot clone() => ReplaceAnnot(
    pos,
    size: box,
    text: text,
    background: background,
    color: color,
    fontSize: fontSize,
    serif: serif,
    bold: bold,
    lines: lines,
  );
}

bool _isRtl(String s) => RegExp(r'[؀-ۿ]').hasMatch(s);

/// يرسم كل التعديلات على Canvas بحجم الصفحة المعطى (للشاشة وللتصدير)
void paintAnnots(
  Canvas canvas,
  Size page,
  List<Annot> annots, {
  BoxAnnot? selected,
}) {
  for (final a in annots) {
    switch (a) {
      case InkAnnot():
        if (a.points.isEmpty) continue;
        final paint = Paint()
          ..color = a.highlight ? a.color.withValues(alpha: .35) : a.color
          ..strokeWidth = a.width * page.width
          ..strokeCap = a.highlight ? StrokeCap.square : StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke
          ..blendMode = a.highlight ? BlendMode.multiply : BlendMode.srcOver;
        final path = Path()
          ..moveTo(
            a.points.first.dx * page.width,
            a.points.first.dy * page.height,
          );
        for (final p in a.points.skip(1)) {
          path.lineTo(p.dx * page.width, p.dy * page.height);
        }
        if (a.points.length == 1) {
          canvas.drawCircle(
            Offset(
              a.points.first.dx * page.width,
              a.points.first.dy * page.height,
            ),
            paint.strokeWidth / 2,
            paint..style = PaintingStyle.fill,
          );
        } else {
          canvas.drawPath(path, paint);
        }
      case TextAnnot():
        final tp = TextPainter(
          text: TextSpan(
            text: a.text,
            style: TextStyle(
              color: a.color,
              fontSize: a.size * page.width,
              fontWeight: FontWeight.w500,
            ),
          ),
          textDirection: _isRtl(a.text) ? TextDirection.rtl : TextDirection.ltr,
        )..layout();
        a.box = Size(tp.width / page.width, tp.height / page.height);
        tp.paint(canvas, Offset(a.pos.dx * page.width, a.pos.dy * page.height));
      case ReplaceAnnot():
        final r = a.rect(page);
        // غطِّ الكلام القديم (مع هامش بسيط لإخفاء الحواف)
        canvas.drawRect(
          r.inflate(page.width * 0.0015),
          Paint()..color = a.background,
        );
        if (a.text.trim().isEmpty) break;
        final rtl = _isRtl(a.text);
        var fs = a.fontSize * page.width;
        TextPainter layout(double size) => TextPainter(
          text: TextSpan(
            text: a.text,
            style: TextStyle(
              color: a.color,
              fontSize: size,
              height: 1.15,
              fontFamily: a.serif ? 'NotoNaskhArabic' : 'NotoSansArabic',
              fontWeight: a.bold ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
          textAlign: rtl ? TextAlign.right : TextAlign.left,
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          maxLines: a.lines,
        )..layout(maxWidth: a.lines > 1 ? r.width : double.infinity);
        var tp = layout(fs);
        // صغّر الخط قليلًا لو النص الجديد أطول من المساحة
        var tries = 0;
        while ((tp.width > r.width * 1.02 || tp.didExceedMaxLines) &&
            tries < 12) {
          fs *= 0.92;
          tp = layout(fs);
          tries++;
        }
        final dx = rtl ? r.right - tp.width : r.left;
        final dy = r.top + (r.height - tp.height) / 2;
        tp.paint(canvas, Offset(dx, dy));
      case ImageAnnot():
        final w = a.width * page.width;
        final h = w * a.image.height / a.image.width;
        a.box = Size(a.width, h / page.height);
        final dst = Rect.fromLTWH(
          a.pos.dx * page.width,
          a.pos.dy * page.height,
          w,
          h,
        );
        canvas.drawImageRect(
          a.image,
          Rect.fromLTWH(
            0,
            0,
            a.image.width.toDouble(),
            a.image.height.toDouble(),
          ),
          dst,
          Paint()..filterQuality = FilterQuality.high,
        );
    }
  }
  if (selected != null) {
    canvas.drawRect(
      selected.rect(page).inflate(4),
      Paint()
        ..color = const Color(0xFF1976D2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }
}
