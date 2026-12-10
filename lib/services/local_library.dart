import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../main.dart';
import '../platform/env.dart';
import '../platform/fs.dart';
import 'file_notes.dart';
import 'file_meta.dart';
import 'file_search.dart';
import 'reminders.dart';

/// نسخة محلية من الملفات المفتوحة، حتى تعمل "الملفات الأخيرة" دائمًا
class LocalLibrary {
  static Future<String> _dir() async {
    final d = '${await Fs.appDir()}/pdfs';
    await Fs.ensureDir(d);
    return d;
  }

  static String _safe(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

  /// ينسخ الملف إلى مجلد التطبيق ويعيد المسار الجديد
  static Future<String> import(String sourcePath, String name) async {
    final dir = await _dir();
    if (sourcePath.startsWith(dir)) return sourcePath;
    final size = Fs.size(sourcePath);
    final target = '$dir/${size}_${_safe(name)}';
    if (!Fs.exists(target)) await Fs.copy(sourcePath, target);
    // حذف النسخة المؤقتة التي أنشأها منتقي الملفات
    if (sourcePath.contains('/cache/')) {
      try {
        await Fs.delete(sourcePath);
      } catch (_) {}
    }
    return target;
  }

  /// يحفظ محتوى ملف (من المتصفح أو السحب والإفلات) داخل مكتبة التطبيق
  static Future<String> importBytes(Uint8List bytes, String name) async {
    final target = '${await _dir()}/${bytes.length}_${_safe(name)}';
    if (!Fs.exists(target)) await Fs.write(target, bytes);
    return target;
  }

  /// ملف من منتقي الملفات على أي منصة ← (المسار داخل التطبيق، الاسم)
  static Future<(String, String)> importPicked(PlatformFile f) async {
    final path = f.path;
    if (path != null && !isWeb) return (await import(path, f.name), f.name);
    return (await importBytes(await f.xFile.readAsBytes(), f.name), f.name);
  }

  /// مسار مؤقت لصورة (للمسح والتحويل) على أي منصة
  static Future<String> tempImage(PlatformFile f) async {
    final path = f.path;
    if (path != null && !isWeb) return path;
    final p = '${await Fs.tempDir()}/img_${DateTime.now().microsecondsSinceEpoch}_${_safe(f.name)}';
    await Fs.write(p, await f.xFile.readAsBytes());
    return p;
  }

  /// مسار لملف جديد داخل مجلد التطبيق (يضيف رقمًا لو الاسم مستخدم)
  static Future<String> newPath(String name) async {
    final dir = await _dir();
    final safe = _safe(name);
    var f = '$dir/$safe';
    var n = 2;
    while (Fs.exists(f)) {
      f = '$dir/${safe.replaceAll('.pdf', '')} $n.pdf';
      n++;
    }
    return f;
  }

  /// يحذف الملف من القائمة ومن مجلد التطبيق (النسخة الأصلية على الجهاز لا تتأثر)
  static Future<void> remove(String path) async {
    await prefs.removeRecent(path);
    await FileNotes.clear(path);
    await Reminders.cancelFor(path);
    await FileSearch.forget(path);
    await FileMeta.forget(path);
    try {
      final dir = await _dir();
      if (path.startsWith(dir)) await Fs.delete(path);
    } catch (_) {}
  }
}
