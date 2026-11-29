import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../editor/signature_store.dart';
import '../main.dart';
import '../services/prefs.dart' show daysAr;
import '../services/update_service.dart';
import 'pro_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([prefs, purchases]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('الإعدادات')),
        body: ListView(
          children: [
            const _Header('النسخة الكاملة'),
            ListTile(
              leading: Icon(
                  prefs.isPurchased
                      ? Icons.workspace_premium
                      : prefs.inTrial
                          ? Icons.card_giftcard
                          : Icons.star_outline,
                  color: prefs.isPurchased || prefs.inTrial ? Colors.amber : null),
              title: Text(prefs.isPurchased
                  ? 'مفعّلة مدى الحياة ✅'
                  : prefs.inTrial
                      ? 'تجربة مجانية — متبقٍّ ${daysAr(prefs.trialDaysLeft)}'
                      : 'انتهت التجربة المجانية'),
              subtitle: prefs.isPurchased
                  ? null
                  : Text('احصل عليها مدى الحياة بـ ${purchases.priceLabel} مرة واحدة'),
              onTap: () => openProScreen(context),
            ),
            if (!prefs.isPurchased)
              ListTile(
                leading: const Icon(Icons.restore),
                title: const Text('استعادة الشراء'),
                subtitle: const Text('لو اشتريت من قبل على هذا الحساب'),
                onTap: () async {
                  await purchases.restore();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('جارٍ التحقق من مشترياتك على Google Play...')));
                  }
                },
              ),
            const _Header('القراءة'),
            SwitchListTile(
              secondary: const Icon(Icons.dark_mode),
              title: const Text('الوضع الليلي للملفات'),
              subtitle: prefs.isPro ? null : const Text('ضمن النسخة الكاملة'),
              value: prefs.nightMode,
              onChanged: (v) {
                if (requirePro(context)) prefs.setNightMode(v);
              },
            ),
            const _Header('البيانات'),
            ListTile(
              leading: const Icon(Icons.draw),
              title: const Text('التوقيعات المحفوظة'),
              subtitle: const Text('عرض أو حذف توقيعاتك'),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const _SignaturesScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('مسح قائمة الملفات الأخيرة'),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('مسح القائمة؟'),
                    content: const Text('ستُمسح القائمة فقط، ولن تُحذف ملفاتك الأصلية.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('إلغاء')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('مسح')),
                    ],
                  ),
                );
                if (ok == true) await prefs.clearRecent();
              },
            ),
            const _Header('التطبيق'),
            ListTile(
              leading: const Icon(Icons.system_update),
              title: const Text('البحث عن تحديث'),
              onTap: () => UpdateService.manualCheck(context),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('حول التطبيق'),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const AboutScreen())),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text,
            style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold)),
      );
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('حول التطبيق')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Image.asset('assets/icon.png', width: 96, height: 96),
          ),
          const SizedBox(height: 12),
          Text('قارئ PDF',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall),
          FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (context, s) => Text(
              s.hasData ? 'الإصدار ${s.data!.version} (${s.data!.buildNumber})' : '',
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'اقرأ ملفات PDF ووقّعها بسهولة.\nبلا إعلانات، وملفاتك لا تغادر جهازك.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => UpdateService.manualCheck(context),
            icon: const Icon(Icons.system_update),
            label: const Text('البحث عن تحديث'),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.star_rate, color: Colors.amber),
                  title: const Text('قيّم التطبيق'),
                  subtitle: const Text('رأيك يساعدنا على التطوير'),
                  onTap: UpdateService.openStore,
                ),
                ListTile(
                  leading: const Icon(Icons.share),
                  title: const Text('شارك التطبيق مع أصدقائك'),
                  onTap: () => SharePlus.instance.share(ShareParams(
                      text: 'جرّب «قارئ PDF» لقراءة الملفات وتوقيعها بسهولة:\n$kStoreUrl')),
                ),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('سياسة الخصوصية'),
                  onTap: () => UpdateService.openUrl(kPrivacyUrl),
                ),
                ListTile(
                  leading: const Icon(Icons.gavel_outlined),
                  title: const Text('تراخيص المكتبات المستخدمة'),
                  onTap: () => showLicensePage(
                      context: context, applicationName: 'قارئ PDF'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SignaturesScreen extends StatefulWidget {
  const _SignaturesScreen();

  @override
  State<_SignaturesScreen> createState() => _SignaturesScreenState();
}

class _SignaturesScreenState extends State<_SignaturesScreen> {
  late Future<List<dynamic>> _files = SignatureStore.list();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التوقيعات المحفوظة')),
      body: FutureBuilder(
        future: _files,
        builder: (context, s) {
          final files = s.data;
          if (files == null) return const Center(child: CircularProgressIndicator());
          if (files.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('لا توجد توقيعات بعد.\nأضف توقيعك من شاشة «تعديل وتوقيع».',
                    textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final f in files)
                Card(
                  child: ListTile(
                    title: SizedBox(height: 64, child: Image.file(f, fit: BoxFit.contain)),
                    trailing: IconButton(
                      tooltip: 'حذف',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await SignatureStore.delete(f);
                        setState(() => _files = SignatureStore.list());
                      },
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
