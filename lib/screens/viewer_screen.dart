import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'package:share_plus/share_plus.dart';

import '../editor/editor_screen.dart';
import 'pages_screen.dart';
import '../main.dart';
import 'pro_screen.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key, required this.path, required this.name});
  final String path;
  final String name;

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
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    prefs.touchRecent(widget.path, widget.name, prefs.lastPageOf(widget.path));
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

  Future<void> _share() async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(widget.path, mimeType: 'application/pdf')],
        fileNameOverrides: [widget.name],
      ),
    );
  }

  Future<void> _openPages() async {
    if (!requirePro(context)) return;
    final result = await Navigator.of(context).push<(String, String)>(
      MaterialPageRoute(
        builder: (_) => PagesScreen(path: widget.path, name: widget.name),
      ),
    );
    if (result == null || !mounted) return;
    final (path, name) = result;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ViewerScreen(path: path, name: name),
      ),
    );
    messenger.showSnackBar(SnackBar(content: Text('تم حفظ «$name»')));
  }

  Future<void> _openEditor() async {
    if (!requirePro(context)) return;
    final result = await Navigator.of(context).push<(String, String)>(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          path: widget.path,
          name: widget.name,
          initialPage: _page - 1,
        ),
      ),
    );
    if (result == null || !mounted) return;
    final (path, name) = result;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ViewerScreen(path: path, name: name),
      ),
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text('تم حفظ «$name»'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'مشاركة',
          onPressed: () => SharePlus.instance.share(
            ShareParams(
              files: [XFile(path, mimeType: 'application/pdf')],
              fileNameOverrides: [name],
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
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
      actions: [
        IconButton(
          tooltip: 'تعديل وتوقيع',
          icon: const Icon(Icons.draw),
          onPressed: _openEditor,
        ),
        IconButton(
          tooltip: 'بحث',
          icon: const Icon(Icons.search),
          onPressed: () {
            if (requirePro(context)) setState(() => _searching = true);
          },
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
          onSelected: (v) {
            if (v == 'goto') _goToPageDialog();
            if (v == 'marks') _showBookmarks();
            if (v == 'share') _share();
            if (v == 'pages') _openPages();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'share', child: Text('مشاركة الملف')),
            PopupMenuItem(
              value: 'pages',
              child: Text('إدارة الصفحات (حذف، تدوير، ترتيب)'),
            ),
            PopupMenuItem(value: 'goto', child: Text('الانتقال إلى صفحة')),
            PopupMenuItem(value: 'marks', child: Text('العلامات المرجعية')),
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
        final viewer = PdfViewer.file(
          widget.path,
          controller: _controller,
          params: PdfViewerParams(
            backgroundColor: Colors.grey.shade300,
            pagePaintCallbacks: [_searcher.pageTextMatchPaintCallback],
            onViewerReady: (document, controller) {
              setState(() => _pageCount = document.pages.length);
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

        return Scaffold(
          appBar: _buildAppBar(),
          body: Stack(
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
          ),
        );
      },
    );
  }
}
