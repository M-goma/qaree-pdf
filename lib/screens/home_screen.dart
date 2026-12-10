import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:quick_actions/quick_actions.dart';

import '../main.dart';
import '../platform/env.dart';
import '../platform/fs.dart';
import '../services/doc_kind.dart';
import '../services/file_meta.dart';
import '../services/local_library.dart';
import '../services/pdf_tools.dart';
import '../services/reminders.dart';
import '../services/prefs.dart';
import '../services/update_service.dart';
import '../ui/app_theme.dart';
import '../editor/editor_screen.dart';
import '../ui/file_actions.dart';
import '../ui/motion.dart';
import '../ui/tour.dart';
import 'convert_screen.dart';
import 'file_tools.dart';
import 'merge_screen.dart';
import 'office_viewer_screen.dart';
import 'scan_review_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// قناة تستقبل الملفات المفتوحة من تطبيقات أخرى ("فتح باستخدام")
  static const _channel = MethodChannel('qaree/intent');
  DocKind? _filter;
  bool _starOnly = false;
  String? _folder; // تصفية حسب المجلد
  String _query = '';

  // الشاشة العريضة (الكمبيوتر): الملف يُفتح بجانب القائمة
  final _pane = GlobalKey<NavigatorState>();
  bool _wide = false;
  String? _current;
  bool _dragging = false;

  // عناصر الجولة التعريفية
  final _kSign = GlobalKey(), _kScan = GlobalKey(), _kMerge = GlobalKey(), _kConvert = GlobalKey();
  final _kOpen = GlobalKey(), _kSettings = GlobalKey();

  Future<void> _startTour() async {
    await showTour(context, [
      TourStep(key: _kSign, icon: Icons.draw, title: 'وقّع أي مستند',
          body: 'اختر ملف PDF وسيفتح التوقيع مباشرة. ارسم توقيعك مرة واحدة واستخدمه دائمًا.'),
      isComputer
          ? TourStep(key: _kScan, icon: Icons.add_photo_alternate, title: 'صور إلى PDF',
              body: 'اختر صور الأوراق (من الموبايل أو الماسح الضوئي) فتتحول لملف PDF واضح بالألوان.')
          : TourStep(key: _kScan, icon: Icons.document_scanner, title: 'امسح ورقة بالكاميرا',
              body: 'صوّر أي ورقة فتتحول لملف PDF واضح بالألوان، وراجع الصفحات قبل الحفظ.'),
      TourStep(key: _kMerge, icon: Icons.merge_type, title: 'ادمج عدة ملفات',
          body: 'اجمع أكثر من ملف PDF في ملف واحد، ورتّبها بالسحب.'),
      TourStep(key: _kConvert, icon: Icons.transform, title: 'حوّل الملفات',
          body: 'إلى PDF من الصور ووورد وإكسل وباوربوينت، ومن PDF إلى Word أو Markdown أو LaTeX.'),
      TourStep(key: _kOpen, icon: Icons.folder_open, radius: 22, title: 'افتح أي ملف',
          body: isComputer
              ? 'PDF أو وورد أو إكسل أو باوربوينت. أو اسحب الملف من أي مجلد وأفلته في النافذة. اختصار: Ctrl+O.'
              : 'PDF أو وورد أو إكسل أو باوربوينت. ومن واتساب مباشرة: اضغط على الملف، ثم «فتح باستخدام»، ثم «قارئ الملفات».'),
      TourStep(key: _kSettings, icon: Icons.settings, radius: 28, title: 'الإعدادات',
          body: '14 ثيمًا بألوان مختلفة، والوضع الداكن، والتواصل مع المطوّر، وإعادة هذه الجولة.'),
    ]);
    await prefs.markTip('tour_home');
  }

  Future<void> _maybeTour() async {
    if (prefs.tipShown('tour_home') || !mounted) return;
    await Future.delayed(const Duration(milliseconds: 900)); // ننتظر انتهاء حركات الظهور
    if (mounted && !prefs.tipShown('tour_home')) await _startTour();
  }

  Future<void> _openSettings() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
    _maybeTour(); // لو طلب المستخدم إعادة الجولة من الإعدادات
  }

  @override
  void initState() {
    super.initState();
    if (isAndroid) {
      // اختصارات أيقونة التطبيق (ضغطة مطولة على الأيقونة)
      const qa = QuickActions();
      qa.initialize((type) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          switch (type) {
            case 'scan':
              _scan();
            case 'open':
              _pickFile();
            case 'search':
              _searchInside('');
            case 'last':
              final f = prefs.recentFiles.firstOrNull;
              if (f != null) _openPath(f.path, name: f.name);
          }
        });
      }).catchError((_) {});
      qa.setShortcutItems(const [
        ShortcutItem(type: 'scan', localizedTitle: 'امسح ورقة', icon: 'ic_sc_scan'),
        ShortcutItem(type: 'last', localizedTitle: 'آخر ملف', icon: 'ic_sc_recent'),
        ShortcutItem(type: 'search', localizedTitle: 'ابحث في الملفات', icon: 'ic_sc_search'),
        ShortcutItem(type: 'open', localizedTitle: 'افتح ملف', icon: 'ic_sc_open'),
      ]).catchError((_) {});
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onNewFile' && call.arguments is String) {
          _openExternal(call.arguments as String);
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!isWeb) UpdateService.silentCheck(ScaffoldMessenger.of(context));
      _maybeTour();
      if (isAndroid) {
        try {
          final path = await _channel.invokeMethod<String>('getInitialFile');
          if (path != null) _openExternal(path);
        } catch (_) {}
      }
      // ضغطة على إشعار تذكير بملف
      Reminders.openRequest.addListener(_openFromReminder);
      _openFromReminder();
      // على الكمبيوتر: ملف فُتح بالضغط المزدوج أو «فتح باستخدام»
      final arg = launchFile;
      launchFile = null;
      if (arg != null && Fs.exists(arg)) _openExternal(arg);
    });
  }

  final _progress = ValueNotifier<String>('');

  Future<void> _runTool(
    Future<(String, String)?> Function() job,
    String waitText,
  ) async {
    _progress.value = waitText;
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
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: _progress,
                  builder: (_, v, _) => Text(v),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    try {
      final r = await job();
      nav.pop();
      if (r == null || !mounted) return;
      final (path, name) = r;
      await prefs.touchRecent(path, name, 1);
      if (mounted) await showDoneSheet(context, path: path, name: name, title: 'تم إنشاء ملف PDF');
    } on PdfToolException catch (e) {
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// الماسح الضوئي: مجاني للجميع
  Future<void> _scan() async {
    if (isComputer) return _scanFromImages();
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
      await _review(r, allowCamera: false);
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
    await _review([x.path], allowCamera: true);
  }

  /// على الكمبيوتر: صور الأوراق (من الموبايل أو الماسح) ← مراجعة وألوان ← PDF
  Future<void> _scanFromImages() async {
    final picked = await FilePicker.pickFiles(type: FileType.image, dialogTitle: 'اختر صور الأوراق');
    if (picked.isEmpty || !mounted) return;
    final paths = [for (final f in picked) await LocalLibrary.tempImage(f)];
    if (mounted) await _review(paths, allowCamera: false);
  }

  /// شاشة مراجعة الصفحات (تدوير/حذف) ثم فتح الملف الناتج
  Future<void> _review(List<String> images,
      {required bool allowCamera}) async {
    final r = await Navigator.of(context).push<(String, String)>(
      MaterialPageRoute(
        builder: (_) => ScanReviewScreen(
            images: images, allowCamera: allowCamera),
      ),
    );
    if (r == null || !mounted) return;
    final (path, name) = r;
    await showDoneSheet(context, path: path, name: name, title: 'تم حفظ المسح الضوئي');
  }


  /// صور من المعرض ← PDF: مجاني للجميع
  Future<void> _images() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    final paths = [for (final f in picked) await LocalLibrary.tempImage(f)];
    if (paths.isEmpty || !mounted) return;
    await _runTool(
      () => PdfTools.imagesToPdf(paths, onProgress: (d, t) {
        _progress.value = 'جارٍ التحويل... ${(d * 100 / t).round()}% ($d من $t)';
      }),
      'جارٍ تحويل ${paths.length} ${paths.length == 1 ? 'صورة' : 'صور'} إلى PDF...',
    );
  }

  /// دمج الملفات: ضمن النسخة الكاملة
  Future<void> _merge() async {
    final r = await Navigator.of(context)
        .push<(String, String)>(MaterialPageRoute(builder: (_) => const MergeScreen()));
    if (r == null || !mounted) return;
    await showDoneSheet(context, path: r.$1, name: r.$2, title: 'تم دمج الملفات');
  }

  /// مهمة «وقّع مستندًا»: اختيار ملف PDF ثم فتح التوقيع مباشرة
  Future<void> _signTask() async {
    final res = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
    if (res == null || !mounted) return;
    final (saved, name) = await LocalLibrary.importPicked(res);
    if (!mounted) return;
    final r = await Navigator.of(context).push<(String, String)>(MaterialPageRoute(
      builder: (_) => EditorScreen(path: saved, name: name, startWithSignature: true),
    ));
    if (r == null || !mounted) return;
    await showDoneSheet(context, path: r.$1, name: r.$2, title: 'تم حفظ الملف الموقّع');
  }

  /// مهمة «حوّل إلى PDF»: من الصور أو من وورد/إكسل/باوربوينت
  Future<void> _convertTask() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('حوّل الملفات', style: Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height: 8),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.photo_library)),
            title: Text(isComputer ? 'صور من الكمبيوتر' : 'صور من المعرض'),
            subtitle: const Text('كل صورة تصبح صفحة'),
            onTap: () => Navigator.pop(ctx, 0),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.description)),
            title: const Text('ملف وورد أو إكسل أو باوربوينت'),
            subtitle: const Text('يُحفظ كـ PDF بنفس الشكل'),
            onTap: () => Navigator.pop(ctx, 1),
          ),
          const Divider(indent: 16, endIndent: 16),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.transform)),
            title: const Text('من PDF إلى Word أو Markdown أو LaTeX'),
            subtitle: const Text('للتعديل في وورد أو للمواقع والأبحاث'),
            onTap: () => Navigator.pop(ctx, 2),
          ),
          const SizedBox(height: 12),
        ]),
      ),
    );
    if (choice == 0) return _images();
    if (choice == 2) return _fromPdf();
    if (choice != 1 || !mounted) return;
    final res = await FilePicker.pickFile(
        type: FileType.custom, allowedExtensions: ['docx', 'xlsx', 'pptx', 'docm', 'xlsm', 'pptm']);
    if (res == null || !mounted) return;
    final (saved, name) = await LocalLibrary.importPicked(res);
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OfficeViewerScreen(path: saved, name: name, autoExport: true),
    ));
  }

  void _searchInside(String q) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => SearchScreen(initial: q.trim())));

  /// تحويل ملف PDF إلى Word وغيره
  Future<void> _fromPdf() async {
    final res = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
    if (res == null || !mounted) return;
    final (saved, name) = await LocalLibrary.importPicked(res);
    if (!mounted) return;
    final r = await Navigator.of(context)
        .push<(String, String)>(MaterialPageRoute(builder: (_) => ConvertScreen(path: saved, name: name)));
    if (r != null && mounted) _openPath(r.$1, name: r.$2);
  }

  /// إزالة من القائمة مع إمكانية التراجع
  /// حذف الملف من التطبيق بعد التأكيد بـ «موافق»
  Future<void> _removeRecent(RecentFile f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline, color: Color(0xFFD32F2F), size: 36),
        title: const Text('حذف الملف؟'),
        content: Text(
          'سيُحذف «${f.name}» من التطبيق نهائيًا.\n'
          'النسخة الأصلية على جهازك أو في واتساب لا تتأثر.',
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('موافق'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await LocalLibrary.remove(f.path);
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 2),
      content: Text('تم حذف «${f.name}»'),
    ));
  }

  Future<void> _pickFile() async {
    final res = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: DocKind.pickerExtensions,
    );
    if (res == null) return;
    // ننسخ الملف إلى مجلد التطبيق حتى يبقى متاحًا في "الملفات الأخيرة"
    final (saved, name) = await LocalLibrary.importPicked(res);
    if (mounted) _openPath(saved, name: name);
  }

  Future<void> _openExternal(String path) async {
    final name = baseName(path);
    final saved = await LocalLibrary.import(path, name);
    if (mounted) _openPath(saved, name: name);
  }

  void _openFromReminder() {
    final p = Reminders.openRequest.value;
    if (p == null || !mounted) return;
    Reminders.openRequest.value = null;
    final f = prefs.recentFiles.where((r) => r.path == p).firstOrNull;
    _openPath(p, name: f?.name);
  }

  @override
  void dispose() {
    Reminders.openRequest.removeListener(_openFromReminder);
    super.dispose();
  }

  /// ملفات مسحوبة إلى النافذة
  Future<void> _onDrop(DropDoneDetails d) async {
    setState(() => _dragging = false);
    for (final f in d.files.take(1)) {
      final p = f.path;
      final saved = p.isNotEmpty && !isWeb
          ? await LocalLibrary.import(p, f.name)
          : await LocalLibrary.importBytes(await f.readAsBytes(), f.name);
      if (mounted) _openPath(saved, name: f.name);
    }
  }

  void _openPath(String path, {String? name}) {
    if (!Fs.exists(path)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الملف غير موجود، ربما نُقل أو حُذف')),
      );
      prefs.removeRecent(path);
      return;
    }
    final n = name ?? baseName(path);
    final kind = DocKind.of(n);
    if (kind == DocKind.legacy || kind == DocKind.unknown) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(kind == DocKind.legacy
            ? 'هذه صيغة قديمة (.doc / .xls / .ppt) غير مدعومة بعد. احفظها بالصيغة الحديثة ثم افتحها.'
            : 'نوع الملف غير مدعوم'),
      ));
      return;
    }
    final route = MaterialPageRoute<void>(
      builder: (_) => FileActions.screenFor(path, n, key: ValueKey(path)),
    );
    final pane = _pane.currentState;
    if (_wide && pane != null) {
      setState(() => _current = path);
      pane.pushAndRemoveUntil(route, (_) => false);
    } else {
      Navigator.of(context).push(route);
    }
  }

  /// المساحة الرئيسية على الكمبيوتر قبل فتح أي ملف
  Widget _welcome() {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: _pickFile,
          child: Container(
            width: 520,
            padding: const EdgeInsets.all(40),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: scheme.primary.withValues(alpha: .45), width: 2),
              color: scheme.primary.withValues(alpha: _dragging ? .12 : .04),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Float3D(child: Icon(Icons.file_open_outlined, size: 84, color: scheme.primary)),
              const SizedBox(height: 16),
              Text('اسحب أي ملف وأفلته هنا',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('PDF • وورد • إكسل • باوربوينت', style: TextStyle(color: scheme.outline)),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _pickFile,
                icon: const Icon(Icons.folder_open),
                label: const Text('أو اختر ملفًا (Ctrl+O)'),
              ),
              const SizedBox(height: 14),
              Text(isWeb ? 'ملفاتك تبقى داخل متصفحك فقط ولا تُرفع لأي خادم' : 'ملفاتك تبقى على جهازك فقط',
                  style: TextStyle(color: scheme.outline, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'صباح الخير 👋';
    if (h < 18) return 'مساء النور 👋';
    return 'مساء الخير 👋';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final all = prefs.recentFiles;
        final q = _query.trim().toLowerCase();
        final recent = all
            .where((f) => _filter == null || DocKind.of(f.name) == _filter)
            .where((f) => !_starOnly || FileMeta.isStarred(f.path))
            .where((f) => _folder == null || FileMeta.folderOf(f.path) == _folder)
            .where((f) => q.isEmpty || f.name.toLowerCase().contains(q))
            .toList()
          // المفضلة أولًا
          ..sort((a, b) => (FileMeta.isStarred(b.path) ? 1 : 0) - (FileMeta.isStarred(a.path) ? 1 : 0));
        final folders = FileMeta.folders();
        if (_folder != null && !folders.contains(_folder)) _folder = null;
        final wide = MediaQuery.sizeOf(context).width >= 1000;
        if (wide != _wide) {
          _wide = wide;
          FileActions.paneOpener = wide ? (p, n) => _openPath(p, name: n) : null;
        }
        final home = Scaffold(
          appBar: AppBar(
            title: const Text('قارئ الملفات'),
            actions: [
              IconButton(
                tooltip: 'البحث داخل كل الملفات',
                icon: const Icon(Icons.manage_search),
                onPressed: () => _searchInside(''),
              ),
              IconButton(
                key: _kSettings,
                tooltip: 'الإعدادات',
                icon: const Icon(Icons.settings_outlined),
                onPressed: _openSettings,
              ),
            ],
          ),
          floatingActionButton: wide ? null : FloatingActionButton.extended(
            key: _kOpen,
            onPressed: _pickFile,
            icon: const Icon(Icons.folder_open),
            label: const Text('فتح ملف'),
          ),
          body: _layout(wide, ListView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, wide ? 24 : 96),
            children: [
              if (wide) ...[
                const SizedBox(height: 4),
                FilledButton.icon(
                  key: _kOpen,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _pickFile,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('فتح ملف (Ctrl+O)'),
                ),
                const SizedBox(height: 14),
              ],
              FadeSlideIn(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_greeting,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    Text('ماذا تريد أن تفعل اليوم؟',
                        style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    Row(children: [
                      Icon(Icons.verified, size: 16, color: Colors.green.shade600),
                      const SizedBox(width: 4),
                      Text('مجاني بالكامل • بلا إعلانات',
                          style: TextStyle(
                              fontSize: 12,
                              color: Colors.green.shade700,
                              fontWeight: FontWeight.w700)),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _TaskGrid(
                keys: [_kSign, _kScan, _kMerge, _kConvert],
                onSign: _signTask,
                onScan: _scan,
                onMerge: _merge,
                onConvert: _convertTask,
              ),
              const SizedBox(height: 18),
              FadeSlideIn(
                index: 5,
                child: Row(children: [
                  Expanded(
                    child: Text('الملفات الأخيرة',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  if (all.isNotEmpty)
                    Text('${all.length} ${all.length == 1 ? 'ملف' : 'ملفات'}',
                        style: TextStyle(color: scheme.outline, fontSize: 12)),
                ]),
              ),
              if (all.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'ابحث في أسماء ملفاتك...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'ابحث داخل محتوى الملفات',
                      icon: const Icon(Icons.manage_search),
                      onPressed: () => _searchInside(_query),
                    ),
                    filled: true,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 42 * scale,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final k in [null, DocKind.pdf, DocKind.docx, DocKind.xlsx, DocKind.pptx])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(k == null ? 'الكل' : k.label),
                            selected: _filter == k && !_starOnly && _folder == null,
                            selectedColor: (k?.color ?? scheme.primary).withValues(alpha: .18),
                            avatar: k == null ? null : Icon(k.icon, size: 16, color: k.color),
                            onSelected: (_) => setState(() {
                              _filter = k;
                              _starOnly = false;
                              _folder = null;
                            }),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ChoiceChip(
                          avatar: const Icon(Icons.star_rounded, size: 18, color: Color(0xFFFFA000)),
                          label: const Text('المفضلة'),
                          selected: _starOnly,
                          onSelected: (_) => setState(() {
                            _starOnly = !_starOnly;
                            _folder = null;
                            _filter = null;
                          }),
                        ),
                      ),
                      for (final f in folders)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            avatar: const Icon(Icons.folder_rounded, size: 18, color: Color(0xFF8D6E63)),
                            label: Text(f),
                            selected: _folder == f,
                            onSelected: (_) => setState(() {
                              _folder = _folder == f ? null : f;
                              _starOnly = false;
                              _filter = null;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
              ],
              if (_query.trim().length >= 2)
                Card(
                  color: scheme.primaryContainer.withValues(alpha: .5),
                  child: ListTile(
                    leading: const Icon(Icons.manage_search),
                    title: Text('ابحث عن «${_query.trim()}» داخل محتوى الملفات'),
                    subtitle: const Text('داخل PDF ووورد وإكسل وباوربوينت'),
                    onTap: () => _searchInside(_query),
                  ),
                ),
              if (all.isNotEmpty && recent.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Text('لا توجد ملفات تطابق البحث',
                      textAlign: TextAlign.center, style: TextStyle(color: scheme.outline)),
                ),
              if (all.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Column(children: [
                    Float3D(
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          gradient: LinearGradient(colors: [
                            scheme.primary,
                            appThemes[prefs.themeIndex.clamp(0, appThemes.length - 1)].accent,
                          ]),
                        ),
                        child: const Icon(Icons.folder_copy, size: 52, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('لا توجد ملفات بعد',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('افتح PDF أو وورد أو إكسل أو باوربوينت من زر «فتح ملف»',
                        textAlign: TextAlign.center, style: TextStyle(color: scheme.outline)),
                  ]),
                ),
              for (final (i, f) in recent.indexed)
                FadeSlideIn(
                  key: ValueKey(f.path),
                  index: 6 + i,
                  child: _RecentTile(
                    file: f,
                    selected: wide && f.path == _current,
                    onOpen: _openPath,
                    onRemove: () => _removeRecent(f),
                  ),
                ),
            ],
          )),
        );
        final withKeys = CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyO, control: true): _pickFile,
          },
          child: Focus(autofocus: true, child: home),
        );
        if (!isComputer) return withKeys;
        return DropTarget(
          onDragEntered: (_) => setState(() => _dragging = true),
          onDragExited: (_) => setState(() => _dragging = false),
          onDragDone: _onDrop,
          child: Stack(children: [
            withKeys,
            if (_dragging && !wide)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: scheme.primary.withValues(alpha: .15),
                    alignment: Alignment.center,
                    child: Text('أفلت الملف لفتحه',
                        style: Theme.of(context).textTheme.headlineMedium),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }

  /// القائمة وحدها (موبايل) أو القائمة + الملف المفتوح بجانبها (كمبيوتر)
  Widget _layout(bool wide, Widget list) {
    if (!wide) return list;
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      SizedBox(width: 380, child: list),
      VerticalDivider(width: 1, color: scheme.outlineVariant),
      Expanded(
        child: ClipRect(
          child: Navigator(
            key: _pane,
            onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => _welcome()),
          ),
        ),
      ),
    ]);
  }
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'الآن';
  if (d.inHours < 1) return 'منذ ${d.inMinutes} د';
  if (d.inDays < 1) return 'اليوم ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (d.inDays == 1) return 'أمس';
  if (d.inDays == 2) return 'منذ يومين';
  if (d.inDays < 7) return 'منذ ${d.inDays} أيام';
  return '${t.year}/${t.month}/${t.day}';
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({required this.file, required this.onOpen, required this.onRemove, this.selected = false});
  final RecentFile file;
  final bool selected;
  final void Function(String path, {String? name}) onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final kind = DocKind.of(file.name);
    return Tilt3D(
      maxAngle: 0.06,
      onTap: () => onOpen(file.path, name: file.name),
      child: Card(
        color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
        child: ListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 4),
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: kind.color, borderRadius: BorderRadius.circular(12)),
            alignment: Alignment.center,
            child: Text(DocKind.badgeOf(file.name),
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: DocKind.badgeOf(file.name).length > 1 ? 11 : 16)),
          ),
          title: Row(children: [
            if (FileMeta.isStarred(file.path))
              const Padding(
                padding: EdgeInsetsDirectional.only(end: 4),
                child: Icon(Icons.star_rounded, size: 18, color: Color(0xFFFFA000)),
              ),
            Expanded(
              child: Text(file.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ]),
          subtitle: Text(kind == DocKind.pdf
              ? '${kind.label} • ${_ago(file.openedAt)} • صفحة ${file.lastPage}'
              : '${kind.label} • ${_ago(file.openedAt)}'),
          trailing: PopupMenuButton<String>(
            tooltip: 'خيارات الملف',
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              switch (v) {
                case 'open':
                  onOpen(file.path, name: file.name);
                case 'whatsapp':
                  FileActions.whatsapp(context, file.path, file.name);
                case 'share':
                  FileActions.share(file.path, file.name);
                case 'save':
                  FileActions.saveCopy(context, file.path, file.name);
                case 'remind':
                  showReminderSheet(context, file.path, file.name);
                case 'star':
                  FileMeta.toggleStar(file.path);
                case 'folder':
                  pickFolder(context, file.path);
                case 'rename':
                  FileActions.rename(context, file.path, file.name);
                case 'info':
                  FileActions.info(context, file.path, file.name);
                case 'remove':
                  onRemove();
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'open', child: ListTile(leading: Icon(Icons.folder_open), title: Text('فتح'))),
              PopupMenuItem(
                value: 'star',
                child: ListTile(
                  leading: Icon(FileMeta.isStarred(file.path) ? Icons.star_outline_rounded : Icons.star_rounded,
                      color: const Color(0xFFFFA000)),
                  title: Text(FileMeta.isStarred(file.path) ? 'إزالة من المفضلة' : 'إضافة للمفضلة'),
                ),
              ),
              PopupMenuItem(
                value: 'folder',
                child: ListTile(
                  leading: const Icon(Icons.drive_file_move_outline),
                  title: Text(FileMeta.folderOf(file.path) == null ? 'نقل إلى مجلد' : 'المجلد: ${FileMeta.folderOf(file.path)}'),
                ),
              ),
              if (isComputer)
                PopupMenuItem(value: 'save', child: ListTile(leading: Icon(isWeb ? Icons.download : Icons.save_alt), title: Text(FileActions.saveLabel)))
              else ...const [
                PopupMenuItem(value: 'whatsapp', child: ListTile(leading: Icon(Icons.chat, color: Color(0xFF25D366)), title: Text('إرسال واتساب'))),
                PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.share), title: Text('مشاركة'))),
              ],
              if (Reminders.supported)
                const PopupMenuItem(value: 'remind', child: ListTile(leading: Icon(Icons.alarm_add), title: Text('ذكّرني بالملف'))),
              const PopupMenuItem(value: 'rename', child: ListTile(leading: Icon(Icons.edit), title: Text('إعادة تسمية'))),
              const PopupMenuItem(value: 'info', child: ListTile(leading: Icon(Icons.info_outline), title: Text('معلومات الملف'))),
              const PopupMenuItem(value: 'remove', child: ListTile(leading: Icon(Icons.delete_outline, color: Color(0xFFD32F2F)), title: Text('حذف', style: TextStyle(color: Color(0xFFD32F2F))))),
            ],
          ),
        ),
      ),
    );
  }
}

/// اختيار مجلد للملف: مجلد موجود، أو مجلد جديد، أو بدون مجلد
Future<void> pickFolder(BuildContext context, String path) async {
  final current = FileMeta.folderOf(path);
  final c = TextEditingController();
  final r = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('نقل إلى مجلد', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final f in FileMeta.folders())
            ListTile(
              leading: const Icon(Icons.folder_rounded, color: Color(0xFF8D6E63)),
              title: Text(f),
              trailing: f == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, f),
            ),
          if (current != null)
            ListTile(
              leading: const Icon(Icons.folder_off_outlined),
              title: const Text('بدون مجلد'),
              onTap: () => Navigator.pop(ctx, ''),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: c,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.create_new_folder_outlined),
              hintText: 'مجلد جديد (مثال: عقود، رواتب، شخصي)',
              filled: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim().isEmpty ? null : v.trim()),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim().isEmpty ? null : c.text.trim()),
            child: const Text('إنشاء ونقل'),
          ),
        ]),
      ),
    ),
  );
  if (r == null) return;
  await FileMeta.setFolder(path, r.isEmpty ? null : r);
}

/// بطاقات المهام: «ماذا تريد أن تفعل؟»
class _TaskGrid extends StatelessWidget {
  const _TaskGrid({
    required this.keys,
    required this.onSign,
    required this.onScan,
    required this.onMerge,
    required this.onConvert,
  });
  final VoidCallback onSign, onScan, onMerge, onConvert;
  final List<GlobalKey> keys;

  @override
  Widget build(BuildContext context) {
    Widget card(int i, IconData icon, String title, String sub, List<Color> colors, VoidCallback onTap) =>
        FadeSlideIn(
          index: i,
          child: Tilt3D(
            onTap: onTap,
            child: Container(
              key: keys[i - 1],
              constraints: const BoxConstraints(minHeight: 100),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                    begin: Alignment.topRight, end: Alignment.bottomLeft, colors: colors),
                boxShadow: [
                  BoxShadow(color: colors.first.withValues(alpha: .3), blurRadius: 14, offset: const Offset(0, 6)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: Colors.white, size: 28),
                  const SizedBox(height: 8),
                  Text(title,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ],
              ),
            ),
          ),
        );
    return Column(children: [
      Row(children: [
        Expanded(child: card(1, Icons.draw, 'وقّع مستندًا', 'اختر الملف ثم وقّع', const [Color(0xFF1565C0), Color(0xFF42A5F5)], onSign)),
        const SizedBox(width: 10),
        Expanded(child: isComputer
            ? card(2, Icons.add_photo_alternate, 'صور إلى PDF', 'صور الأوراق بالألوان', const [Color(0xFF2E7D32), Color(0xFF66BB6A)], onScan)
            : card(2, Icons.document_scanner, 'امسح ورقة', 'بالكاميرا إلى PDF', const [Color(0xFF2E7D32), Color(0xFF66BB6A)], onScan)),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: card(3, Icons.merge_type, 'ادمج ملفات', 'عدة ملفات في واحد', const [Color(0xFF6A1B9A), Color(0xFFAB47BC)], onMerge)),
        const SizedBox(width: 10),
        Expanded(child: card(4, Icons.transform, 'حوّل الملفات', 'إلى PDF أو إلى Word', const [Color(0xFFD24726), Color(0xFFFF8A65)], onConvert)),
      ]),
    ]);
  }
}
