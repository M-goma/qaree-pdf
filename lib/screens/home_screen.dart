import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../services/local_library.dart';
import '../services/prefs.dart';
import '../services/update_service.dart';
import 'pro_screen.dart';
import 'settings_screen.dart';
import 'viewer_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// قناة تستقبل الملفات المفتوحة من تطبيقات أخرى ("فتح باستخدام")
  static const _channel = MethodChannel('qaree/intent');

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNewFile' && call.arguments is String) {
        _openExternal(call.arguments as String);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      UpdateService.silentCheck(ScaffoldMessenger.of(context));
      _trialNotices();
      try {
        final path = await _channel.invokeMethod<String>('getInitialFile');
        if (path != null) _openExternal(path);
      } catch (_) {}
    });
  }

  Future<void> _trialNotices() async {
    if (prefs.inTrial && prefs.takeTrialWelcome()) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.card_giftcard, size: 48, color: Colors.amber),
          title: const Text('هدية ترحيب 🎁'),
          content: Text(
            'كل مزايا النسخة الكاملة مفتوحة لك مجانًا لمدة ${daysAr(AppPrefs.trialDays)}:\n'
            'التوقيع، والتعديل، والبحث، والوضع الليلي، والعلامات المرجعية.',
            textAlign: TextAlign.center,
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('ابدأ الآن')),
          ],
        ),
      );
    } else if (prefs.takeTrialEndNotice() && mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.hourglass_bottom, size: 44),
          title: const Text('انتهت التجربة المجانية'),
          content: Text(
            'نتمنى أن التطبيق أعجبك 🌷\n'
            'احصل على كل المزايا مدى الحياة بدفعة واحدة ${purchases.priceLabel}.\n'
            'القراءة وفتح الملفات تبقى مجانية دائمًا.',
            textAlign: TextAlign.center,
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('لاحقًا')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                openProScreen(context);
              },
              child: const Text('عرض النسخة الكاملة'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _pickFile() async {
    final res = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    final path = res?.path;
    if (path == null) return;
    // ننسخ الملف إلى مجلد التطبيق حتى يبقى متاحًا في "الملفات الأخيرة"
    final saved = await LocalLibrary.import(path, res!.name);
    _openPath(saved, name: res.name);
  }

  Future<void> _openExternal(String path) async {
    final name = path.split(Platform.pathSeparator).last;
    final saved = await LocalLibrary.import(path, name);
    if (mounted) _openPath(saved, name: name);
  }

  void _openPath(String path, {String? name}) {
    if (!File(path).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الملف غير موجود، ربما نُقل أو حُذف')),
      );
      prefs.removeRecent(path);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ViewerScreen(
        path: path,
        name: name ?? path.split(Platform.pathSeparator).last,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final recent = prefs.recentFiles;
        return Scaffold(
          appBar: AppBar(
            title: const Text('قارئ PDF'),
            actions: [
              IconButton(
                tooltip: prefs.isPurchased ? 'النسخة الكاملة مفعّلة' : 'النسخة الكاملة',
                icon: Icon(
                  prefs.isPurchased ? Icons.workspace_premium : Icons.star_outline,
                  color: prefs.isPurchased ? Colors.amber : null,
                ),
                onPressed: () => openProScreen(context),
              ),
              IconButton(
                tooltip: 'الإعدادات',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _pickFile,
            icon: const Icon(Icons.folder_open),
            label: const Text('فتح ملف'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (!prefs.isPurchased) _ProBanner(onTap: () => openProScreen(context)),
              const SizedBox(height: 8),
              Text('الملفات الأخيرة',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (recent.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 64),
                  child: Column(
                    children: [
                      Icon(Icons.picture_as_pdf,
                          size: 72, color: scheme.primary.withValues(alpha: .5)),
                      const SizedBox(height: 12),
                      const Text('لا توجد ملفات بعد'),
                      const SizedBox(height: 4),
                      Text('اضغط "فتح ملف" لبدء القراءة',
                          style: TextStyle(color: scheme.outline)),
                    ],
                  ),
                ),
              for (final f in recent) _RecentTile(file: f, onOpen: _openPath),
              if (!prefs.isPro && recent.length >= AppPrefs.freeRecentLimit)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'النسخة المجانية تعرض آخر ${AppPrefs.freeRecentLimit} ملفات فقط',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.outline),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({required this.file, required this.onOpen});
  final RecentFile file;
  final void Function(String path, {String? name}) onOpen;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.picture_as_pdf, color: Color(0xFFC62828)),
        title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('توقفت عند صفحة ${file.lastPage}'),
        onTap: () => onOpen(file.path, name: file.name),
        trailing: IconButton(
          tooltip: 'إزالة من القائمة',
          icon: const Icon(Icons.close),
          onPressed: () => LocalLibrary.remove(file.path),
        ),
      ),
    );
  }
}

class _ProBanner extends StatelessWidget {
  const _ProBanner({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(prefs.inTrial ? Icons.card_giftcard : Icons.workspace_premium,
                  color: Colors.amber, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        prefs.inTrial
                            ? 'تجربة مجانية: متبقٍّ ${daysAr(prefs.trialDaysLeft)}'
                            : 'النسخة الكاملة مدى الحياة',
                        style: Theme.of(context).textTheme.titleSmall),
                    Text(prefs.inTrial
                        ? 'احتفظ بالتوقيع والتعديل للأبد بدفعة واحدة ${purchases.priceLabel}'
                        : 'التوقيع، التعديل، البحث، الوضع الليلي — بدفعة واحدة ${purchases.priceLabel}'),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left),
            ],
          ),
        ),
      ),
    );
  }
}
