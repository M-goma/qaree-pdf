import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

import '../platform/env.dart';
import '../platform/pdf_source.dart';

import '../ui/file_actions.dart';
import '../ui/tour.dart';

import '../editor/editor_screen.dart';
import 'pages_screen.dart';
import '../main.dart';
import 'pro_screen.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key, required this.path, required this.name, this.doneTitle});
  final String path;
  final String name;
  /// لو موجود: تظهر شاشة النجاح فور فتح الملف (بعد التوقيع أو تعديل الصفحات)
  final String? doneTitle;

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
  late final PdfDocumentRef _ref = pdfRef(widget.path);
  PdfDocument? _doc; // للصفحات المصغّرة على الشاشة العريضة
  bool _searching = false;
  final _kBar = GlobalKey(), _kMenu = GlobalKey();

  /// جولة قصيرة أول مرة يُفتح فيها ملف PDF
  Future<void> _maybeTour() async {
    if (prefs.tipShown('tour_viewer') || widget.doneTitle != null) return;
    await Future.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    await showTour(context, [
      TourStep(key: _kBar, icon: Icons.handyman, radius: 14, padding: 2, title: 'كل أدوات الملف هنا',
          body: isComputer
              ? 'وقّع، عدّل الكلام، ابحث، رتّب الصفحات، اطبع، أو احفظ نسخة من الملف.'
              : 'وقّع، عدّل الكلام، ابحث، رتّب الصفحات، أو أرسل الملف على واتساب.'),
      TourStep(key: _kMenu, icon: Icons.more_vert, radius: 26, title: 'المزيد',
          body: 'الانتقال لصفحة معيّنة، والعلامات المرجعية، والطباعة، ومعلومات الملف.'),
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
          showDoneSheet(context, path: widget.path, name: widget.name, title: t, alreadyOpen: true);
        }
      });
    }
  }

  void _onSearchUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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
    final result = await Navigator.of(context, rootNavigator: isComputer).push<(String, String)>(
      MaterialPageRoute(
        builder: (_) => PagesScreen(path: widget.path, name: widget.name),
      ),
    );
    if (result == null || !mounted) return;
    final (path, name) = result;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ViewerScreen(path: path, name: name, doneTitle: 'تم حفظ الصفحات'),
      ),
    );
  }

  Future<void> _openEditor({bool signature = false}) async {
    // على الكمبيوتر: التعديل يأخذ النافذة كلها حتى تكون الصفحة كبيرة وواضحة
    final result = await Navigator.of(context, rootNavigator: isComputer).push<(String, String)>(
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
            doneTitle: signature ? 'تم حفظ الملف الموقّع' : 'تم حفظ التعديلات'),
      ),
    );
  }

  /// شريط الأدوات أعلى الملف على الشاشات العريضة (الكمبيوتر)
  PreferredSizeWidget _topToolbar() {
    final scheme = Theme.of(context).colorScheme;
    Widget b(IconData icon, String label, VoidCallback onTap, {bool primary = false}) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 6),
          child: primary
              ? FilledButton.icon(onPressed: onTap, icon: Icon(icon, size: 18), label: Text(label))
              : FilledButton.tonalIcon(onPressed: onTap, icon: Icon(icon, size: 18), label: Text(label)),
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
            b(Icons.draw, 'توقيع', () => _openEditor(signature: true), primary: true),
            b(Icons.edit_note, 'تعديل النص', _openEditor),
            b(Icons.search, 'بحث (Ctrl+F)', () => setState(() => _searching = true)),
            b(Icons.view_carousel, 'الصفحات', _openPages),
            b(Icons.print, 'طباعة (Ctrl+P)', () => FileActions.printFile(context, widget.path, widget.name)),
            if (isComputer)
              b(isWeb ? Icons.download : Icons.save_alt, FileActions.saveLabel,
                  () => FileActions.saveCopy(context, widget.path, widget.name))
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
        border: BorderDirectional(end: BorderSide(color: scheme.outlineVariant)),
      ),
      child: doc == null
          ? const SizedBox.shrink()
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 10),
              itemCount: doc.pages.length,
              itemBuilder: (_, i) => InkWell(
                onTap: () => _controller.goToPage(pageNumber: i + 1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Column(children: [
                    Container(
                      height: 128,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(
                          color: _page == i + 1 ? scheme.primary : scheme.outlineVariant,
                          width: _page == i + 1 ? 2.5 : 1,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: PdfPageView(document: doc, pageNumber: i + 1, maximumDpi: 60),
                    ),
                    const SizedBox(height: 4),
                    Text('${i + 1}', style: TextStyle(fontSize: 12, color: scheme.outline)),
                  ]),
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
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: scheme.primary),
                const SizedBox(height: 2),
                Text(label,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        );
    return Material(
      key: _kBar,
      elevation: 8,
      color: scheme.surface,
      child: SafeArea(
        top: false,
        child: Row(children: [
          item(Icons.draw, 'توقيع', () => _openEditor(signature: true)),
          item(Icons.edit_note, 'تعديل', _openEditor),
          item(Icons.search, 'بحث', () => setState(() => _searching = true)),
          item(Icons.view_carousel, 'الصفحات', _openPages),
          item(Icons.share, 'مشاركة', _share),
        ]),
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
            if (v == 'info') FileActions.info(context, widget.path, widget.name);
            if (v == 'print') FileActions.printFile(context, widget.path, widget.name);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'goto', child: ListTile(leading: Icon(Icons.low_priority), title: Text('الانتقال إلى صفحة'))),
            PopupMenuItem(value: 'marks', child: ListTile(leading: Icon(Icons.bookmarks), title: Text('العلامات المرجعية'))),
            PopupMenuItem(value: 'print', child: ListTile(leading: Icon(Icons.print), title: Text('طباعة'))),
            PopupMenuItem(value: 'info', child: ListTile(leading: Icon(Icons.info_outline), title: Text('معلومات الملف'))),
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
            onViewerReady: (document, controller) {
              setState(() {
                _pageCount = document.pages.length;
                _doc = document;
              });
              final last = prefs.lastPageOf(widget.path);
              if (last > 1 && last <= document.pages.length) {
                controller.goToPage(pageNumber: last);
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
                  'تعذّر فتح الملف. قد يكون تالفًا أو محميًا بكلمة مرور.',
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
              body: wide ? Row(children: [_thumbs(), Expanded(child: page)]) : page,
            ),
          ),
        );
      },
    );
  }
}
