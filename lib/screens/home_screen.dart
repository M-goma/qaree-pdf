import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../services/doc_kind.dart';
import '../services/local_library.dart';
import '../services/pdf_tools.dart';
import '../services/prefs.dart';
import '../services/update_service.dart';
import '../ui/app_theme.dart';
import '../ui/motion.dart';
import 'merge_screen.dart';
import 'office_viewer_screen.dart';
import 'pro_screen.dart';
import 'scan_review_screen.dart';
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
  DocKind? _filter;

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
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ابدأ الآن'),
            ),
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
              onPressed: () => Navigator.pop(ctx),
              child: const Text('لاحقًا'),
            ),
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

  Future<void> _runTool(
    Future<(String, String)?> Function() job,
    String waitText,
  ) async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(child: Text(waitText)),
            ],
          ),
        ),
      ),
    );
    try {
      final r = await job();
      nav.pop();
      if (r == null) return;
      final (path, name) = r;
      await prefs.touchRecent(path, name, 1);
      nav.push(
        MaterialPageRoute(
          builder: (_) => ViewerScreen(path: path, name: name),
        ),
      );
    } on PdfToolException catch (e) {
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// الماسح الضوئي: مجاني للجميع
  Future<void> _scan() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      var shown = false;
      final r = await PdfTools.scan(
        onDownloading: (pct) {
          if (shown) return;
          shown = true;
          messenger.showSnackBar(
            const SnackBar(
              duration: Duration(seconds: 20),
              content: Text(
                'جارٍ تجهيز الماسح الضوئي لأول مرة من Google... لحظات وتفتح الكاميرا',
              ),
            ),
          );
        },
      );
      messenger.hideCurrentSnackBar();
      if (r == null || !mounted) return;
      await _review(r, enhance: false, allowCamera: false);
    } on ScannerUnavailable catch (e) {
      messenger.hideCurrentSnackBar();
      if (mounted) await _cameraFallback(e.details);
    } on PdfToolException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// بديل مضمون: التصوير بكاميرا الموبايل العادية ثم تحسين الصورة وتحويلها PDF
  Future<void> _cameraFallback(String details) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.photo_camera, size: 40),
        title: const Text('نصوّر بالكاميرا العادية؟'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'الماسح المتقدم من Google غير متاح على جهازك الآن.\n'
              'يمكنك تصوير الأوراق بالكاميرا، وسيحسّن التطبيق وضوحها ويحوّلها إلى PDF.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            SelectableText(
              'تفاصيل للدعم: $details',
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.outline),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.photo_camera),
            label: const Text('تصوير'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    // بدون ضغط من منتقي الصور حتى يبقى اتجاه الكاميرا مسجّلًا كما هو
    final x = await ImagePicker().pickImage(source: ImageSource.camera);
    if (x == null || !mounted) return;
    await _review([x.path], enhance: true, allowCamera: true);
  }

  /// شاشة مراجعة الصفحات (تدوير/حذف) ثم فتح الملف الناتج
  Future<void> _review(List<String> images,
      {required bool enhance, required bool allowCamera}) async {
    final r = await Navigator.of(context).push<(String, String)>(
      MaterialPageRoute(
        builder: (_) => ScanReviewScreen(
            images: images, enhance: enhance, allowCamera: allowCamera),
      ),
    );
    if (r == null || !mounted) return;
    final (path, name) = r;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ViewerScreen(path: path, name: name)),
    );
  }


  /// صور من المعرض ← PDF: مجاني للجميع
  Future<void> _images() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    final paths = [
      for (final f in picked)
        if (f.path != null) f.path!,
    ];
    if (paths.isEmpty || !mounted) return;
    await _runTool(
      () => PdfTools.imagesToPdf(paths),
      'جارٍ تحويل ${paths.length} صورة إلى PDF...',
    );
  }

  /// دمج الملفات: ضمن النسخة الكاملة
  void _merge() {
    if (!requirePro(context)) return;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const MergeScreen()));
  }

  Future<void> _pickFile() async {
    final res = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: DocKind.pickerExtensions,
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
    final n = name ?? path.split(Platform.pathSeparator).last;
    final kind = DocKind.of(n);
    if (kind == DocKind.legacy || kind == DocKind.unknown) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(kind == DocKind.legacy
            ? 'هذه صيغة قديمة (.doc / .xls / .ppt) غير مدعومة بعد. احفظها بالصيغة الحديثة ثم افتحها.'
            : 'نوع الملف غير مدعوم'),
      ));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => kind == DocKind.pdf
            ? ViewerScreen(path: path, name: n)
            : OfficeViewerScreen(path: path, name: n),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final all = prefs.recentFiles;
        final recent = _filter == null
            ? all
            : all.where((f) => DocKind.of(f.name) == _filter).toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('قارئ الملفات'),
            actions: [
              IconButton(
                tooltip: prefs.isPurchased
                    ? 'النسخة الكاملة مفعّلة'
                    : 'النسخة الكاملة',
                icon: Icon(
                  prefs.isPurchased
                      ? Icons.workspace_premium
                      : Icons.star_outline,
                  color: prefs.isPurchased ? Colors.amber : null,
                ),
                onPressed: () => openProScreen(context),
              ),
              IconButton(
                tooltip: 'الإعدادات',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                ),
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
              if (!prefs.isPurchased)
                FadeSlideIn(
                  child: _ProBanner(onTap: () => openProScreen(context)),
                ),
              const SizedBox(height: 12),
              _ToolsRow(
                onOpen: _pickFile,
                onScan: _scan,
                onImages: _images,
                onMerge: _merge,
              ),
              const SizedBox(height: 16),
              FadeSlideIn(
                index: 5,
                child: Text(
                  'الملفات الأخيرة',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 8),
              if (all.isNotEmpty)
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final k in [null, DocKind.pdf, DocKind.docx, DocKind.xlsx, DocKind.pptx])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(k == null ? 'الكل' : k.label),
                            selected: _filter == k,
                            selectedColor: (k?.color ?? scheme.primary).withValues(alpha: .18),
                            avatar: k == null ? null : Icon(k.icon, size: 16, color: k.color),
                            onSelected: (_) => setState(() => _filter = k),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              if (recent.isEmpty && _filter != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Text('لا توجد ملفات ${_filter!.label} حديثة',
                      textAlign: TextAlign.center, style: TextStyle(color: scheme.outline)),
                ),
              if (all.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 64),
                  child: Column(
                    children: [
                      Float3D(
                        child: Container(
                          width: 110,
                          height: 110,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(28),
                            gradient: LinearGradient(
                              colors: [
                                scheme.primary,
                                appThemes[prefs.themeIndex.clamp(
                                      0,
                                      appThemes.length - 1,
                                    )]
                                    .accent,
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: scheme.primary.withValues(alpha: .35),
                                blurRadius: 30,
                                offset: const Offset(0, 16),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.picture_as_pdf,
                            size: 60,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const SizedBox(height: 12),
                      const Text('لا توجد ملفات بعد'),
                      const SizedBox(height: 4),
                      Text(
                        'افتح PDF أو وورد أو إكسل أو باوربوينت',
                        style: TextStyle(color: scheme.outline),
                      ),
                    ],
                  ),
                ),
              for (final (i, f) in recent.indexed)
                FadeSlideIn(
                  key: ValueKey(f.path),
                  index: 6 + i,
                  child: _RecentTile(file: f, onOpen: _openPath),
                ),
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
    final kind = DocKind.of(file.name);
    return Tilt3D(
      maxAngle: 0.08,
      onTap: () => onOpen(file.path, name: file.name),
      child: Card(
        child: ListTile(
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: kind.color,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Text(kind.badge,
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: kind.badge.length > 1 ? 11 : 16)),
          ),
          title: Text(
            file.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(kind == DocKind.pdf
              ? 'PDF • توقفت عند صفحة ${file.lastPage}'
              : kind.label),
          trailing: IconButton(
            tooltip: 'إزالة من القائمة',
            icon: const Icon(Icons.close),
            onPressed: () => LocalLibrary.remove(file.path),
          ),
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
    final t = appThemes[prefs.themeIndex.clamp(0, appThemes.length - 1)];
    return Tilt3D(
      maxAngle: 0.1,
      onTap: onTap,
      child: AnimatedGradient(
        colors: [scheme.primary, t.accent],
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Spin3D(
                seconds: 6,
                child: Icon(
                  prefs.inTrial ? Icons.card_giftcard : Icons.workspace_premium,
                  color: Colors.amberAccent,
                  size: 40,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      prefs.inTrial
                          ? 'تجربة مجانية: متبقٍّ ${daysAr(prefs.trialDaysLeft)}'
                          : 'النسخة الكاملة مدى الحياة',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      prefs.inTrial
                          ? 'احتفظ بالتوقيع والتعديل للأبد بدفعة واحدة ${purchases.priceLabel}'
                          : 'التوقيع، التعديل، البحث، الوضع الليلي — بدفعة واحدة ${purchases.priceLabel}',
                      style: const TextStyle(color: Colors.white, height: 1.5),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolsRow extends StatelessWidget {
  const _ToolsRow({
    required this.onOpen,
    required this.onScan,
    required this.onImages,
    required this.onMerge,
  });
  final VoidCallback onOpen, onScan, onImages, onMerge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var n = 0;
    Widget tile(IconData icon, String label, VoidCallback onTap, Color color) =>
        Expanded(
          child: FadeSlideIn(
            index: ++n,
            child: Tilt3D(
              onTap: onTap,
              child: Card(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [color.withValues(alpha: .75), color],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: color.withValues(alpha: .35),
                              blurRadius: 10,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Icon(icon, color: Colors.white),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        label,
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
    return Row(
      children: [
        tile(Icons.folder_open, 'فتح ملف', onOpen, scheme.primary),
        tile(
          Icons.document_scanner,
          'مسح ضوئي',
          onScan,
          const Color(0xFF1565C0),
        ),
        tile(
          Icons.photo_library,
          'صور إلى PDF',
          onImages,
          const Color(0xFF2E7D32),
        ),
        tile(Icons.merge_type, 'دمج ملفات', onMerge, const Color(0xFF6A1B9A)),
      ],
    );
  }
}
