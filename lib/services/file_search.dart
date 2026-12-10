import 'dart:convert';

import 'package:archive/archive.dart';

import '../editor/page_text.dart';
import '../main.dart';
import '../platform/fs.dart';
import '../platform/pdf_source.dart';
import 'doc_kind.dart';

/// نتيجة بحث داخل ملف: الصفحة (أو الشريحة/الورقة) ومقتطف حول الكلمة
class SearchHit {
  SearchHit(this.path, this.name, this.part, this.snippet, this.start, this.length);
  final String path, name;
  final int part; // رقم الصفحة أو الشريحة (يبدأ من 1)، 0 لو غير معروف
  final String snippet;
  final int start, length; // مكان الكلمة داخل المقتطف
}

/// البحث داخل محتوى كل الملفات: فهرس صغير على الجهاز فقط، يتحدث تلقائيًا عند تغيّر الملف
class FileSearch {
  static Map<String, dynamic>? _index; // المسار ← {m: وقت التعديل، p: [نص كل جزء]}

  static Future<String> _indexPath() async => '${await Fs.appDir()}/search_index.json';

  static Future<Map<String, dynamic>> _load() async {
    if (_index != null) return _index!;
    try {
      final p = await _indexPath();
      _index = Fs.exists(p) ? jsonDecode(utf8.decode(await Fs.read(p))) as Map<String, dynamic> : {};
    } catch (_) {
      _index = {};
    }
    return _index!;
  }

  static Future<void> _save() async {
    try {
      await Fs.write(await _indexPath(), utf8.encode(jsonEncode(_index)));
    } catch (_) {}
  }

  /// يجهّز فهرس الملفات الجديدة أو المعدّلة. يعيد عدد الملفات التي فُهرست
  static Future<int> refresh({void Function(int done, int total, String name)? onProgress}) async {
    final idx = await _load();
    final files = prefs.recentFiles.where((f) => Fs.exists(f.path)).toList();
    // نحذف من الفهرس الملفات التي لم تعد في القائمة
    idx.removeWhere((k, _) => !files.any((f) => f.path == k));
    final todo = files.where((f) {
      final e = idx[f.path] as Map<String, dynamic>?;
      return e == null || e['m'] != Fs.modified(f.path)?.millisecondsSinceEpoch;
    }).toList();
    for (final (i, f) in todo.indexed) {
      onProgress?.call(i, todo.length, f.name);
      final parts = await _extract(f.path, f.name);
      idx[f.path] = {'m': Fs.modified(f.path)?.millisecondsSinceEpoch, 'p': parts};
    }
    if (todo.isNotEmpty || idx.length != files.length) await _save();
    return todo.length;
  }

  static Future<List<String>> _extract(String path, String name) async {
    try {
      switch (DocKind.of(name)) {
        case DocKind.pdf:
          final d = await openPdf(path);
          try {
            return [for (final p in d.pages) await readablePageText(p)];
          } finally {
            await d.dispose();
          }
        case DocKind.text:
          return [utf8.decode(await Fs.read(path), allowMalformed: true)];
        case DocKind.docx:
          return [_xmlText(_zipFile(await Fs.read(path), 'word/document.xml'), 'w:t', paragraph: 'w:p')];
        case DocKind.pptx:
          final zip = ZipDecoder().decodeBytes(await Fs.read(path));
          final slides = zip.files.where((f) => RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name)).toList()
            ..sort((a, b) => _num(a.name).compareTo(_num(b.name)));
          return [for (final s in slides) _xmlText(utf8.decode(s.content, allowMalformed: true), 'a:t', paragraph: 'a:p')];
        case DocKind.xlsx:
          final zip = ZipDecoder().decodeBytes(await Fs.read(path));
          final shared = zip.findFile('xl/sharedStrings.xml');
          final buf = StringBuffer();
          if (shared != null) buf.write(_xmlText(utf8.decode(shared.content, allowMalformed: true), 't'));
          for (final s in zip.files.where((f) => f.name.startsWith('xl/worksheets/sheet'))) {
            final x = utf8.decode(s.content, allowMalformed: true);
            // الأرقام والنصوص المكتوبة مباشرة داخل الخلايا
            for (final m in RegExp(r'<v>([^<]*)</v>|<t[^>]*>([^<]*)</t>').allMatches(x)) {
              buf.write(' ${_unescape(m[1] ?? m[2] ?? '')}');
            }
          }
          return [buf.toString()];
        default:
          return [];
      }
    } catch (_) {
      return [];
    }
  }

  static int _num(String s) => int.tryParse(RegExp(r'(\d+)\.xml$').firstMatch(s)?[1] ?? '') ?? 0;

  static String _zipFile(List<int> bytes, String name) {
    final f = ZipDecoder().decodeBytes(bytes).findFile(name);
    return f == null ? '' : utf8.decode(f.content, allowMalformed: true);
  }

  static String _xmlText(String xml, String tag, {String? paragraph}) {
    var x = xml;
    if (paragraph != null) x = x.replaceAll('</$paragraph>', '</$paragraph>\n');
    final out = StringBuffer();
    for (final m in RegExp('<$tag(?:\\s[^>]*)?>([^<]*)</$tag>|(\\n)').allMatches(x)) {
      out.write(m[2] ?? _unescape(m[1] ?? ''));
    }
    return out.toString();
  }

  static String _unescape(String s) => s
      .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)))
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m[1]!)))
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  /// تطبيع العربي حتى يجد «احمد» في «أحمد» و«مدرسه» في «مدرسة»
  static String normalize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[ً-ٰٟـ]'), '') // تشكيل وتطويل
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAllMapped(RegExp('[٠-٩]'), (m) => '${'٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!)}');

  /// يبحث في كل الملفات. التطبيع يحذف حروفًا (التشكيل)، فنبني خريطة للمواضع الأصلية
  static Future<List<SearchHit>> search(String query, {int maxPerFile = 5}) async {
    final q = normalize(query.trim());
    if (q.length < 2) return [];
    final idx = await _load();
    final names = {for (final f in prefs.recentFiles) f.path: f.name};
    final hits = <SearchHit>[];
    // أولًا: الملفات التي يحتوي اسمها على الكلمة (part = -1)
    for (final e in names.entries) {
      final (norm, map) = _normalizeWithMap(e.value);
      final i = norm.indexOf(q);
      if (i < 0) continue;
      final s = map[i], end = map[i + q.length - 1] + 1;
      hits.add(SearchHit(e.key, e.value, -1, e.value, s, end - s));
    }
    for (final e in idx.entries) {
      final name = names[e.key];
      if (name == null) continue;
      final parts = ((e.value as Map<String, dynamic>)['p'] as List).cast<String>();
      var count = 0;
      for (var p = 0; p < parts.length && count < maxPerFile; p++) {
        final text = parts[p];
        final (norm, map) = _normalizeWithMap(text);
        var from = 0;
        while (count < maxPerFile) {
          final i = norm.indexOf(q, from);
          if (i < 0) break;
          final s = map[i], end = map[i + q.length - 1] + 1;
          final a = (s - 45).clamp(0, text.length), b = (end + 45).clamp(0, text.length);
          final snippet = text.substring(a, b).replaceAll(RegExp(r'\s+'), ' ');
          final pre = text.substring(a, s).replaceAll(RegExp(r'\s+'), ' ');
          hits.add(SearchHit(e.key, name, parts.length > 1 ? p + 1 : 0, '${a > 0 ? '…' : ''}$snippet${b < text.length ? '…' : ''}',
              pre.length + (a > 0 ? 1 : 0), text.substring(s, end).replaceAll(RegExp(r'\s+'), ' ').length));
          count++;
          from = i + q.length;
        }
      }
    }
    return hits;
  }

  static (String, List<int>) _normalizeWithMap(String text) {
    final out = StringBuffer();
    final map = <int>[];
    for (var i = 0; i < text.length; i++) {
      final n = normalize(text[i]);
      for (var k = 0; k < n.length; k++) {
        map.add(i);
      }
      out.write(n);
    }
    return (out.toString(), map);
  }

  /// عند حذف الملف أو تغيير اسمه
  static Future<void> forget(String path) async {
    final idx = await _load();
    if (idx.remove(path) != null) await _save();
  }
}
