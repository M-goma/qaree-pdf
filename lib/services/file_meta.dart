import 'dart:convert';

import '../main.dart';

/// المفضلة والمجلدات لكل ملف (على الجهاز فقط)
class FileMeta {
  static Map<String, dynamic> _all() {
    final raw = prefs.rawList('file_meta');
    return raw.isEmpty ? {} : jsonDecode(raw.first) as Map<String, dynamic>;
  }

  static Future<void> _save(Map<String, dynamic> m) {
    m.removeWhere((_, v) => v is Map && v.isEmpty);
    return prefs.setRawList('file_meta', m.isEmpty ? const [] : [jsonEncode(m)]);
  }

  static Map<String, dynamic> _of(String path) => (_all()[path] as Map<String, dynamic>?) ?? {};

  static bool isStarred(String path) => _of(path)['s'] == true;
  static String? folderOf(String path) => _of(path)['f'] as String?;

  static Future<void> toggleStar(String path) async {
    final m = _all();
    final e = Map<String, dynamic>.from((m[path] as Map?) ?? {});
    isStarred(path) ? e.remove('s') : e['s'] = true;
    m[path] = e;
    await _save(m);
  }

  static Future<void> setFolder(String path, String? folder) async {
    final m = _all();
    final e = Map<String, dynamic>.from((m[path] as Map?) ?? {});
    folder == null || folder.trim().isEmpty ? e.remove('f') : e['f'] = folder.trim();
    m[path] = e;
    await _save(m);
  }

  /// أسماء المجلدات المستخدمة مرتبة
  static List<String> folders() {
    final set = <String>{};
    for (final v in _all().values) {
      final f = (v as Map)['f'];
      if (f is String) set.add(f);
    }
    return set.toList()..sort();
  }

  static Future<void> move(String oldPath, String newPath) async {
    final m = _all();
    final e = m.remove(oldPath);
    if (e != null) m[newPath] = e;
    await _save(m);
  }

  static Future<void> forget(String path) async {
    final m = _all();
    if (m.remove(path) != null) await _save(m);
  }
}
