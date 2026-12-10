import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ملف حديث الفتح
class RecentFile {
  final String path;
  final String name;
  final int lastPage;
  final DateTime openedAt;

  RecentFile({
    required this.path,
    required this.name,
    required this.lastPage,
    required this.openedAt,
  });

  Map<String, dynamic> toJson() => {
    'path': path,
    'name': name,
    'lastPage': lastPage,
    'openedAt': openedAt.toIso8601String(),
  };

  factory RecentFile.fromJson(Map<String, dynamic> j) => RecentFile(
    path: j['path'] as String,
    name: j['name'] as String,
    lastPage: (j['lastPage'] as num?)?.toInt() ?? 1,
    openedAt:
        DateTime.tryParse(j['openedAt'] as String? ?? '') ?? DateTime.now(),
  );
}

/// كل الإعدادات المحفوظة على الجهاز (لا شيء يُرسل للإنترنت)
class AppPrefs extends ChangeNotifier {
  AppPrefs._(this._sp);
  final SharedPreferences _sp;

  static const freeRecentLimit = 5;
  static const _kRecent = 'recent_files';
  static const _kNight = 'night_mode';
  static const _kBookmarks = 'bookmarks_'; // + path
  static const _kTheme = 'theme_index';
  static const _kThemeMode = 'theme_mode'; // 0 تلقائي، 1 فاتح، 2 داكن
  static const _kOnboarded = 'onboarded';
  static const _kScanColor = 'scan_color';

  static Future<AppPrefs> load() async =>
      AppPrefs._(await SharedPreferences.getInstance());

  // ---------- التطبيق مجاني بالكامل: كل المزايا مفتوحة للجميع ----------
  bool get isPro => true;

  // ---------- المظهر ----------
  int get themeIndex => _sp.getInt(_kTheme) ?? 0;
  Future<void> setThemeIndex(int i) async {
    await _sp.setInt(_kTheme, i);
    notifyListeners();
  }

  int get themeModeIndex => _sp.getInt(_kThemeMode) ?? 0;
  Future<void> setThemeMode(int i) async {
    await _sp.setInt(_kThemeMode, i);
    notifyListeners();
  }

  /// آخر نوع ألوان اختاره المستخدم للمسح (افتراضيًا: ألوان أصلية)
  int get scanColorIndex => _sp.getInt(_kScanColor) ?? 0;
  Future<void> setScanColorIndex(int i) => _sp.setInt(_kScanColor, i);

  bool get onboarded => _sp.getBool(_kOnboarded) ?? false;
  Future<void> setOnboarded() async {
    await _sp.setBool(_kOnboarded, true);
    notifyListeners();
  }

  // ---------- الوضع الليلي ----------
  bool get nightMode => _sp.getBool(_kNight) ?? false;
  Future<void> setNightMode(bool v) async {
    await _sp.setBool(_kNight, v);
    notifyListeners();
  }

  // ---------- الملفات الحديثة ----------
  List<RecentFile> get recentFiles {
    final raw = _sp.getStringList(_kRecent) ?? [];
    final list = raw
        .map((s) => RecentFile.fromJson(jsonDecode(s) as Map<String, dynamic>))
        .toList();
    return isPro ? list : list.take(freeRecentLimit).toList();
  }

  int lastPageOf(String path) {
    final raw = _sp.getStringList(_kRecent) ?? [];
    for (final s in raw) {
      final f = RecentFile.fromJson(jsonDecode(s) as Map<String, dynamic>);
      if (f.path == path) return f.lastPage;
    }
    return 1;
  }

  Future<void> touchRecent(String path, String name, int page) async {
    final raw = _sp.getStringList(_kRecent) ?? [];
    final list = raw
        .map((s) => RecentFile.fromJson(jsonDecode(s) as Map<String, dynamic>))
        .where((f) => f.path != path)
        .toList();
    list.insert(
      0,
      RecentFile(
        path: path,
        name: name,
        lastPage: page,
        openedAt: DateTime.now(),
      ),
    );
    await _sp.setStringList(
      _kRecent,
      list.take(100).map((f) => jsonEncode(f.toJson())).toList(),
    );
    notifyListeners();
  }

  /// إعادة تسمية ملف في القائمة الأخيرة (مع الحفاظ على آخر صفحة)
  Future<void> renameRecent(String oldPath, String newPath, String newName) async {
    final raw = _sp.getStringList(_kRecent) ?? [];
    final out = <String>[];
    for (final s in raw) {
      final f = RecentFile.fromJson(jsonDecode(s) as Map<String, dynamic>);
      out.add(f.path == oldPath
          ? jsonEncode(RecentFile(path: newPath, name: newName, lastPage: f.lastPage, openedAt: f.openedAt).toJson())
          : s);
    }
    await _sp.setStringList(_kRecent, out);
    // العلامات والملاحظات تنتقل مع الملف
    for (final k in ['bookmarks_', 'notes_']) {
      final v = _sp.getStringList('$k$oldPath');
      if (v != null) {
        await _sp.setStringList('$k$newPath', v);
        await _sp.remove('$k$oldPath');
      }
    }
    notifyListeners();
  }

  /// إرجاع ملف للقائمة بعد حذفه بالخطأ (زر «تراجع»)
  Future<void> restoreRecent(RecentFile f) async {
    final raw = _sp.getStringList(_kRecent) ?? [];
    raw.insert(0, jsonEncode(f.toJson()));
    await _sp.setStringList(_kRecent, raw);
    notifyListeners();
  }

  // ---------- بيانات مرتبطة بالملف (ملاحظات، تذكيرات) ----------
  List<String> rawList(String key) => _sp.getStringList(key) ?? const [];
  Future<void> setRawList(String key, List<String> v) async {
    v.isEmpty ? await _sp.remove(key) : await _sp.setStringList(key, v);
    notifyListeners();
  }

  // ---------- النسخ الاحتياطي ----------
  static const _backupPrefixes = ['recent_files', 'notes_', 'bookmarks_', 'file_meta'];

  /// بيانات الملفات (القائمة، الملاحظات، العلامات، المفضلة والمجلدات)
  Map<String, List<String>> exportData() => {
        for (final k in _sp.getKeys())
          if (_backupPrefixes.any(k.startsWith) && _sp.get(k) is List) k: _sp.getStringList(k) ?? const [],
      };

  Future<void> importData(Map<String, List<String>> data) async {
    for (final e in data.entries) {
      if (!_backupPrefixes.any(e.key.startsWith)) continue;
      await _sp.setStringList(e.key, e.value);
    }
    notifyListeners();
  }

  /// تفضيل عام: هل ظهرت نصيحة أداة معيّنة من قبل؟
  bool tipShown(String id) => _sp.getBool('tip_$id') ?? false;
  Future<void> markTip(String id) => _sp.setBool('tip_$id', true);
  Future<void> resetTip(String id) => _sp.remove('tip_$id');

  Future<void> clearRecent() async {
    await _sp.remove(_kRecent);
    notifyListeners();
  }

  Future<void> removeRecent(String path) async {
    final raw = _sp.getStringList(_kRecent) ?? [];
    raw.removeWhere(
      (s) => (jsonDecode(s) as Map<String, dynamic>)['path'] as String == path,
    );
    await _sp.setStringList(_kRecent, raw);
    notifyListeners();
  }

  // ---------- العلامات المرجعية ----------
  List<int> bookmarksOf(String path) =>
      (_sp.getStringList('$_kBookmarks$path') ?? []).map(int.parse).toList()
        ..sort();

  Future<void> toggleBookmark(String path, int page) async {
    final set = bookmarksOf(path).toSet();
    set.contains(page) ? set.remove(page) : set.add(page);
    await _sp.setStringList(
      '$_kBookmarks$path',
      set.map((e) => e.toString()).toList(),
    );
    notifyListeners();
  }
}
