import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../main.dart';
import '../services/local_library.dart';
import '../services/pdf_tools.dart';
import '../platform/pdf_source.dart';
import '../platform/env.dart';

class _Item {
  _Item(this.index);
  final int index; // رقم الصفحة الأصلي (من 0)
  int quarter = 0; // عدد مرات التدوير 90°
  bool selected = false;
}

/// إدارة الصفحات: حذف، تدوير، إعادة ترتيب، واستخراج صفحات في ملف جديد
class PagesScreen extends StatefulWidget {
  const PagesScreen({super.key, required this.path, required this.name});
  final String path;
  final String name;

  @override
  State<PagesScreen> createState() => _PagesScreenState();
}

class _PagesScreenState extends State<PagesScreen> {
  PdfDocument? _doc;
  List<_Item> _items = [];
  final Map<int, ui.Image> _thumbs = {};
  final Set<int> _loading = {};
  bool _busy = false;

  bool get _changed {
    if (_doc == null) return false;
    if (_items.length != _doc!.pages.length) return true;
    for (var i = 0; i < _items.length; i++) {
      if (_items[i].index != i || _items[i].quarter % 4 != 0) return true;
    }
    return false;
  }

  int get _selectedCount => _items.where((e) => e.selected).length;

  @override
  void initState() {
    super.initState();
    openPdf(widget.path).then((d) {
      if (!mounted) return d.dispose();
      setState(() {
        _doc = d;
        _items = [for (var i = 0; i < d.pages.length; i++) _Item(i)];
      });
    });
  }

  @override
  void dispose() {
    for (final t in _thumbs.values) {
      t.dispose();
    }
    _doc?.dispose();
    super.dispose();
  }

  Future<void> _thumb(int i) async {
    if (_thumbs.containsKey(i) || _loading.contains(i) || _doc == null) return;
    _loading.add(i);
    final p = _doc!.pages[i];
    final r = await p.render(
      fullWidth: 180,
      fullHeight: 180 * p.height / p.width,
      backgroundColor: 0xFFFFFFFF,
    );
    if (r == null) return;
    final im = await r.createImage();
    r.dispose();
    if (!mounted) return im.dispose();
    setState(() => _thumbs[i] = im);
  }

  Future<void> _save({required bool extractOnly}) async {
    final order = [
      for (final it in _items)
        if (!extractOnly || it.selected) (it.index, it.quarter),
    ];
    final base = widget.name.replaceAll(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    final name = extractOnly
        ? '$base (صفحات مستخرجة).pdf'
        : '$base (معدّل).pdf';
    setState(() => _busy = true);
    try {
      final out = await LocalLibrary.newPath(name);
      await PdfTools.rearrange(widget.path, order, out);
      final finalName = out.split('/').last;
      await prefs.touchRecent(out, finalName, 1);
      if (mounted) Navigator.pop(context, (out, finalName));
    } on PdfToolException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _deleteSelected() {
    if (_selectedCount == _items.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لا يمكن حذف كل الصفحات. اترك صفحة واحدة على الأقل.'),
        ),
      );
      return;
    }
    setState(() => _items.removeWhere((e) => e.selected));
  }

  void _rotateSelected() => setState(() {
    for (final e in _items.where((e) => e.selected)) {
      e.quarter = (e.quarter + 1) % 4;
    }
  });

  @override
  Widget build(BuildContext context) {
    final doc = _doc;
    final sel = _selectedCount;
    return PopScope(
      canPop: !_changed || _busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('الخروج بدون حفظ؟'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('رجوع'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('خروج'),
              ),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          setState(
            () =>
                _items = [for (var i = 0; i < doc!.pages.length; i++) _Item(i)],
          );
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(sel > 0 ? 'محدد: $sel' : 'إدارة الصفحات'),
          actions: [
            if (sel > 0) ...[
              IconButton(
                tooltip: 'تدوير المحدد',
                icon: const Icon(Icons.rotate_right),
                onPressed: _rotateSelected,
              ),
              IconButton(
                tooltip: 'حذف المحدد',
                icon: const Icon(Icons.delete_outline),
                onPressed: _deleteSelected,
              ),
            ],
            IconButton(
              tooltip: sel == _items.length ? 'إلغاء التحديد' : 'تحديد الكل',
              icon: Icon(
                sel == _items.length && sel > 0
                    ? Icons.deselect
                    : Icons.select_all,
              ),
              onPressed: () => setState(() {
                final all = sel != _items.length;
                for (final e in _items) {
                  e.selected = all;
                }
              }),
            ),
          ],
        ),
        body: doc == null || _busy
            ? const Center(child: CircularProgressIndicator())
            : Builder(
                builder: (context) => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        isComputer
                            ? 'اسحب ☰ لتغيير الترتيب • اضغط على الصفحة لتحديدها'
                            : 'اسحب ☰ لتغيير الترتيب • المس الصفحة لتحديدها',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ReorderableListView.builder(
                        padding: const EdgeInsets.all(8),
                        itemCount: _items.length,
                        onReorderItem: (a, b) => setState(
                          () => _items.insert(b, _items.removeAt(a)),
                        ),
                        itemBuilder: (context, i) => _tile(i),
                      ),
                    ),
                    _bottomBar(sel),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _tile(int i) {
    final it = _items[i];
    _thumb(it.index);
    final img = _thumbs[it.index];
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: ValueKey(it),
      color: it.selected ? scheme.primaryContainer : null,
      child: InkWell(
        onTap: () => setState(() => it.selected = !it.selected),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Checkbox(
                value: it.selected,
                onChanged: (v) => setState(() => it.selected = v ?? false),
              ),
              SizedBox(
                width: 64,
                height: 84,
                child: Center(
                  child: RotatedBox(
                    quarterTurns: it.quarter,
                    child: img == null
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.black12),
                            ),
                            child: RawImage(
                              image: img,
                              fit: BoxFit.contain,
                              width: 60,
                              height: 80,
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'صفحة ${i + 1}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (it.index != i || it.quarter != 0)
                      Text(
                        [
                          if (it.index != i) 'كانت ${it.index + 1}',
                          if (it.quarter != 0) 'مدوّرة ${it.quarter * 90} درجة',
                        ].join(' • '),
                        style: TextStyle(fontSize: 12, color: scheme.outline),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تدوير',
                icon: const Icon(Icons.rotate_right),
                onPressed: () =>
                    setState(() => it.quarter = (it.quarter + 1) % 4),
              ),
              ReorderableDragStartListener(
                index: i,
                child: const Icon(Icons.drag_handle),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(int sel) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                onPressed: sel == 0 ? null : () => _save(extractOnly: true),
                icon: const Icon(Icons.call_split),
                label: Text(sel == 0 ? 'استخراج' : 'استخراج ($sel)'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                onPressed: _changed ? () => _save(extractOnly: false) : null,
                icon: const Icon(Icons.save),
                label: const Text('حفظ نسخة'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
