import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../editor/signature_store.dart';
import '../platform/env.dart';
import '../services/app_lock.dart';
import '../services/backup.dart';
import '../platform/pdf_source.dart';
import '../main.dart';
import '../services/update_service.dart';
import '../ui/app_theme.dart';
import '../ui/developer_card.dart';
import 'intro_video.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('الإعدادات')),
        body: ListView(
          children: [
            const _Header('المظهر'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Wrap(
                spacing: 4,
                runSpacing: 12,
                children: [
                  for (final (i, t) in appThemes.indexed)
                    SizedBox(
                      width: 76,
                      child: Semantics(
                        label: 'ثيم ${t.name}',
                        selected: prefs.themeIndex == i,
                        child: GestureDetector(
                          onTap: () => prefs.setThemeIndex(i),
                          child: Column(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                width: 50,
                                height: 50,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [t.seed, t.accent],
                                  ),
                                  border: Border.all(
                                    color: prefs.themeIndex == i
                                        ? Theme.of(context).colorScheme.onSurface
                                        : Colors.transparent,
                                    width: 3,
                                  ),
                                  boxShadow: [
                                    if (prefs.themeIndex == i)
                                      BoxShadow(
                                        color: t.seed.withValues(alpha: .5),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                  ],
                                ),
                                child: prefs.themeIndex == i
                                    ? const Icon(Icons.check, color: Colors.white)
                                    : null,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                t.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: prefs.themeIndex == i ? FontWeight.w800 : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                appThemes[prefs.themeIndex.clamp(0, appThemes.length - 1)].name,
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                      value: 0,
                      icon: Icon(Icons.brightness_auto),
                      label: Text('تلقائي')),
                  ButtonSegment(
                      value: 1, icon: Icon(Icons.light_mode), label: Text('فاتح')),
                  ButtonSegment(
                      value: 2, icon: Icon(Icons.dark_mode), label: Text('داكن')),
                ],
                selected: {prefs.themeModeIndex},
                onSelectionChanged: (v) => prefs.setThemeMode(v.first),
              ),
            ),
            const _Header('القراءة'),
            SwitchListTile(
              secondary: const Icon(Icons.dark_mode),
              title: const Text('الوضع الليلي للملفات'),
              value: prefs.nightMode,
              onChanged: prefs.setNightMode,
            ),
            if (AppLock.supported) ...[
              const _Header('الأمان'),
              SwitchListTile(
                secondary: const Icon(Icons.fingerprint),
                title: const Text('قفل التطبيق بالبصمة'),
                subtitle: const Text('يُطلب عند فتح التطبيق، وعند الرجوع إليه بعد دقيقة'),
                value: AppLock.enabled,
                onChanged: (v) async {
                  final messenger = ScaffoldMessenger.of(context);
                  final err = await AppLock.setEnabled(v);
                  messenger.showSnackBar(SnackBar(
                    content: Text(err ?? (v ? 'تم تفعيل قفل التطبيق 🔒' : 'تم إيقاف قفل التطبيق')),
                  ));
                },
              ),
            ],
            const _Header('البيانات'),
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('حفظ نسخة احتياطية'),
              subtitle: const Text('كل ملفاتك وتوقيعاتك وملاحظاتك ومجلداتك في ملف واحد'),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                messenger.showSnackBar(const SnackBar(content: Text('جارٍ تجهيز النسخة الاحتياطية...')));
                try {
                  final n = await Backup.export();
                  messenger.hideCurrentSnackBar();
                  if (n != null) {
                    messenger.showSnackBar(SnackBar(content: Text('تم حفظ نسخة احتياطية فيها $n ${n == 1 ? 'ملف' : 'ملفات'}')));
                  }
                } catch (_) {
                  messenger.hideCurrentSnackBar();
                  messenger.showSnackBar(const SnackBar(content: Text('تعذّر حفظ النسخة الاحتياطية')));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.restore),
              title: const Text('استعادة من نسخة احتياطية'),
              subtitle: const Text('على موبايل جديد أو بعد إعادة تثبيت التطبيق'),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                final res = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['zip']);
                if (res == null) return;
                try {
                  final n = await Backup.restore(await res.xFile.readAsBytes());
                  messenger.showSnackBar(SnackBar(content: Text('تمت استعادة $n ${n == 1 ? 'ملف' : 'ملفات'} ✅')));
                } catch (_) {
                  messenger.showSnackBar(const SnackBar(content: Text('هذا ليس ملف نسخة احتياطية من «قارئ الملفات»')));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.draw),
              title: const Text('التوقيعات المحفوظة'),
              subtitle: const Text('عرض أو حذف توقيعاتك'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const _SignaturesScreen()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('مسح قائمة الملفات الأخيرة'),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('مسح القائمة؟'),
                    content: const Text(
                      'ستُمسح القائمة فقط، ولن تُحذف ملفاتك الأصلية.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('إلغاء'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('مسح'),
                      ),
                    ],
                  ),
                );
                if (ok == true) await prefs.clearRecent();
              },
            ),
            const _Header('التطبيق'),
            ListTile(
              leading: const Icon(Icons.smart_display_outlined),
              title: const Text('الفيديو التعريفي'),
              subtitle: const Text('كل المميزات في دقيقة'),
              onTap: () => openIntroVideo(context),
            ),
            ListTile(
              leading: const Icon(Icons.explore_outlined),
              title: const Text('الجولة التعريفية'),
              subtitle: const Text('تعرّف على أدوات التطبيق خطوة بخطوة'),
              onTap: () async {
                for (final id in ['tour_home', 'tour_viewer', 'tour_scan']) {
                  await prefs.resetTip(id);
                }
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              },
            ),
            if (!isWeb) ListTile(
              leading: const Icon(Icons.system_update),
              title: const Text('البحث عن تحديث'),
              onTap: () => UpdateService.manualCheck(context),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('حول التطبيق'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AboutScreen()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'تطوير $kDeveloperName',
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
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
    child: Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.bold,
      ),
    ),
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
          Text(
            'قارئ الملفات',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (context, s) => Text(
              s.hasData
                  ? 'الإصدار ${s.data!.version} (${s.data!.buildNumber})'
                  : '',
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'اقرأ PDF ووورد وإكسل وباوربوينت، ووقّع ملفاتك بسهولة.\nمجاني بالكامل، بلا إعلانات، وملفاتك لا تغادر جهازك.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          const IntroVideoCard(),
          const SizedBox(height: 16),
          const DeveloperCard(),
          const SizedBox(height: 16),
          if (!isWeb) FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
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
                  subtitle: Text(
                    isAndroid ? 'أرسل لهم الفيديو التعريفي مع رابط التحميل' : 'أرسل لهم رابط التحميل',
                  ),
                  onTap: shareIntroVideo,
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
                    context: context,
                    applicationName: 'قارئ الملفات',
                  ),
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
  late Future<List<String>> _files = SignatureStore.list();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التوقيعات المحفوظة')),
      body: FutureBuilder(
        future: _files,
        builder: (context, s) {
          final files = s.data;
          if (files == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (files.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'لا توجد توقيعات بعد.\nأضف توقيعك من شاشة «تعديل وتوقيع».',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final f in files)
                Card(
                  child: ListTile(
                    title: SizedBox(
                      height: 64,
                      child: FsImage(f, fit: BoxFit.contain),
                    ),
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
