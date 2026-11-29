import 'package:in_app_update/in_app_update.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

const kPackageId = 'com.qareepdf.reader';
const kPrivacyUrl = 'https://m-goma.github.io/qaree-pdf/privacy.html';
const kStoreUrl = 'https://play.google.com/store/apps/details?id=$kPackageId';

enum UpdateCheck { available, upToDate, unavailable }

/// البحث عن تحديث من Google Play وتثبيته من داخل التطبيق
class UpdateService {
  static Future<UpdateCheck> check() async {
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

  /// يفتح شاشة التحديث الرسمية من جوجل
  static Future<void> install() async {
    try {
      await InAppUpdate.performImmediateUpdate();
    } catch (_) {
      await openStore();
    }
  }

  static Future<void> openStore() async {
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
            content: const Text(
              'تعذّر البحث من داخل التطبيق. افتح صفحة التطبيق على Google Play.',
            ),
            action: SnackBarAction(label: 'فتح المتجر', onPressed: openStore),
          ),
        );
    }
  }
}
