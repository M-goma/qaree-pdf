import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

/// نتيجة تحديد كلام موجود في الصفحة (كل القيم نسبية من 0 إلى 1)
class TextPick {
  TextPick(this.rect, this.text, this.lines, this.charHeight);
  final Rect rect;
  final String
  text; // قد يكون مشوّشًا في ملفات عربية كثيرة، فلا نعتمد عليه إلا للإنجليزية
  final int lines;
  final double charHeight; // ارتفاع الحرف كنسبة من ارتفاع الصفحة
}

/// أماكن حروف الصفحة، لتحديد الكلمات بدقة عند اللمس
class PageTextGeometry {
  PageTextGeometry._(this._chars, this._text);
  final List<Rect> _chars; // نسبية
  final String _text;

  bool get isEmpty => _chars.isEmpty;

  static Future<PageTextGeometry> load(PdfPage page) async {
    try {
      final t = await page.loadStructuredText();
      final rects = <Rect>[];
      for (final r in t.charRects) {
        final fr = r.toRect(page: page);
        rects.add(
          Rect.fromLTRB(
            fr.left / page.width,
            fr.top / page.height,
            fr.right / page.width,
            fr.bottom / page.height,
          ),
        );
      }
      return PageTextGeometry._(rects, t.fullText);
    } catch (_) {
      return PageTextGeometry._(const [], '');
    }
  }

  bool _isSpace(int i) => i >= _text.length || _text[i].trim().isEmpty;
  bool _valid(int i) => _chars[i].width > 0 && _chars[i].height > 0;

  bool _sameLine(Rect a, Rect b) {
    final overlap = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
    return overlap > math.min(a.height, b.height) * 0.5;
  }

  /// الكلمة تحت إصبعك (p نسبية)
  TextPick? wordAt(Offset p) {
    int? hit;
    var best = double.infinity;
    for (var i = 0; i < _chars.length; i++) {
      if (!_valid(i) || _isSpace(i)) continue;
      final r = _chars[i];
      if (r.inflate(0.004).contains(p)) {
        final d = (r.center - p).distance;
        if (d < best) {
          best = d;
          hit = i;
        }
      }
    }
    if (hit == null) return null;
    final base = _chars[hit];
    // اجمع الحروف المتلاصقة في نفس السطر حتى أول مسافة
    final members = <int>{hit};
    var grew = true;
    var bounds = base;
    while (grew) {
      grew = false;
      for (var i = 0; i < _chars.length; i++) {
        if (members.contains(i) || !_valid(i) || _isSpace(i)) continue;
        final r = _chars[i];
        if (!_sameLine(r, base)) continue;
        final gap = r.left > bounds.right
            ? r.left - bounds.right
            : bounds.left > r.right
            ? bounds.left - r.right
            : 0.0;
        if (gap < base.height * 0.18) {
          members.add(i);
          bounds = bounds.expandToInclude(r);
          grew = true;
        }
      }
    }
    final idx = members.toList()..sort();
    final text = idx.map((i) => _text[i]).join();
    return TextPick(bounds, text, 1, _median(idx.map((i) => _chars[i].height)));
  }

  /// كل الكلام داخل المستطيل الذي سحبته بإصبعك
  TextPick? region(Rect drag) {
    final idx = <int>[];
    for (var i = 0; i < _chars.length; i++) {
      if (!_valid(i) || _isSpace(i)) continue;
      if (drag.overlaps(_chars[i]) && drag.contains(_chars[i].center)) {
        idx.add(i);
      }
    }
    if (idx.isEmpty) return null;
    var bounds = _chars[idx.first];
    for (final i in idx) {
      bounds = bounds.expandToInclude(_chars[i]);
    }
    // عدّ الأسطر
    final centers = idx.map((i) => _chars[i].center.dy).toList()..sort();
    final h = _median(idx.map((i) => _chars[i].height));
    var lines = 1;
    for (var k = 1; k < centers.length; k++) {
      if (centers[k] - centers[k - 1] > h * 0.7) lines++;
    }
    final text = idx.map((i) => _text[i]).join();
    return TextPick(bounds, text, lines, h);
  }

  static double _median(Iterable<double> v) {
    final l = v.toList()..sort();
    return l.isEmpty ? 0 : l[l.length ~/ 2];
  }
}

/// قراءة ألوان الصفحة لمطابقة الخلفية ولون الكتابة
class PagePixels {
  PagePixels._(this._data, this.width, this.height);
  final ByteData _data;
  final int width, height;

  static Future<PagePixels?> from(ui.Image image) async {
    final d = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return d == null ? null : PagePixels._(d, image.width, image.height);
  }

  Color _at(int x, int y) {
    final o = (y.clamp(0, height - 1) * width + x.clamp(0, width - 1)) * 4;
    return Color.fromARGB(
      255,
      _data.getUint8(o),
      _data.getUint8(o + 1),
      _data.getUint8(o + 2),
    );
  }

  static double _dist(Color a, Color b) =>
      ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs()) * 255;

  /// (لون الخلفية، لون الكتابة) حول/داخل مستطيل نسبي
  (Color, Color) sample(Rect r) {
    final x0 = (r.left * width).floor(), x1 = (r.right * width).ceil();
    final y0 = (r.top * height).floor(), y1 = (r.bottom * height).ceil();
    // الخلفية: اللون الأكثر تكرارًا في إطار حول الكلام
    final counts = <int, int>{};
    final sums = <int, List<int>>{};
    void add(int x, int y) {
      final c = _at(x, y);
      final k =
          ((c.r * 255).round() >> 4) << 8 |
          ((c.g * 255).round() >> 4) << 4 |
          ((c.b * 255).round() >> 4);
      counts[k] = (counts[k] ?? 0) + 1;
      final s = sums.putIfAbsent(k, () => [0, 0, 0]);
      s[0] += (c.r * 255).round();
      s[1] += (c.g * 255).round();
      s[2] += (c.b * 255).round();
    }

    for (final pad in [2, 4]) {
      for (var x = x0 - pad; x <= x1 + pad; x += 2) {
        add(x, y0 - pad);
        add(x, y1 + pad);
      }
      for (var y = y0 - pad; y <= y1 + pad; y += 2) {
        add(x0 - pad, y);
        add(x1 + pad, y);
      }
    }
    final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final s = sums[top]!, n = counts[top]!;
    final bg = Color.fromARGB(255, s[0] ~/ n, s[1] ~/ n, s[2] ~/ n);

    // الكتابة: البكسلات الأبعد عن لون الخلفية داخل الكلام
    var maxD = 0.0;
    final px = <Color>[];
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final c = _at(x, y);
        px.add(c);
        maxD = math.max(maxD, _dist(c, bg));
      }
    }
    if (maxD < 40) return (bg, Colors.black);
    var r2 = 0, g2 = 0, b2 = 0, k = 0;
    for (final c in px) {
      if (_dist(c, bg) >= maxD * 0.75) {
        r2 += (c.r * 255).round();
        g2 += (c.g * 255).round();
        b2 += (c.b * 255).round();
        k++;
      }
    }
    return (bg, Color.fromARGB(255, r2 ~/ k, g2 ~/ k, b2 ~/ k));
  }
}

/// نص الصفحة بترتيب القراءة الصحيح (للقراءة بصوت عالٍ)
/// ملفات عربية كثيرة تخزّن الكلمة مقلوبة (بترتيب الرسم من اليسار)، فنكشف ذلك من أماكن الحروف ونعكسها
Future<String> readablePageText(PdfPage page) async {
  try {
    final t = await page.loadStructuredText();
    final s = t.fullText;
    final rects = t.charRects;
    final arabic = RegExp(r'[\u0621-\u065F\u0670-\u06D3\u0640]');
    final out = StringBuffer();
    var i = 0;
    while (i < s.length) {
      if (s[i].trim().isEmpty || !arabic.hasMatch(s[i])) {
        // نجمع غير العربي كما هو (أرقام، إنجليزي، مسافات)
        out.write(s[i]);
        i++;
        continue;
      }
      var j = i;
      while (j < s.length && arabic.hasMatch(s[j])) {
        j++;
      }
      var word = s.substring(i, j);
      if (j - i >= 2 && j - 1 < rects.length) {
        final a = rects[i], b = rects[j - 1];
        final ax = (a.left + a.right) / 2, bx = (b.left + b.right) / 2;
        // العربي يُقرأ من اليمين: أول حرف يجب أن يكون على يمين آخر حرف
        final rev = ax < bx - 0.5;
        final idx = [for (var k = i; k < j; k++) k];
        final order = rev ? idx.reversed.toList() : idx;
        word = fixLamAlef([for (final k in order) s[k]], [for (final k in order) (rects[k].left + rects[k].right) / 2],
            [for (final k in order) rects[k].right - rects[k].left]);
      }
      out.write(word);
      i = j;
    }
    return out.toString();
  } catch (_) {
    return '';
  }
}

/// حرفان مرسومان كشكل واحد («لا» / «لأ» / «لإ» / «لآ») يخرجان من الملف بترتيب معكوس أحيانًا.
/// [chars] حروف الكلمة و[centers] منتصف كل حرف أفقيًا، بنفس ترتيب الكلمة بعد تصحيحها
String fixLamAlef(List<String> chars, List<double> centers, List<double> widths) {
  const alefs = 'اأإآ';
  for (var k = 0; k + 1 < chars.length; k++) {
    final a = chars[k], b = chars[k + 1];
    final same = (centers[k] - centers[k + 1]).abs() < math.max(1.0, math.min(widths[k], widths[k + 1]) * 0.35);
    if (same && alefs.contains(a) && b == 'ل') {
      chars[k] = b;
      chars[k + 1] = a;
      k++;
    }
  }
  return chars.join();
}
