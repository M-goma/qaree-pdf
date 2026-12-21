import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

import '../platform/env.dart';
import '../platform/pdf_source.dart';
import '../services/file_notes.dart';
import '../services/local_library.dart';
import '../services/pdf_tools.dart';
import '../services/reminders.dart';
import 'compare_screen.dart';
import 'convert_screen.dart';
import 'file_tools.dart';
import 'read_aloud.dart';
import 'reading_mode_screen.dart';
import 'stamp_screen.dart';

import '../ui/file_actions.dart';
import '../ui/tour.dart';

import '../editor/editor_screen.dart';
import 'pages_screen.dart';
import '../main.dart';
import 'pro_screen.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({
    super.key,
    required this.path,
    required this.name,
    this.doneTitle,
    this.searchFor,
    this.startPage,
  });
  final String path;
  final String name;

  /// لو موجود: تظهر شاشة النجاح فور فتح الملف (بعد التوقيع أو تعديل الصفحات)
  final String? doneTitle;

  /// من «البحث في كل الملفات»: يفتح على الصفحة ويُظهر الكلمة
  final String? searchFor;
  final int? startPage;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  final _controller = PdfViewerController();
  late final PdfTextSearcher _searcher = PdfTextSearcher(_controller)
    ..addListener(_onSearchUpdate);
  final _searchField = TextEditingController();

  int _page = 1;
  int _pageCount = 0;
  late final PdfDocumentRef _ref = pdfRef(
    widget.path,
    askPassword: _askPassword,
  );
  PdfDocument? _doc; // للصفحات المصغّرة على الشاشة العريضة
  bool _protected = false; // الملف محمي بكلمة سر
  late List<FileNote> _notes = FileNotes.of(widget.path);
  bool _addingNote = false;
  ReadAloud? _reader;

  // ---------- ملف محمي بكلمة سر ----------
  int _pwTries = 0;
  Future<String?> _askPassword() async {
    if (!mounted) return null;
    _protected = true;
    final c = TextEditingController();
    final wrong = _pwTries++ > 0;
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.lock_outline, size: 36),
        title: const Text('الملف محمي بكلمة سر'),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            hintText: 'اكتب كلمة السر',
            errorText: wrong ? 'كلمة السر غير صحيحة، حاول مرة أخرى' : null,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: const Text('فتح'),
          ),
        ],
      ),
    );
  }

  // ---------- الملاحظات ----------
  void _reloadNotes() => setState(() => _notes = FileNotes.of(widget.path));

  Future<void> _openNotes() async {
    final r = await showNotesSheet(context, widget.path);
    if (!mounted) return;
    if (r == 'add') {
      setState(() => _addingNote = true);
    } else if (r is FileNote) {
      await _controller.goToPage(pageNumber: r.page);
      if (mounted) _editNote(r);
    }
  }

  Future<void> _placeNote(int page, double x, double y) async {
    setState(() => _addingNote = false);
    final r = await editNoteDialog(context);
    if (r == null || r.$1.isEmpty) return;
    await FileNotes.put(
      widget.path,
      FileNote(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        page: page,
        x: x,
        y: y,
        text: r.$1,
        color: r.$2,
      ),
    );
    _reloadNotes();
  }

  Future<void> _editNote(FileNote n) async {
    final r = await editNoteDialog(context, note: n);
    if (r == null) return;
    if (r.$1.isEmpty) {
      await FileNotes.remove(widget.path, n.id);
    } else {
      n
        ..text = r.$1
        ..color = r.$2;
      await FileNotes.put(widget.path, n);
    }
    _reloadNotes();
  }

  bool _onTap(
    BuildContext context,
    PdfViewerController c,
    PdfViewerGeneralTapHandlerDetails d,
  ) {
    if (!_addingNote || d.type != PdfViewerGeneralTapType.tap) return false;
    final hit = c.getPdfPageHitTestResult(
      d.documentPosition,
      useDocumentLayoutCoordinates: true,
    );
    if (hit == null) return true;
    final pg = hit.page;
    final x = (hit.offset.x / pg.width).clamp(0.02, 0.98);
    final y = (1 - hit.offset.y / pg.height).clamp(0.02, 0.98);
    _placeNote(pg.pageNumber, x.toDouble(), y.toDouble());
    return true;
  }

  List<Widget> _pageOverlays(BuildContext context, Rect rect, PdfPage page) => [
    for (final n in _notes.where((n) => n.page == page.pageNumber))
      Positioned(
        left: n.x * rect.width - 15,
        top: n.y * rect.height - 15,
        child: PdfOverlayInteractionRegion(
          onTap: (_) {
            _editNote(n);
            return true;
          },
          child: IgnorePointer(child: NotePin(note: n)),
        ),
      ),
  ];

  // ---------- أدوات الملف ----------
  Future<void> _readAloud() async {
    final doc = _doc;
    if (doc == null) return;
    final r = _reader ??= ReadAloud(
      document: doc,
      goToPage: (p) => _controller.goToPage(pageNumber: p),
    );
    setState(() {});
    await r.start(_page);
  }

  void _closeReader() {
    _reader?.stop();
    _reader?.dispose();
    setState(() => _reader = null);
  }

  Future<void> _compress() async {
    final r = await Navigator.of(context, rootNavigator: isComputer)
        .push<(String, String)>(
          MaterialPageRoute(
            builder: (_) =>
                CompressScreen(path: widget.path, name: widget.name),
          ),
        );
    if (r == null || !mounted) return;
    FileActions.open(context, r.$1, r.$2);
  }

  Future<void> _convert() async {
    final r = await Navigator.of(context, rootNavigator: isComputer)
        .push<(String, String)>(
          MaterialPageRoute(
            builder: (_) => ConvertScreen(path: widget.path, name: widget.name),
          ),
        );
    if (r == null || !mounted) return;
    FileActions.open(context, r.$1, r.$2);
  }

  Future<void> _stamp() async {
    final r = await Navigator.of(context, rootNavigator: isComputer)
        .push<(String, String)>(
          MaterialPageRoute(
            builder: (_) => StampScreen(path: widget.path, name: widget.name),
          ),
        );
    if (r == null || !mounted) return;
    await showDoneSheet(
      context,
      path: r.$1,
      name: r.$2,
      title: 'تم حفظ النسخة',
    );
  }

  // ---------- الصفحات كصور، إضافة صفحات، قص الهوامش ----------
  Future<void> _toImages() async {
    final doc = _doc;
    if (doc == null) return;
    final all = doc.pages.length > 1
        ? await showDialog<bool>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const Text('حفظ كصور JPG'),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text('الصفحة الحالية فقط ($_page)'),
                ),
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text('كل الصفحات (${doc.pages.length})'),
                ),
              ],
            ),
          )
        : false;
    if (all == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(content: Text('جارٍ تجهيز الصور...')),
    );
    final files = await PdfTools.pagesToImages(
      widget.path,
      widget.name,
      pages: all ? null : [_page],
    );
    messenger.hideCurrentSnackBar();
    if (files.isEmpty || !mounted) return;
    if (isComputer) {
      for (final f in files) {
        if (!mounted) return;
        await FileActions.saveCopy(context, f, baseName(f));
      }
    } else {
      await SharePlus.instance.share(
        ShareParams(files: [for (final f in files) XFile(f)]),
      );
    }
  }

  /// يفتح النسخة الجديدة مكان الملف الحالي
  void _openResult((String, String) r, String title, {int page = 1}) {
    prefs.touchRecent(r.$1, r.$2, page);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ViewerScreen(
          path: r.$1,
          name: r.$2,
          doneTitle: title,
          startPage: page,
        ),
      ),
    );
  }

  Future<void> _runDelete(Set<int> pages) async {
    if (pages.length >= _pageCount) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لا يمكن حذف كل الصفحات. اترك صفحة واحدة على الأقل.'),
        ),
      );
      return;
    }
    try {
      final r = await PdfTools.deletePages(
        widget.path,
        widget.name,
        pages,
        _pageCount,
      );
      if (!mounted) return;
      final first = pages.reduce((a, b) => a < b ? a : b);
      _openResult(
        r,
        pages.length == 1 ? 'تم حذف الصفحة' : 'تم حذف ${pages.length} صفحات',
        page: (first - 1).clamp(1, _pageCount - pages.length),
      );
    } on PdfToolException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  /// «حذف صفحات»: الصفحة الحالية، أو بأرقامها، أو بالصور المصغّرة
  Future<void> _deletePages() async {
    if (!requirePro(context) || _pageCount == 0) return;
    if (_pageCount == 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الملف صفحة واحدة فقط، ولا يمكن حذفها.')),
      );
      return;
    }
    final choice = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _DeletePagesSheet(
        name: widget.name,
        page: _page,
        pageCount: _pageCount,
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'thumbs') {
      final result = await Navigator.of(context, rootNavigator: isComputer)
          .push<(String, String)>(
            MaterialPageRoute(
              builder: (_) => PagesScreen(
                path: widget.path,
                name: widget.name,
                deleteMode: true,
              ),
            ),
          );
      if (result != null && mounted) _openResult(result, 'تم حذف الصفحات');
    } else if (choice is Set<int>) {
      await _runDelete(choice);
    }
  }

  /// قائمة الكليك يمين (أو الضغط المطوّل) على صورة صفحة مصغّرة
  Future<void> _thumbMenu(int page, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        at & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: 'del',
          enabled: _pageCount > 1,
          child: ListTile(
            leading: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text('حذف الصفحة $page'),
          ),
        ),
        const PopupMenuItem(
          value: 'rot',
          child: ListTile(
            leading: Icon(Icons.rotate_right),
            title: Text('تدوير'),
          ),
        ),
        const PopupMenuItem(
          value: 'ext',
          child: ListTile(
            leading: Icon(Icons.call_split),
            title: Text('استخراج في ملف جديد'),
          ),
        ),
      ],
    );
    if (v == null || !mounted || !requirePro(context)) return;
    try {
      if (v == 'del') {
        await _runDelete({page});
      } else if (v == 'rot') {
        _openResult(
          await PdfTools.rotatePage(widget.path, widget.name, page, _pageCount),
          'تم تدوير الصفحة',
          page: page,
        );
      } else if (v == 'ext') {
        final r = await PdfTools.split(widget.path, widget.name, [
          [page],
        ]);
        if (mounted && r.isNotEmpty) {
          await prefs.touchRecent(r.first.$1, r.first.$2, 1);
          if (mounted) {
            await showDoneSheet(
              context,
              path: r.first.$1,
              name: r.first.$2,
              title: 'تم استخراج الصفحة',
            );
          }
        }
      }
    } on PdfToolException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _insertPage() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'إضافة بعد الصفحة $_page',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.note_add_outlined)),
              title: const Text('صفحة فارغة'),
              onTap: () => Navigator.pop(ctx, 0),
            ),
            ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.add_photo_alternate_outlined),
              ),
              title: Text(isComputer ? 'صور من الكمبيوتر' : 'صور من المعرض'),
              subtitle: const Text('كل صورة تصبح صفحة'),
              onTap: () => Navigator.pop(ctx, 1),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    var images = <String>[];
    if (choice == 1) {
      final picked = await FilePicker.pickFiles(type: FileType.image);
      images = [for (final f in picked) await LocalLibrary.tempImage(f)];
      if (images.isEmpty) return;
    }
    try {
      final (path, name) = await PdfTools.insertPages(
        widget.path,
        widget.name,
        _page,
        images: images,
        blank: choice == 0,
      );
      await prefs.touchRecent(path, name, _page + 1);
      if (mounted) {
        await showDoneSheet(
          context,
          path: path,
          name: name,
          title: 'تمت إضافة الصفحات',
        );
      }
    } on PdfToolException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _compare() async {
    final other = await pickOtherPdf(context, widget.path);
    if (other == null || !mounted) return;
    Navigator.of(context, rootNavigator: isComputer).push(
      MaterialPageRoute(
        builder: (_) => CompareScreen(
          oldPath: other.$1,
          oldName: other.$2,
          newPath: widget.path,
          newName: widget.name,
        ),
      ),
    );
  }

  Future<void> _crop() async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 20),
        content: Text('جارٍ قص الهوامش البيضاء...'),
      ),
    );
    try {
      final (path, name) = await PdfTools.cropMargins(widget.path, widget.name);
      await prefs.touchRecent(path, name, 1);
      messenger.hideCurrentSnackBar();
      if (mounted) {
        await showDoneSheet(
          context,
          path: path,
          name: name,
          title: 'تم قص الهوامش',
        );
      }
    } on PdfToolException catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _split() async {
    final doc = _doc;
    if (doc == null) return;
    if (doc.pages.length < 2) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('الملف صفحة واحدة فقط')));
      return;
    }
    final groups = await showSplitDialog(context, doc.pages.length);
    if (groups == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(content: Text('جارٍ تقسيم الملف...')),
    );
    try {
      final files = await PdfTools.split(widget.path, widget.name, groups);
      for (final f in files.reversed) {
        await prefs.touchRecent(f.$1, f.$2, 1);
      }
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'تم إنشاء ${files.length} ${files.length == 1 ? 'ملف' : 'ملفات'} في «الملفات الأخيرة»',
          ),
        ),
      );
    } on PdfToolException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _unlock() async {
    final doc = _doc;
    if (doc == null) return;
    try {
      final (path, name) = await PdfTools.unlockedCopy(
        widget.path,
        widget.name,
        doc.pages.length,
      );
      await prefs.touchRecent(path, name, 1);
      if (mounted) {
        await showDoneSheet(
          context,
          path: path,
          name: name,
          title: 'تم حفظ نسخة بدون كلمة سر',
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذّر حفظ النسخة')));
      }
    }
  }

  bool _searching = false;
  final _kBar = GlobalKey(), _kMenu = GlobalKey();

  /// جولة قصيرة أول مرة يُفتح فيها ملف PDF
  Future<void> _maybeTour() async {
    if (prefs.tipShown('tour_viewer') || widget.doneTitle != null) return;
    await Future.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    await showTour(context, [
      TourStep(
        key: _kBar,
        icon: Icons.handyman,
        radius: 14,
        padding: 2,
        title: 'كل أدوات الملف هنا',
        body: isComputer
            ? 'وقّع، عدّل الكلام، ابحث، رتّب الصفحات، اطبع، أو احفظ نسخة من الملف.'
            : 'وقّع، عدّل الكلام، ابحث، رتّب الصفحات، أو أرسل الملف على واتساب.',
      ),
      TourStep(
        key: _kMenu,
        icon: Icons.more_vert,
        radius: 26,
        title: 'المزيد',
        body: 'الانتقال لصفحة معيّنة، والعلامات المرجعية، والطباعة، ومعلومات الملف.',
      ),
    ]);
    await prefs.markTip('tour_viewer');
  }

  @override
  void initState() {
    super.initState();
    prefs.touchRecent(widget.path, widget.name, prefs.lastPageOf(widget.path));
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeTour());
    final t = widget.doneTitle;
    if (t != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          showDoneSheet(
            context,
            path: widget.path,
            name: widget.name,
            title: t,
            alreadyOpen: true,
          );
        }
      });
    }
  }

  void _onSearchUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _reader?.dispose();
    prefs.touchRecent(widget.path, widget.name, _page);
    _searcher.removeListener(_onSearchUpdate);
    _searcher.dispose();
    _searchField.dispose();
    super.dispose();
  }

  // عكس الألوان للوضع الليلي
  static const _invert = ColorFilter.matrix([
    -1, 0, 0, 0, 255, //
    0, -1, 0, 0, 255, //
    0, 0, -1, 0, 255, //
    0, 0, 0, 1, 0,
  ]);

  Future<void> _goToPageDialog() async {
    final ctrl = TextEditingController();
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الانتقال إلى صفحة'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: 'من 1 إلى $_pageCount'),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)),
            child: const Text('انتقال'),
          ),
        ],
      ),
    );
    if (n != null && n >= 1 && n <= _pageCount) {
      await _controller.goToPage(pageNumber: n);
    }
  }

  void _showBookmarks() {
    if (!requirePro(context)) return;
    final marks = prefs.bookmarksOf(widget.path);
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: marks.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'لا توجد علامات بعد. اضغط أيقونة العلامة لحفظ الصفحة الحالية.',
                  textAlign: TextAlign.center,
                ),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final p in marks)
                    ListTile(
                      leading: const Icon(Icons.bookmark),
                      title: Text('صفحة $p'),
                      onTap: () {
                        Navigator.pop(ctx);
                        _controller.goToPage(pageNumber: p);
                      },
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _share() => showShareSheet(context, widget.path, widget.name);

  Future<void> _openPages() async {
    if (!requirePro(context)) return;
    final result = await Navigator.of(context, rootNavigator: isComputer)
        .push<(String, String)>(
          MaterialPageRoute(
            builder: (_) => PagesScreen(path: widget.path, name: widget.name),
          ),
        );
    if (result == null || !mounted) return;
    final (path, name) = result;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            ViewerScreen(path: path, name: name, doneTitle: 'تم حفظ الصفحات'),
      ),
    );
  }

  Future<void> _openEditor({bool signature = false}) async {
    // على الكمبيوتر: التعديل يأخذ النافذة كلها حتى تكون الصفحة كبيرة وواضحة
    final result = await Navigator.of(context, rootNavigator: isComputer)
        .push<(String, String)>(
          MaterialPageRoute(
            builder: (_) => EditorScreen(
              path: widget.path,
              name: widget.name,
              initialPage: _page - 1,
              startWithSignature: signature,
            ),
          ),
        );
    if (result == null || !mounted) return;
    final (path, name) = result;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ViewerScreen(
          path: path,
          name: name,
          doneTitle: signature ? 'تم حفظ الملف الموقّع' : 'تم حفظ التعديلات',
        ),
      ),
    );
  }

  /// شريط الأدوات أعلى الملف على الشاشات العريضة (الكمبيوتر)
  PreferredSizeWidget _topToolbar() {
    final scheme = Theme.of(context).colorScheme;
    Widget b(
      IconData icon,
      String label,
      VoidCallback onTap, {
      bool primary = false,
    }) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: primary
          ? FilledButton.icon(
              onPressed: onTap,
              icon: Icon(icon, size: 18),
              label: Text(label),
            )
          : FilledButton.tonalIcon(
              onPressed: onTap,
              icon: Icon(icon, size: 18),
              label: Text(label),
            ),
    );
    return PreferredSize(
      preferredSize: const Size.fromHeight(56),
      child: Container(
        key: _kBar,
        height: 56,
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          children: [
            b(
              Icons.draw,
              'توقيع',
              () => _openEditor(signature: true),
              primary: true,
            ),
            b(Icons.edit_note, 'تعديل النص', _openEditor),
            b(
              Icons.sticky_note_2_outlined,
              'ملاحظات${_notes.isEmpty ? '' : ' (${_notes.length})'}',
              _openNotes,
            ),
            b(Icons.record_voice_over_outlined, 'قراءة بصوت', _readAloud),
            b(Icons.transform, 'تحويل إلى Word', _convert),
            b(
              Icons.search,
              'بحث (Ctrl+F)',
              () => setState(() => _searching = true),
            ),
            b(Icons.delete_sweep_outlined, 'حذف صفحات', _deletePages),
            b(Icons.view_carousel, 'الصفحات', _openPages),
            b(
              Icons.print,
              'طباعة (Ctrl+P)',
              () => FileActions.printFile(context, widget.path, widget.name),
            ),
            if (isComputer)
              b(
                isWeb ? Icons.download : Icons.save_alt,
                FileActions.saveLabel,
                () => FileActions.saveCopy(context, widget.path, widget.name),
              )
            else
              b(Icons.share, 'مشاركة', _share),
          ],
        ),
      ),
    );
  }

  /// الصفحات المصغّرة بجانب الملف على الشاشة العريضة
  Widget _thumbs() {
    final doc = _doc;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 132,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: BorderDirectional(
          end: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: doc == null
          ? const SizedBox.shrink()
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 10),
              itemCount: doc.pages.length,
              itemBuilder: (_, i) => GestureDetector(
                onSecondaryTapUp: (d) => _thumbMenu(i + 1, d.globalPosition),
                onLongPressStart: (d) => _thumbMenu(i + 1, d.globalPosition),
                child: InkWell(
                  onTap: () => _controller.goToPage(pageNumber: i + 1),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        Container(
                          height: 128,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(
                              color: _page == i + 1
                                  ? scheme.primary
                                  : scheme.outlineVariant,
                              width: _page == i + 1 ? 2.5 : 1,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: PdfPageView(
                            document: doc,
                            pageNumber: i + 1,
                            maximumDpi: 60,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${i + 1}',
                          style: TextStyle(fontSize: 12, color: scheme.outline),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _bottomBar() {
    final scheme = Theme.of(context).colorScheme;
    Widget item(IconData icon, String label, VoidCallback onTap) => Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: scheme.primary),
              const SizedBox(height: 2),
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
    );
    return Material(
      key: _kBar,
      elevation: 8,
      color: scheme.surface,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            item(Icons.draw, 'توقيع', () => _openEditor(signature: true)),
            item(Icons.edit_note, 'تعديل', _openEditor),
            item(
              Icons.sticky_note_2_outlined,
              _notes.isEmpty ? 'ملاحظات' : 'ملاحظات ${_notes.length}',
              _openNotes,
            ),
            item(Icons.search, 'بحث', () => setState(() => _searching = true)),
            item(Icons.view_carousel, 'الصفحات', _openPages),
            item(Icons.share, 'مشاركة', _share),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar({bool wide = false}) {
    if (_searching) {
      final total = _searcher.matches.length;
      final idx = _searcher.currentIndex;
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () {
            _searcher.resetTextSearch();
            _searchField.clear();
            setState(() => _searching = false);
          },
        ),
        title: TextField(
          controller: _searchField,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'ابحث في الملف...',
            border: InputBorder.none,
          ),
          onSubmitted: (v) =>
              _searcher.startTextSearch(v.trim(), caseInsensitive: true),
        ),
        actions: [
          if (_searcher.isSearching)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          if (total > 0) Center(child: Text('${(idx ?? 0) + 1}/$total')),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_up),
            onPressed: total > 0 ? () => _searcher.goToPrevMatch() : null,
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down),
            onPressed: total > 0 ? () => _searcher.goToNextMatch() : null,
          ),
        ],
      );
    }

    final bookmarked = prefs.bookmarksOf(widget.path).contains(_page);
    return AppBar(
      title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      bottom: wide ? _topToolbar() : null,
      actions: [
        IconButton(
          tooltip: 'وضع القراءة المريح',
          icon: const Icon(Icons.chrome_reader_mode_outlined),
          onPressed: () =>
              Navigator.of(context, rootNavigator: isComputer).push(
                MaterialPageRoute(
                  builder: (_) => ReadingModeScreen(
                    path: widget.path,
                    name: widget.name,
                    startPage: _page,
                  ),
                ),
              ),
        ),
        IconButton(
          tooltip: 'الوضع الليلي',
          icon: Icon(prefs.nightMode ? Icons.light_mode : Icons.dark_mode),
          onPressed: () {
            if (requirePro(context)) prefs.setNightMode(!prefs.nightMode);
          },
        ),
        IconButton(
          tooltip: 'علامة مرجعية',
          icon: Icon(bookmarked ? Icons.bookmark : Icons.bookmark_border),
          onPressed: () {
            if (requirePro(context)) prefs.toggleBookmark(widget.path, _page);
          },
        ),
        PopupMenuButton<String>(
          key: _kMenu,
          onSelected: (v) {
            if (v == 'goto') _goToPageDialog();
            if (v == 'marks') _showBookmarks();
            if (v == 'info') {
              FileActions.info(context, widget.path, widget.name);
            }
            if (v == 'print') {
              FileActions.printFile(context, widget.path, widget.name);
            }
            if (v == 'read') _readAloud();
            if (v == 'remind') {
              showReminderSheet(context, widget.path, widget.name);
            }
            if (v == 'compress') _compress();
            if (v == 'split') _split();
            if (v == 'convert') _convert();
            if (v == 'stamp') _stamp();
            if (v == 'images') _toImages();
            if (v == 'insert') _insertPage();
            if (v == 'delete') _deletePages();
            if (v == 'crop') _crop();
            if (v == 'compare') _compare();
            if (v == 'unlock') _unlock();
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'read',
              child: ListTile(
                leading: Icon(Icons.record_voice_over_outlined),
                title: Text('قراءة بصوت عالٍ'),
              ),
            ),
            if (Reminders.supported)
              const PopupMenuItem(
                value: 'remind',
                child: ListTile(
                  leading: Icon(Icons.alarm_add),
                  title: Text('ذكّرني بهذا الملف'),
                ),
              ),
            const PopupMenuItem(
              value: 'convert',
              child: ListTile(
                leading: Icon(Icons.transform),
                title: Text('تحويل إلى Word أو Markdown أو LaTeX'),
              ),
            ),
            const PopupMenuItem(
              value: 'delete',
              child: ListTile(
                leading: Icon(Icons.delete_sweep_outlined),
                title: Text('حذف صفحات'),
              ),
            ),
            const PopupMenuItem(
              value: 'stamp',
              child: ListTile(
                leading: Icon(Icons.branding_watermark_outlined),
                title: Text('علامة مائية وأرقام صفحات'),
              ),
            ),
            const PopupMenuItem(
              value: 'compress',
              child: ListTile(
                leading: Icon(Icons.compress),
                title: Text('تصغير حجم الملف'),
              ),
            ),
            const PopupMenuItem(
              value: 'compare',
              child: ListTile(
                leading: Icon(Icons.difference_outlined),
                title: Text('مقارنة مع نسخة أخرى'),
              ),
            ),
            const PopupMenuItem(
              value: 'images',
              child: ListTile(
                leading: Icon(Icons.image_outlined),
                title: Text('حفظ الصفحات كصور JPG'),
              ),
            ),
            const PopupMenuItem(
              value: 'insert',
              child: ListTile(
                leading: Icon(Icons.note_add_outlined),
                title: Text('إضافة صفحة فارغة أو صورة'),
              ),
            ),
            const PopupMenuItem(
              value: 'crop',
              child: ListTile(
                leading: Icon(Icons.crop),
                title: Text('قص الهوامش البيضاء'),
              ),
            ),
            const PopupMenuItem(
              value: 'split',
              child: ListTile(
                leading: Icon(Icons.call_split),
                title: Text('تقسيم الملف'),
              ),
            ),
            if (_protected)
              const PopupMenuItem(
                value: 'unlock',
                child: ListTile(
                  leading: Icon(Icons.lock_open),
                  title: Text('حفظ نسخة بدون كلمة سر'),
                ),
              ),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: 'goto',
              child: ListTile(
                leading: Icon(Icons.low_priority),
                title: Text('الانتقال إلى صفحة'),
              ),
            ),
            const PopupMenuItem(
              value: 'marks',
              child: ListTile(
                leading: Icon(Icons.bookmarks),
                title: Text('العلامات المرجعية'),
              ),
            ),
            const PopupMenuItem(
              value: 'print',
              child: ListTile(leading: Icon(Icons.print), title: Text('طباعة')),
            ),
            const PopupMenuItem(
              value: 'info',
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('معلومات الملف'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= 900;
        final viewer = PdfViewer(
          _ref,
          controller: _controller,
          params: PdfViewerParams(
            backgroundColor: Colors.grey.shade300,
            pagePaintCallbacks: [_searcher.pageTextMatchPaintCallback],
            pageOverlaysBuilder: _pageOverlays,
            onGeneralTap: _onTap,
            onViewerReady: (document, controller) {
              setState(() {
                _pageCount = document.pages.length;
                _doc = document;
              });
              final last = widget.startPage ?? prefs.lastPageOf(widget.path);
              if (last > 1 && last <= document.pages.length) {
                controller.goToPage(pageNumber: last);
              }
              final q = widget.searchFor;
              if (q != null && q.trim().isNotEmpty) {
                setState(() => _searching = true);
                _searchField.text = q;
                _searcher.startTextSearch(
                  q.trim(),
                  caseInsensitive: true,
                  goToFirstMatch: false,
                );
              }
            },
            onPageChanged: (p) {
              if (p != null && p != _page) setState(() => _page = p);
            },
            loadingBannerBuilder: (context, bytes, total) =>
                const Center(child: CircularProgressIndicator()),
            errorBannerBuilder: (context, error, stack, ref) => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'تعذّر فتح الملف. قد يكون تالفًا، أو كلمة السر غير صحيحة.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        );

        final page = Stack(
          children: [
            // ملفات PDF تُعرض دائمًا من اليسار لليمين مهما كانت لغة الواجهة
            Directionality(
              textDirection: TextDirection.ltr,
              child: prefs.nightMode
                  ? ColorFiltered(colorFilter: _invert, child: viewer)
                  : viewer,
            ),
            if (_addingNote)
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Material(
                  color: const Color(0xFFFFEB3B),
                  elevation: 6,
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.touch_app, color: Colors.black87),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isComputer
                                ? 'اضغط على المكان الذي تريد وضع الملاحظة فيه'
                                : 'المس المكان الذي تريد وضع الملاحظة فيه',
                            style: const TextStyle(
                              color: Colors.black87,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _addingNote = false),
                          child: const Text(
                            'إلغاء',
                            style: TextStyle(color: Colors.black87),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_reader != null)
              Positioned(
                bottom: 60,
                left: 12,
                right: 12,
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: ReadAloudBar(r: _reader!)),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        tooltip: 'إغلاق',
                        onPressed: _closeReader,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
            if (_pageCount > 0)
              Positioned(
                bottom: 16,
                left: 0,
                right: 0,
                child: Center(
                  child: GestureDetector(
                    onTap: _goToPageDialog,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .65),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '$_page / $_pageCount',
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
                setState(() => _searching = true),
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): () =>
                FileActions.printFile(context, widget.path, widget.name),
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (_searching) {
                _searcher.resetTextSearch();
                _searchField.clear();
                setState(() => _searching = false);
              }
            },
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              appBar: _buildAppBar(wide: wide),
              bottomNavigationBar: _searching || wide ? null : _bottomBar(),
              body: wide
                  ? Row(
                      children: [
                        _thumbs(),
                        Expanded(child: page),
                      ],
                    )
                  : page,
            ),
          ),
        );
      },
    );
  }
}

/// لوحة «حذف صفحات» بثلاث طرق. تُرجع مجموعة أرقام الصفحات، أو `thumbs`
class _DeletePagesSheet extends StatefulWidget {
  const _DeletePagesSheet({
    required this.name,
    required this.page,
    required this.pageCount,
  });
  final String name;
  final int page;
  final int pageCount;

  @override
  State<_DeletePagesSheet> createState() => _DeletePagesSheetState();
}

class _DeletePagesSheetState extends State<_DeletePagesSheet> {
  int _mode = 0; // 0 هذه الصفحة، 1 بأرقامها، 2 بالصور
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Set<int>? get _numbers {
    final g = PdfTools.parseRanges(_field.text, widget.pageCount);
    return g == null ? null : {for (final x in g) ...x};
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nums = _mode == 1 ? _numbers : null;
    final count = switch (_mode) {
      0 => 1,
      1 => nums?.length ?? 0,
      _ => 0,
    };
    final tooMany = count >= widget.pageCount;
    Widget option(
      int m,
      IconData icon,
      String title,
      String sub, [
      Widget? extra,
    ]) {
      final on = _mode == m;
      return Card(
        elevation: 0,
        color: on ? scheme.errorContainer.withValues(alpha: .35) : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: on ? scheme.error : scheme.outlineVariant,
            width: on ? 1.6 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _mode = m),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      icon,
                      color: on ? scheme.error : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            sub,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (on && extra != null) ...[const SizedBox(height: 10), extra],
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'حذف صفحات من «${widget.name}»',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'يُحفظ الناتج نسخة جديدة، والملف الأصلي يبقى كما هو.',
              style: TextStyle(fontSize: 12, color: scheme.outline),
            ),
            const SizedBox(height: 12),
            option(
              0,
              Icons.delete_outline,
              'هذه الصفحة فقط (${widget.page})',
              'الصفحة المفتوحة أمامك الآن',
            ),
            option(
              1,
              Icons.pin_outlined,
              'بأرقامها',
              'مثل: 2، 5-7 (الملف ${widget.pageCount} صفحة)',
              TextField(
                controller: _field,
                autofocus: true,
                keyboardType: TextInputType.text,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  hintText: '2, 5-7',
                  errorText: _field.text.trim().isNotEmpty && nums == null
                      ? 'أرقام غير صحيحة؛ الصفحات من 1 إلى ${widget.pageCount}'
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            option(
              2,
              Icons.photo_library_outlined,
              'اختيار بالصور المصغّرة',
              'تحدد الصفحات بلمسة وتراها قبل الحذف',
            ),
            const SizedBox(height: 6),
            if (tooMany)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'لا يمكن حذف كل الصفحات. اترك صفحة واحدة على الأقل.',
                  style: TextStyle(color: scheme.error, fontSize: 12),
                ),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
                minimumSize: const Size.fromHeight(50),
              ),
              onPressed: _mode == 2
                  ? () => Navigator.pop(context, 'thumbs')
                  : (count == 0 || tooMany)
                  ? null
                  : () => Navigator.pop(
                      context,
                      _mode == 0 ? {widget.page} : nums,
                    ),
              icon: Icon(
                _mode == 2
                    ? Icons.photo_library_outlined
                    : Icons.delete_outline,
              ),
              label: Text(
                _mode == 2
                    ? 'اختر الصفحات'
                    : count <= 1
                    ? 'احذف الصفحة واحفظ نسخة'
                    : 'احذف $count صفحات واحفظ نسخة',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
