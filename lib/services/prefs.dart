import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// صياغة عربية صحيحة لعدد الأيام
String daysAr(int n) {
  if (n == 1) return 'يوم واحد';
  if (n == 2) return 'يومان';
  if (n >= 3 && n <= 10) return '$n أيام';
  return '$n يومًا';
}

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
  static const _kPro = 'is_pro';
  static const _kNight = 'night_mode';
  static const _kBookmarks = 'bookmarks_'; // + path
  static const _kTrialStart = 'trial_start';
  static const _kLastSeen = 'last_seen';
  static const _kTrialWelcomed = 'trial_welcomed';
  static const _kTrialEndNotified = 'trial_end_notified';
  static const trialDays = 14;
  static const _kTheme = 'theme_index';
  static const _kThemeMode = 'theme_mode'; // 0 تلقائي، 1 فاتح، 2 داكن
  static const _kOnboarded = 'onboarded';

  static Future<AppPrefs> load() async =>
      AppPrefs._(await SharedPreferences.getInstance());

  // ---------- النسخة المدفوعة + التجربة المجانية ----------
  /// اشترى النسخة الكاملة فعلًا
  bool get isPurchased => _sp.getBool(_kPro) ?? false;

  /// له حق استخدام المزايا المدفوعة (مشترٍ أو داخل فترة التجربة)
  bool get isPro => isPurchased || inTrial;

  bool get inTrial => !isPurchased && trialDaysLeft > 0;

  /// الأيام المتبقية من التجربة (0 = انتهت)
  int get trialDaysLeft {
    final start = _sp.getInt(_kTrialStart);
    if (start == null) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final lastSeen = _sp.getInt(_kLastSeen) ?? now;
    // حماية بسيطة من إرجاع تاريخ الجهاز للخلف
    if (now < start ||
        now < lastSeen - const Duration(days: 1).inMilliseconds) {
      return 0;
    }
    final used = Duration(milliseconds: now - start).inHours / 24;
    return (trialDays - used).ceil().clamp(0, trialDays);
  }

  /// يُستدعى عند فتح التطبيق: يبدأ التجربة أول مرة ويسجّل آخر استخدام
  Future<void> startTrialIfNeeded() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_sp.getInt(_kTrialStart) == null) await _sp.setInt(_kTrialStart, now);
    final last = _sp.getInt(_kLastSeen) ?? 0;
    if (now > last) await _sp.setInt(_kLastSeen, now);
  }

  /// رسالة الترحيب بالتجربة تظهر مرة واحدة فقط
  bool takeTrialWelcome() {
    if (_sp.getBool(_kTrialWelcomed) ?? false) return false;
    _sp.setBool(_kTrialWelcomed, true);
    return true;
  }

  /// تنبيه انتهاء التجربة يظهر مرة واحدة فقط
  bool takeTrialEndNotice() {
    if (isPurchased || trialDaysLeft > 0) return false;
    if (_sp.getBool(_kTrialEndNotified) ?? false) return false;
    _sp.setBool(_kTrialEndNotified, true);
    return true;
  }

  Future<void> setPro(bool v) async {
    await _sp.setBool(_kPro, v);
    notifyListeners();
  }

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

  bool get onboarded => _sp.getBool(_kOnboarded) ?? false;
  Future<void> setOnboarded() async {
    await _sp.setBool(_kOnboarded, true);
    notifyListeners();
  }

  // ---------- الوضع الليلي ----------
  bool get nightMode => isPro && (_sp.getBool(_kNight) ?? false);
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
