import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import 'local_library.dart';

/// الماسح المتقدم من Google غير متاح على هذا الجهاز (نعرض بديل الكاميرا)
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
  static Future<(String, String)?> scan({
    void Function(int percent)? onDownloading,
  }) async {
    _scanChannel.setMethodCallHandler((call) async {
      if (call.method == 'downloading') {
        onDownloading?.call(call.arguments as int? ?? -1);
      }
    });
    try {
      final path = await _scanChannel.invokeMethod<String>('scan');
      if (path == null) return null;
      final name = 'مسح ضوئي ${_stamp()}.pdf';
      final out = await LocalLibrary.newPath(name);
      await File(path).copy(out);
      try {
        await File(path).delete();
      } catch (_) {}
      return (out, out.split('/').last);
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
    bool enhance = false,
    String prefix = 'صور',
  }) async {
    if (paths.isEmpty) throw PdfToolException('لم تُختر أي صورة');
    final pages = <PdfPage>[];
    final docs = <PdfDocument>[];
    try {
      for (var i = 0; i < paths.length; i++) {
        final path = paths[i];
        final prepared = await Isolate.run(() => _prepareImage(path, enhance));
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
      }
      final name = '$prefix ${_stamp()}.pdf';
      final out = outPath ?? await LocalLibrary.newPath(name);
      await _write(pages, out, docs);
      return (out, out.split('/').last);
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
          final d = await PdfDocument.openFile(p);
          docs.add(d);
          pages.addAll(d.pages);
        } catch (_) {
          throw PdfToolException(
            'تعذّر فتح «${p.split('/').last}». قد يكون تالفًا أو محميًا بكلمة مرور.',
          );
        }
      }
      final name = 'ملف مدمج ${_stamp()}.pdf';
      final out = outPath ?? await LocalLibrary.newPath(name);
      await _write(pages, out, docs);
      return (out, out.split('/').last);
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
    final src = await PdfDocument.openFile(sourcePath);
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

  static Future<void> _write(
    List<PdfPage> pages,
    String out,
    List<PdfDocument> keepAlive,
  ) async {
    final doc = await PdfDocument.createNew(sourceName: out);
    keepAlive.add(doc);
    doc.pages = pages;
    final bytes = await doc.encodePdf();
    await File(out).writeAsBytes(bytes, flush: true);
  }
}

/// يعمل في خيط منفصل حتى لا تتجمد الشاشة: يقرأ الصورة، يصحح اتجاهها، ويصغّرها
(Uint8List, int, int)? _prepareImage(String path, bool enhance) {
  final decoded = img.decodeImage(File(path).readAsBytesSync());
  if (decoded == null) return null;
  var im = img.bakeOrientation(decoded);
  const maxSide = 2200;
  if (im.width > maxSide || im.height > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: maxSide)
        : img.copyResize(im, height: maxSide);
  }
  if (enhance) {
    // تحسين صورة الورقة: تباين أعلى وخلفية أفتح ليصبح الكلام أوضح
    im = img.adjustColor(im, contrast: 1.3, brightness: 1.08, saturation: 0.85);
  }
  return (img.encodeJpg(im, quality: 85), im.width, im.height);
}
