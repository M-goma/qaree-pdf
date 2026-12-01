import 'dart:convert';
import 'dart:io';

import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../platform/env.dart';

const kPackageId = 'com.qareepdf.reader';
const kPrivacyUrl = 'https://m-goma.github.io/qaree-pdf/privacy.html';
const kStoreUrl = 'https://play.google.com/store/apps/details?id=$kPackageId';

/// صفحة تحميل نسخة الكمبيوتر ورابط نسخة المتصفح
const kDownloadUrl = 'https://m-goma.github.io/qaree-pdf/download/';
const kWebAppUrl = 'https://m-goma.github.io/qaree-pdf/app/';

enum UpdateCheck { available, upToDate, unavailable }

/// البحث عن تحديث من Google Play وتثبيته من داخل التطبيق
class UpdateService {
  static Future<UpdateCheck> check() async {
    if (isDesktop) return _checkDesktop();
    if (isWeb) return UpdateCheck.upToDate; // نسخة المتصفح دائمًا أحدث إصدار
    try {
      final info = await InAppUpdate.checkForUpdate();
      return info.updateAvailability == UpdateAvailability.updateAvailable
          ? UpdateCheck.available
          : UpdateCheck.upToDate;
    } catch (_) {
      // يحدث مثلًا لو التطبيق مثبّت من ملف APK وليس من Google Play
      return UpdateCheck.unavailable;
    }
  }

  /// نسخة الكمبيوتر: نقارن رقم الإصدار بملف صغير على صفحة التحميل
  static Future<UpdateCheck> _checkDesktop() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse('${kDownloadUrl}version.json'));
      final res = await req.close();
      if (res.statusCode != 200) return UpdateCheck.unavailable;
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      final latest = (j['build'] as num).toInt();
      final mine = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      return latest > mine ? UpdateCheck.available : UpdateCheck.upToDate;
    } catch (_) {
      return UpdateCheck.unavailable;
    } finally {
      client.close(force: true);
    }
  }

  /// يفتح شاشة التحديث الرسمية من جوجل
  static Future<void> install() async {
    if (isDesktop) return openUrl(kDownloadUrl);
    try {
      await InAppUpdate.performImmediateUpdate();
    } catch (_) {
      await openStore();
    }
  }

  static Future<void> openStore() async {
    if (isComputer) {
      await openUrl(kStoreUrl);
      return;
    }
    final market = Uri.parse('market://details?id=$kPackageId');
    if (!await launchUrl(market, mode: LaunchMode.externalApplication)) {
      await launchUrl(
        Uri.parse(kStoreUrl),
        mode: LaunchMode.externalApplication,
      );
    }
  }

  static Future<void> openUrl(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  /// بحث صامت عند فتح التطبيق: يظهر شريط صغير فقط لو يوجد تحديث
  static Future<void> silentCheck(ScaffoldMessengerState messenger) async {
    if (await check() != UpdateCheck.available) return;
    messenger.showSnackBar(
      SnackBar(
        content: const Text('يتوفر إصدار جديد من التطبيق'),
        duration: const Duration(seconds: 10),
        action: SnackBarAction(label: 'تحديث', onPressed: install),
      ),
    );
  }

  /// بحث يدوي من الإعدادات أو شاشة «حول» مع رسالة بالنتيجة
  static Future<void> manualCheck(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('جارٍ البحث عن تحديث...'),
        duration: Duration(seconds: 2),
      ),
    );
    final r = await check();
    messenger.hideCurrentSnackBar();
    switch (r) {
      case UpdateCheck.available:
        await install();
      case UpdateCheck.upToDate:
        messenger.showSnackBar(
          const SnackBar(content: Text('أنت تستخدم أحدث إصدار ✅')),
        );
      case UpdateCheck.unavailable:
        messenger.showSnackBar(
          SnackBar(
            content: Text(isDesktop
                ? 'تعذّر البحث عن تحديث. تأكد من الاتصال بالإنترنت أو افتح صفحة التحميل.'
                : 'تعذّر البحث من داخل التطبيق. افتح صفحة التطبيق على Google Play.'),
            action: isDesktop
                ? SnackBarAction(label: 'صفحة التحميل', onPressed: () => openUrl(kDownloadUrl))
                : SnackBarAction(label: 'فتح المتجر', onPressed: openStore),
          ),
        );
    }
  }
}
