import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import '../platform/env.dart';
import '../platform/fs.dart';
import '../platform/pdf_source.dart';
import 'local_library.dart';

/// نوع الألوان عند حفظ الصفحات الممسوحة
enum ScanColor {
  original('ألوان أصلية'),
  enhanced('ألوان محسّنة'),
  gray('رمادي'),
  bw('أبيض وأسود');

  const ScanColor(this.label);
  final String label;
}

/// الماسح المتقدم من Google غير متاح على هذا الجهاز (نعرض بديل الكاميرا)
/// درجة تصغير حجم PDF
enum CompressLevel {
  light('تصغير خفيف', 'أعلى جودة، للطباعة', 2.2, 78),
  balanced('متوازن (مقترح)', 'مناسب لواتساب والإيميل', 1.6, 62),
  max('أقصى تصغير', 'للبوابات ذات الحد الصغير', 1.15, 45);

  const CompressLevel(this.label, this.hint, this.scale, this.quality);
  final String label, hint;
  final double scale; // دقة الرسم بالنسبة لحجم الصفحة (1 = 72 نقطة في البوصة)
  final int quality; // جودة JPEG
}

class ScannerUnavailable implements Exception {
  ScannerUnavailable(this.details);
  final String details;
}

class PdfToolException implements Exception {
  PdfToolException(this.message);
  final String message;
  @override
  String toString() => message;
}

String _stamp() {
  final n = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)} ${two(n.hour)}${two(n.minute)}';
}

/// أدوات إنشاء ملفات PDF جديدة: الماسح الضوئي، الصور، والدمج
class PdfTools {
  static const _scanChannel = MethodChannel('qaree/scanner');

  /// الماسح الضوئي من Google (يقص الورقة ويعدّل الإضاءة تلقائيًا)
  /// [onDownloading]: يُستدعى أول مرة أثناء تحميل الإضافة من Google (النسبة أو -1)
  /// يعيد (المسار، الاسم) أو null لو ألغى المستخدم
  /// يعيد مسارات صور الصفحات (للمراجعة قبل الحفظ) أو null لو ألغى المستخدم
  static Future<List<String>?> scan({
    void Function(int percent)? onDownloading,
  }) async {
    _scanChannel.setMethodCallHandler((call) async {
      if (call.method == 'downloading') {
        onDownloading?.call(call.arguments as int? ?? -1);
      }
    });
    try {
      final paths = await _scanChannel.invokeListMethod<String>('scan');
      if (paths == null || paths.isEmpty) return null;
      return paths;
    } on PlatformException catch (e) {
      throw ScannerUnavailable('${e.code}: ${e.message ?? '-'}');
    } on MissingPluginException catch (e) {
      throw ScannerUnavailable('missing: ${e.message ?? '-'}');
    } finally {
      _scanChannel.setMethodCallHandler(null);
    }
  }

  /// تحويل صور من المعرض إلى ملف PDF واحد (كل صورة صفحة)
  static Future<(String, String)> imagesToPdf(
    List<String> paths, {
    String? outPath,
    ScanColor color = ScanColor.original,
    String prefix = 'صور',
    List<int>? quarters, // تدوير إضافي لكل صفحة (عدد مرات 90° مع عقارب الساعة)
    void Function(int done, int total)? onProgress,
  }) async {
    if (paths.isEmpty) throw PdfToolException('لم تُختر أي صورة');
    final pages = <PdfPage>[];
    final docs = <PdfDocument>[];
    try {
      for (var i = 0; i < paths.length; i++) {
        final path = paths[i];
        final q = quarters == null || i >= quarters.length ? 0 : quarters[i];
        final mode = color.index;
        final raw = await Fs.read(path);
        final prepared = await compute(_prepareImage, (raw, mode, q));
        if (prepared == null) {
          throw PdfToolException('لا يمكن قراءة الصورة رقم ${i + 1}');
        }
        final (jpeg, w, h) = prepared;
        const pageW = 595.0; // عرض A4
        final d = await PdfDocument.createFromJpegData(
          jpeg,
          width: pageW,
          height: pageW * h / w,
          sourceName: 'img_${i}_${DateTime.now().microsecondsSinceEpoch}',
        );
        docs.add(d);
        pages.add(d.pages.first);
        onProgress?.call(i + 1, paths.length);
      }
      final name = '$prefix ${_stamp()}.pdf';
      final out = outPath ?? await LocalLibrary.newPath(name);
      await _write(pages, out, docs);
      return (out, baseName(out));
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
  }

  /// دمج عدة ملفات PDF بالترتيب المعطى
  static Future<(String, String)> merge(
    List<String> paths, {
    String? outPath,
  }) async {
    if (paths.length < 2) throw PdfToolException('اختر ملفين على الأقل');
    final docs = <PdfDocument>[];
    try {
      final pages = <PdfPage>[];
      for (final p in paths) {
        try {
          final d = await openPdf(p);
          docs.add(d);
          pages.addAll(d.pages);
        } catch (_) {
          throw PdfToolException(
            'تعذّر فتح «${baseName(p)}». قد يكون تالفًا أو محميًا بكلمة مرور.',
          );
        }
      }
      final name = 'ملف مدمج ${_stamp()}.pdf';
      final out = outPath ?? await LocalLibrary.newPath(name);
      await _write(pages, out, docs);
      return (out, baseName(out));
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
  }

  /// ترتيب جديد للصفحات مع التدوير: [(رقم الصفحة الأصلي من 0، عدد مرات التدوير 90°)]
  /// يُستخدم للحذف وإعادة الترتيب والتدوير واستخراج صفحات معيّنة
  static Future<void> rearrange(
    String sourcePath,
    List<(int, int)> order,
    String outPath,
  ) async {
    if (order.isEmpty) throw PdfToolException('لا بد من صفحة واحدة على الأقل');
    final src = await openPdf(sourcePath);
    final keep = <PdfDocument>[src];
    try {
      final pages = [
        for (final (i, quarter) in order)
          quarter % 4 == 0
              ? src.pages[i]
              : src.pages[i].rotatedBy(PdfPageRotation.values[quarter % 4]),
      ];
      await _write(pages, outPath, keep);
    } finally {
      for (final d in keep) {
        await d.dispose();
      }
    }
  }

  /// تصغير حجم الملف: كل صفحة تُحفظ كصورة مضغوطة
  /// يعيد (المسار، الاسم، الحجم قبل، الحجم بعد)
  static Future<(String, String, int, int)> compress(
    String sourcePath,
    String name,
    CompressLevel level, {
    void Function(int done, int total)? onProgress,
  }) async {
    final before = Fs.size(sourcePath);
    final src = await openPdf(sourcePath);
    final docs = <PdfDocument>[src];
    try {
      final pages = <PdfPage>[];
      for (var i = 0; i < src.pages.length; i++) {
        final page = src.pages[i];
        final w = (page.width * level.scale).round(), h = (page.height * level.scale).round();
        final r = await page.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xFFFFFFFF);
        if (r == null) throw PdfToolException('تعذّر تجهيز الصفحة ${i + 1}');
        final bgra = Uint8List.fromList(r.pixels);
        r.dispose();
        final jpeg = await compute(_encodeJpeg, (bgra, w, h, level.quality));
        final d = await PdfDocument.createFromJpegData(jpeg,
            width: page.width, height: page.height, sourceName: 'c_${i}_${DateTime.now().microsecondsSinceEpoch}');
        docs.add(d);
        pages.add(d.pages.first);
        onProgress?.call(i + 1, src.pages.length);
      }
      final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
      final out = await LocalLibrary.newPath('$base (مصغّر).pdf');
      await _write(pages, out, docs);
      final after = Fs.size(out);
      if (after >= before * 0.95) {
        await Fs.delete(out);
        throw PdfToolException('الملف صغير بالفعل ولا يمكن تصغيره أكثر بهذه الدرجة. جرّب «أقصى تصغير».');
      }
      return (out, baseName(out), before, after);
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
  }

  /// تقسيم الملف: كل مجموعة صفحات (أرقام تبدأ من 1) تصبح ملفًا مستقلًا
  static Future<List<(String, String)>> split(String sourcePath, String name, List<List<int>> groups) async {
    final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final out = <(String, String)>[];
    for (final (i, g) in groups.indexed) {
      final label = g.length == 1 ? 'صفحة ${g.first}' : 'صفحات ${g.first}-${g.last}';
      final path = await LocalLibrary.newPath('$base - ${groups.length > 1 ? 'جزء ${i + 1} ' : ''}($label).pdf');
      await rearrange(sourcePath, [for (final p in g) (p - 1, 0)], path);
      out.add((path, baseName(path)));
    }
    return out;
  }

  /// يحذف [pages] (أرقام تبدأ من 1) ويحفظ الباقي نسخة جديدة؛ الملف الأصلي لا يتغيّر
  static Future<(String, String)> deletePages(
      String sourcePath, String name, Set<int> pages, int pageCount) async {
    final keep = [for (var i = 1; i <= pageCount; i++) if (!pages.contains(i)) (i - 1, 0)];
    if (keep.isEmpty) throw PdfToolException('لا يمكن حذف كل الصفحات. اترك صفحة واحدة على الأقل.');
    final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final out = await LocalLibrary.newPath('$base (بعد حذف صفحات).pdf');
    await rearrange(sourcePath, keep, out);
    return (out, baseName(out));
  }

  /// يدوّر صفحة واحدة 90° مع الساعة ويحفظ نسخة جديدة
  static Future<(String, String)> rotatePage(
      String sourcePath, String name, int page, int pageCount) async {
    final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final out = await LocalLibrary.newPath('$base (معدّل).pdf');
    await rearrange(sourcePath, [for (var i = 1; i <= pageCount; i++) (i - 1, i == page ? 1 : 0)], out);
    return (out, baseName(out));
  }

  /// يفهم نصًا مثل «1-3، 5، 7-9» → [[1,2,3],[5],[7,8,9]]
  static List<List<int>>? parseRanges(String text, int pageCount) {
    final western = text.replaceAllMapped(RegExp('[٠-٩]'), (m) => '${'٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!)}');
    final parts = western.split(RegExp(r'[,،;؛\s]+')).where((p) => p.trim().isNotEmpty);
    final groups = <List<int>>[];
    for (final p in parts) {
      final m = RegExp(r'^(\d+)[-–—](\d+)$').firstMatch(p.trim());
      if (m != null) {
        final a = int.parse(m[1]!), b = int.parse(m[2]!);
        if (a < 1 || b > pageCount || a > b) return null;
        groups.add([for (var i = a; i <= b; i++) i]);
      } else {
        final n = int.tryParse(p.trim());
        if (n == null || n < 1 || n > pageCount) return null;
        groups.add([n]);
      }
    }
    return groups.isEmpty ? null : groups;
  }

  /// نسخة بدون كلمة سر (بعد فتح الملف بكلمة السر الصحيحة)
  static Future<(String, String)> unlockedCopy(String sourcePath, String name, int pageCount) async {
    final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final out = await LocalLibrary.newPath('$base (بدون كلمة سر).pdf');
    await rearrange(sourcePath, [for (var i = 0; i < pageCount; i++) (i, 0)], out);
    return (out, baseName(out));
  }

  /// صفحات الملف كصور JPG (للإرسال على واتساب). [pages] أرقام تبدأ من 1، أو null للكل
  static Future<List<String>> pagesToImages(String sourcePath, String name,
      {List<int>? pages, void Function(int done, int total)? onProgress}) async {
    final src = await openPdf(sourcePath);
    try {
      final list = pages ?? [for (var i = 1; i <= src.pages.length; i++) i];
      final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final out = <String>[];
      for (final (k, n) in list.indexed) {
        final page = src.pages[n - 1];
        final w = (page.width * 2.4).round(), h = (page.height * 2.4).round();
        final r = await page.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xFFFFFFFF);
        if (r == null) continue;
        final bgra = Uint8List.fromList(r.pixels);
        r.dispose();
        final jpeg = await compute(_encodeJpeg, (bgra, w, h, 88));
        final path = '${await Fs.tempDir()}/$base - صفحة $n.jpg';
        await Fs.write(path, jpeg);
        out.add(path);
        onProgress?.call(k + 1, list.length);
      }
      return out;
    } finally {
      await src.dispose();
    }
  }

  /// إضافة صفحة فارغة أو صور داخل الملف بعد الصفحة [after] (0 = في البداية)
  static Future<(String, String)> insertPages(String sourcePath, String name, int after,
      {List<String> images = const [], bool blank = false}) async {
    final src = await openPdf(sourcePath);
    final docs = <PdfDocument>[src];
    try {
      final ref = src.pages[after.clamp(1, src.pages.length) - 1];
      final added = <PdfPage>[];
      if (blank) {
        final w = (ref.width * 2).round(), h = (ref.height * 2).round();
        final white = img.Image(width: w, height: h)..clear(img.ColorRgb8(255, 255, 255));
        final d = await PdfDocument.createFromJpegData(img.encodeJpg(white, quality: 90),
            width: ref.width, height: ref.height, sourceName: 'blank_${DateTime.now().microsecondsSinceEpoch}');
        docs.add(d);
        added.add(d.pages.first);
      }
      for (final (i, path) in images.indexed) {
        final prepared = await compute(_prepareImage, (await Fs.read(path), ScanColor.original.index, 0));
        if (prepared == null) throw PdfToolException('لا يمكن قراءة الصورة رقم ${i + 1}');
        final (jpeg, w, h) = prepared;
        final d = await PdfDocument.createFromJpegData(jpeg,
            width: ref.width, height: ref.width * h / w, sourceName: 'ins_${i}_${DateTime.now().microsecondsSinceEpoch}');
        docs.add(d);
        added.add(d.pages.first);
      }
      if (added.isEmpty) throw PdfToolException('لم تُختر أي صفحة للإضافة');
      final pages = [...src.pages.take(after), ...added, ...src.pages.skip(after)];
      final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
      final out = await LocalLibrary.newPath('$base (معدّل).pdf');
      await _write(pages, out, docs);
      return (out, baseName(out));
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
  }

  /// قص الهوامش البيضاء حول المحتوى في كل صفحة
  static Future<(String, String)> cropMargins(String sourcePath, String name,
      {void Function(int done, int total)? onProgress}) async {
    final src = await openPdf(sourcePath);
    final docs = <PdfDocument>[src];
    var changed = false;
    try {
      final pages = <PdfPage>[];
      for (var i = 0; i < src.pages.length; i++) {
        final page = src.pages[i];
        final w = (page.width * 2.5).round(), h = (page.height * 2.5).round();
        final r = await page.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xFFFFFFFF);
        if (r == null) throw PdfToolException('تعذّر تجهيز الصفحة ${i + 1}');
        final bgra = Uint8List.fromList(r.pixels);
        r.dispose();
        final res = await compute(_cropWhite, (bgra, w, h));
        if (res == null) {
          pages.add(page); // صفحة فارغة أو بلا هوامش تُذكر: تبقى كما هي
        } else {
          final (jpeg, cw, ch) = res;
          final d = await PdfDocument.createFromJpegData(jpeg,
              width: page.width * cw / w, height: page.height * ch / h, sourceName: 'crop_${i}_${DateTime.now().microsecondsSinceEpoch}');
          docs.add(d);
          pages.add(d.pages.first);
          changed = true;
        }
        onProgress?.call(i + 1, src.pages.length);
      }
      if (!changed) throw PdfToolException('لا توجد هوامش بيضاء كبيرة لقصها في هذا الملف');
      final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
      final out = await LocalLibrary.newPath('$base (بدون هوامش).pdf');
      await _write(pages, out, docs);
      return (out, baseName(out));
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
  }

  static Future<void> _write(
    List<PdfPage> pages,
    String out,
    List<PdfDocument> keepAlive,
  ) async {
    final doc = await PdfDocument.createNew(sourceName: out);
    keepAlive.add(doc);
    doc.pages = pages;
    final bytes = await doc.encodePdf();
    await Fs.write(out, bytes);
  }
}

/// يبحث عن حدود المحتوى (غير الأبيض) ويقص حوله مع هامش صغير. null لو لا يستحق القص
(Uint8List, int, int)? _cropWhite((Uint8List, int, int) a) {
  final (bytes, w, h) = a;
  int minX = w, minY = h, maxX = -1, maxY = -1;
  for (var y = 0; y < h; y += 2) {
    final row = y * w * 4;
    for (var x = 0; x < w; x += 2) {
      final i = row + x * 4;
      if (bytes[i] < 235 || bytes[i + 1] < 235 || bytes[i + 2] < 235) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return null;
  final pad = (w * 0.025).round();
  minX = (minX - pad).clamp(0, w - 1);
  minY = (minY - pad).clamp(0, h - 1);
  maxX = (maxX + pad).clamp(0, w - 1);
  maxY = (maxY + pad).clamp(0, h - 1);
  final cw = maxX - minX + 1, ch = maxY - minY + 1;
  if (cw * ch > w * h * 0.85) return null; // الهوامش صغيرة أصلًا
  final im = img.Image.fromBytes(width: w, height: h, bytes: bytes.buffer, numChannels: 4, order: img.ChannelOrder.bgra);
  final c = img.copyCrop(im, x: minX, y: minY, width: cw, height: ch);
  return (img.encodeJpg(c, quality: 88), cw, ch);
}

/// ضغط صورة الصفحة (BGRA) إلى JPEG في خيط منفصل
Uint8List _encodeJpeg((Uint8List, int, int, int) a) {
  final (bytes, w, h, q) = a;
  final im = img.Image.fromBytes(
      width: w, height: h, bytes: bytes.buffer, numChannels: 4, order: img.ChannelOrder.bgra);
  return img.encodeJpg(im, quality: q);
}

/// يعمل في خيط منفصل حتى لا تتجمد الشاشة: يقرأ الصورة، يصحح اتجاهها، ويصغّرها
(Uint8List, int, int)? _prepareImage((Uint8List, int, int) args) {
  final (bytes, colorMode, quarters) = args;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  // يطبّق اتجاه الكاميرا المسجّل داخل الصورة (EXIF) مرة واحدة فقط
  var im = img.bakeOrientation(decoded);
  if (quarters % 4 != 0) im = img.copyRotate(im, angle: 90 * (quarters % 4));
  const maxSide = 2200;
  if (im.width > maxSide || im.height > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: maxSide)
        : img.copyResize(im, height: maxSide);
  }
  switch (ScanColor.values[colorMode]) {
    case ScanColor.original:
      break; // الألوان كما صوّرتها الكاميرا
    case ScanColor.enhanced:
      // خلفية أنصع وكلام أوضح مع الحفاظ على الألوان (الأختام والتوقيعات والتظليل)
      im = img.adjustColor(im, contrast: 1.18, brightness: 1.06, saturation: 1.12);
    case ScanColor.gray:
      im = img.adjustColor(img.grayscale(im), contrast: 1.15, brightness: 1.04);
    case ScanColor.bw:
      // للنصوص فقط: أبيض وأسود بحجم أصغر
      im = img.luminanceThreshold(
          img.adjustColor(img.grayscale(im), contrast: 1.3, brightness: 1.08),
          threshold: 0.55);
  }
  return (img.encodeJpg(im, quality: 85), im.width, im.height);
}
