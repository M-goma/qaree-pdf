import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';

import '../main.dart';
import '../platform/env.dart';
import '../platform/fs.dart';
import 'file_search.dart';

/// نسخة احتياطية في ملف واحد: الملفات + التوقيعات + القائمة والملاحظات والمفضلة
class Backup {
  static const _marker = '{APP}';

  static Future<Uint8List> build({void Function(String)? onStep}) async {
    final app = await Fs.appDir();
    final zip = Archive();
    for (final dir in ['pdfs', 'signatures']) {
      for (final p in Fs.list('$app/$dir')) {
        onStep?.call(p.split('/').last);
        zip.add(ArchiveFile.bytes('$dir/${p.substring('$app/$dir/'.length)}', await Fs.read(p)));
      }
    }
    // المسارات تتغير بين الأجهزة: نحفظها نسبية لمجلد التطبيق
    final data = {
      for (final e in prefs.exportData().entries)
        e.key.replaceAll(app, _marker): [for (final v in e.value) v.replaceAll(app, _marker)],
    };
    zip.add(ArchiveFile.bytes('qaree_backup.json', utf8.encode(jsonEncode({'v': 1, 'prefs': data}))));
    return ZipEncoder().encodeBytes(zip);
  }

  static String get fileName {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'نسخة احتياطية - قارئ الملفات ${n.year}-${two(n.month)}-${two(n.day)}.zip';
  }

  /// يحفظ النسخة الاحتياطية حيث يختار المستخدم. يعيد عدد الملفات أو null لو أُلغي
  static Future<int?> export() async {
    final bytes = await build();
    final count = ZipDecoder().decodeBytes(bytes).files.where((f) => f.name.startsWith('pdfs/')).length;
    final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: 'application/zip', dialogTitle: 'حفظ النسخة الاحتياطية');
    // المتصفح ينزّل الملف مباشرة ولا يعيد مكانه
    return uri == null && !isWeb ? null : count;
  }

  /// استعادة: يضيف الملفات ويدمج القوائم دون حذف ما على الجهاز. يعيد عدد الملفات المستعادة
  static Future<int> restore(Uint8List bytes) async {
    final zip = ZipDecoder().decodeBytes(bytes);
    final meta = zip.findFile('qaree_backup.json');
    if (meta == null) throw const FormatException('ليس ملف نسخة احتياطية من «قارئ الملفات»');
    final app = await Fs.appDir();
    var files = 0;
    for (final f in zip.files) {
      if (!f.isFile || !(f.name.startsWith('pdfs/') || f.name.startsWith('signatures/'))) continue;
      final target = '$app/${f.name}';
      await Fs.ensureDir(target.substring(0, target.lastIndexOf('/')));
      if (!Fs.exists(target)) await Fs.write(target, f.content);
      if (f.name.startsWith('pdfs/')) files++;
    }
    final j = jsonDecode(utf8.decode(meta.content)) as Map<String, dynamic>;
    final incoming = {
      for (final e in (j['prefs'] as Map<String, dynamic>).entries)
        e.key.replaceAll(_marker, app): [for (final v in (e.value as List)) '$v'.replaceAll(_marker, app)],
    };
    // دمج قائمة الملفات الأخيرة بدون تكرار
    final current = prefs.exportData();
    final merged = <String, List<String>>{...incoming};
    final recentNew = incoming['recent_files'] ?? const [];
    final recentOld = current['recent_files'] ?? const [];
    final seen = <String>{};
    merged['recent_files'] = [
      for (final r in [...recentOld, ...recentNew])
        if (seen.add((jsonDecode(r) as Map<String, dynamic>)['path'] as String)) r,
    ];
    // المفضلة والمجلدات: ندمج الخريطتين
    final metaOld = current['file_meta'], metaNew = incoming['file_meta'];
    if (metaOld != null && metaOld.isNotEmpty && metaNew != null && metaNew.isNotEmpty) {
      final m = {...jsonDecode(metaNew.first) as Map<String, dynamic>, ...jsonDecode(metaOld.first) as Map<String, dynamic>};
      merged['file_meta'] = [jsonEncode(m)];
    }
    await prefs.importData(merged);
    await FileSearch.refresh();
    return files;
  }
}
