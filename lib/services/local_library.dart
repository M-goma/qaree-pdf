import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../main.dart';

/// نسخة محلية من الملفات المفتوحة، حتى تعمل "الملفات الأخيرة" دائمًا
class LocalLibrary {
  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/pdfs');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// ينسخ الملف إلى مجلد التطبيق ويعيد المسار الجديد
  static Future<String> import(String sourcePath, String name) async {
    final dir = await _dir();
    if (sourcePath.startsWith(dir.path)) return sourcePath;
    final src = File(sourcePath);
    final size = await src.length();
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final target = File('${dir.path}/${size}_$safe');
    if (!target.existsSync()) await src.copy(target.path);
    // حذف النسخة المؤقتة التي أنشأها منتقي الملفات
    if (sourcePath.contains('/cache/')) {
      try {
        await src.delete();
      } catch (_) {}
    }
    return target.path;
  }

  static Future<void> remove(String path) async {
    await prefs.removeRecent(path);
    final dir = await _dir();
    if (path.startsWith(dir.path)) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }
}
