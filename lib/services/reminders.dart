import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../main.dart';
import '../platform/env.dart';

/// تذكير بملف معيّن: إشعار على الموبايل، والضغط عليه يفتح الملف
class FileReminder {
  FileReminder({required this.id, required this.path, required this.name, required this.when, required this.text});
  final int id;
  final String path, name, text;
  final DateTime when;

  Map<String, dynamic> toJson() =>
      {'id': id, 'path': path, 'name': name, 'when': when.toIso8601String(), 'text': text};
  factory FileReminder.fromJson(Map<String, dynamic> j) => FileReminder(
        id: (j['id'] as num).toInt(),
        path: j['path'] as String,
        name: j['name'] as String,
        when: DateTime.parse(j['when'] as String),
        text: j['text'] as String? ?? '',
      );
}

class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();

  /// ملف طُلب فتحه بالضغط على إشعار
  static final openRequest = ValueNotifier<String?>(null);

  /// التذكيرات متاحة على أندرويد فقط حاليًا
  static bool get supported => isAndroid;

  static Future<void> init() async {
    if (!supported) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_qaree')),
        onDidReceiveNotificationResponse: (r) {
          final p = r.payload;
          if (p != null && p.isNotEmpty) openRequest.value = p;
        },
      );
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final p = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) && p != null && p.isNotEmpty) {
        openRequest.value = p;
      }
      _cleanup();
    } catch (_) {}
  }

  static List<FileReminder> all() => prefs
      .rawList('reminders')
      .map((s) => FileReminder.fromJson(jsonDecode(s) as Map<String, dynamic>))
      .toList()
    ..sort((a, b) => a.when.compareTo(b.when));

  static List<FileReminder> of(String path) =>
      all().where((r) => r.path == path && r.when.isAfter(DateTime.now())).toList();

  static Future<void> _store(List<FileReminder> list) =>
      prefs.setRawList('reminders', [for (final r in list) jsonEncode(r.toJson())]);

  /// يحذف التذكيرات التي مرّ موعدها من القائمة
  static Future<void> _cleanup() async {
    final now = DateTime.now();
    final list = all();
    final keep = list.where((r) => r.when.isAfter(now)).toList();
    if (keep.length != list.length) await _store(keep);
  }

  /// يعيد false لو المستخدم رفض إذن الإشعارات
  static Future<bool> add({required String path, required String name, required DateTime when, required String text}) async {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final ok = await android?.requestNotificationsPermission() ?? true;
    if (!ok) return false;
    final id = DateTime.now().millisecondsSinceEpoch ~/ 1000 % 2000000000;
    await _plugin.zonedSchedule(
      id: id,
      scheduledDate: tz.TZDateTime.from(when.toUtc(), tz.UTC),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'file_reminders',
          'تذكيرات الملفات',
          channelDescription: 'تذكير بفتح ملف في الموعد الذي اخترته',
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_qaree',
        ),
      ),
      // بدون إذن «المنبّهات الدقيقة»: قد يتأخر الإشعار دقائق قليلة لتوفير البطارية
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: 'تذكير: $name',
      body: text.isEmpty ? 'اضغط لفتح الملف' : text,
      payload: path,
    );
    await _store([...all(), FileReminder(id: id, path: path, name: name, when: when, text: text)]);
    return true;
  }

  static Future<void> cancel(FileReminder r) async {
    try {
      await _plugin.cancel(id: r.id);
    } catch (_) {}
    await _store(all()..removeWhere((x) => x.id == r.id));
  }

  /// عند حذف الملف من التطبيق
  static Future<void> cancelFor(String path) async {
    for (final r in all().where((r) => r.path == path)) {
      await cancel(r);
    }
  }

  /// عند إعادة تسمية الملف: التذكير يفتح المسار الجديد
  static Future<void> moveFile(String oldPath, String newPath, String newName) async {
    final list = all();
    if (!list.any((r) => r.path == oldPath)) return;
    for (final r in list.where((r) => r.path == oldPath).toList()) {
      await cancel(r);
      if (r.when.isAfter(DateTime.now())) {
        await add(path: newPath, name: newName, when: r.when, text: r.text);
      }
    }
  }
}
