import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../main.dart';
import '../services/local_library.dart';
import 'annotations.dart';
import 'page_text.dart';
import 'pdf_exporter.dart';
import 'signature_pad.dart';
import 'signature_store.dart';
import '../platform/pdf_source.dart';
import 'package:file_picker/file_picker.dart';
import '../platform/env.dart';

enum _Tool { move, pen, highlight, eraser, replace, text, redact }

/// خطوة محفوظة: حالة صفحة واحدة قبل التغيير
typedef _Step = ({int page, List<Annot> annots});

/// شاشة التعديل والتوقيع
class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.path,
    required this.name,
    this.initialPage = 0,
    this.startWithSignature = false,
  });
  final String path;
  final String name;
  final int initialPage; // يبدأ من 0
  final bool startWithSignature; // مهمة «وقّع مستندًا»: يفتح قائمة التوقيع فورًا

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  PdfDocument? _doc;
  String? _error;
  late int _page = widget.initialPage;
  bool _wide = false; // كمبيوتر/شاشة عريضة: لوحة أدوات جانبية
  final _focus = FocusNode();
  final Map<int, List<Annot>> _annots = {};
  final Map<int, ui.Image> _pageImages = {};

  _Tool _tool = _Tool.move;
  Color _color = const Color(0xFF0D47A1);
  BoxAnnot? _selected;
  InkAnnot? _drawing;
  Offset _lastFocal = Offset.zero;
  double _lastScale = 1;
  Size _canvas = Size.zero;
  bool _saving = false;
  final List<_Step> _undoStack = [];
  final List<_Step> _redoStack = [];
  bool _erasedThisGesture = false;
  final Map<int, PageTextGeometry> _geom = {};
  final Map<int, PagePixels> _pixels = {};
  Offset? _dragStart;
  Rect? _dragRect; // بإحداثيات الشاشة

  static const _colors = [
    Color(0xFF0D47A1),
    Colors.black,
    Color(0xFFD32F2F),
    Color(0xFF2E7D32),
    Color(0xFFFFEB3B),
  ];

  List<Annot> get _list => _annots.putIfAbsent(_page, () => []);

  /// للاختبارات فقط: عدد كل التعديلات
  @visibleForTesting
  int get debugAnnotCount => _annots.values.fold(0, (a, l) => a + l.length);
  bool get _hasEdits => _annots.values.any((l) => l.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final d = await openPdf(widget.path);
      setState(() {
        _doc = d;
        _page = _page.clamp(0, d.pages.length - 1);
      });
      if (widget.startWithSignature) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _addSignature();
        });
      }
    } catch (e) {
      setState(() => _error = 'تعذّر فتح الملف للتعديل');
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    for (final i in _pageImages.values) {
      i.dispose();
    }
    _doc?.dispose();
    super.dispose();
  }

  Future<void> _ensurePageImage(int index, double width) async {
    if (_pageImages.containsKey(index) || _doc == null) return;
    final p = _doc!.pages[index];
    final w = width * MediaQuery.of(context).devicePixelRatio;
    final r = await p.render(
      fullWidth: w,
      fullHeight: w * p.height / p.width,
      backgroundColor: 0xFFFFFFFF,
    );
    if (r == null) return;
    final im = await r.createImage();
    r.dispose();
    if (!mounted) return im.dispose();
    setState(() => _pageImages[index] = im);
  }

  // ---------- اللمس ----------
  Offset _norm(Offset p) => Offset(p.dx / _canvas.width, p.dy / _canvas.height);

  // ---------- التراجع والإعادة ----------
  List<Annot> _copy(List<Annot> l) => [for (final a in l) a.clone()];

  /// احفظ حالة الصفحة قبل أي تغيير
  void _remember() {
    _undoStack.add((page: _page, annots: _copy(_list)));
    if (_undoStack.length > 60) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _restore(List<_Step> from, List<_Step> to) {
    if (from.isEmpty) return;
    final step = from.removeLast();
    to.add((page: step.page, annots: _copy(_annots[step.page] ?? [])));
    setState(() {
      _page = step.page;
      _annots[step.page] = step.annots;
      _selected = null;
    });
  }

  void _undo() => _restore(_undoStack, _redoStack);
  void _redo() => _restore(_redoStack, _undoStack);

  BoxAnnot? _hit(Offset local) {
    for (final a in _list.reversed) {
      if (a is BoxAnnot && a.rect(_canvas).inflate(12).contains(local)) {
        return a;
      }
    }
    return null;
  }

  /// الممحاة: تحذف أي عنصر تلمسه (خط، نص، توقيع)
  void _eraseAt(Offset local) {
    Annot? target;
    for (final a in _list.reversed) {
      final hit = switch (a) {
        InkAnnot() => a.hitTest(local, _canvas),
        BoxAnnot() => a.rect(_canvas).inflate(8).contains(local),
      };
      if (hit) {
        target = a;
        break;
      }
    }
    if (target == null) return;
    if (!_erasedThisGesture) {
      _remember();
      _erasedThisGesture = true;
    }
    setState(() {
      _list.remove(target);
      if (target == _selected) _selected = null;
    });
  }

  // ---------- استبدال كلام موجود ----------
  Future<PageTextGeometry> _geometry() async {
    final g = _geom[_page];
    if (g != null) return g;
    final ng = await PageTextGeometry.load(_doc!.pages[_page]);
    _geom[_page] = ng;
    return ng;
  }

  Future<PagePixels?> _pagePixels() async {
    final px = _pixels[_page];
    if (px != null) return px;
    final img = _pageImages[_page];
    if (img == null) return null;
    final p = await PagePixels.from(img);
    if (p != null) _pixels[_page] = p;
    return p;
  }

  Future<void> _replaceAt({Offset? tap, Rect? drag}) async {
    final g = await _geometry();
    TextPick? pick;
    if (tap != null) {
      pick = g.wordAt(_norm(tap));
    } else if (drag != null) {
      final nr = Rect.fromPoints(_norm(drag.topLeft), _norm(drag.bottomRight));
      pick =
          g.region(nr) ??
          // ملف ممسوح ضوئيًا (صورة): نستخدم المستطيل الذي رسمته كما هو
          TextPick(nr, '', 1, nr.height * 0.8);
    }
    if (!mounted) return;
    if (pick == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isComputer
              ? 'لم أجد كلامًا هنا. اضغط واسحب بالماوس حول الكلام لتحديده.'
              : 'لم أجد كلامًا هنا. اسحب بإصبعك حول الكلام لتحديده.'),
        ),
      );
      return;
    }
    final px = await _pagePixels();
    final (bg, fg) = px?.sample(pick.rect) ?? (Colors.white, Colors.black);
    final p = _doc!.pages[_page];
    final lineH = pick.rect.height / pick.lines; // نسبة من ارتفاع الصفحة
    final fontPx = lineH * p.height * 0.86;
    final hasArabic = RegExp(r'[\u0600-\u06FF\uFB50-\uFEFF]')
        .hasMatch(pick.text);
    final a = ReplaceAnnot(
      pick.rect.topLeft,
      size: pick.rect.size,
      text: hasArabic ? '' : pick.text.trim(),
      background: bg,
      color: fg,
      fontSize: fontPx / p.width,
      lines: pick.lines,
    );
    setState(() {
      _dragRect = null;
      _selected = null;
    });
    final ok = await _editReplace(a, isNew: true);
    if (ok) {
      _remember();
      setState(() {
        _list.add(a);
        _selected = a;
      });
    }
  }

  /// نافذة كتابة النص الجديد بدل القديم
  Future<bool> _editReplace(ReplaceAnnot a, {bool isNew = false}) async {
    final c = TextEditingController(text: a.text);
    var serif = a.serif;
    var bold = a.bold;
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('استبدال الكلام'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('سيُمسح الكلام المحدد ويُكتب مكانه:'),
              const SizedBox(height: 8),
              TextField(
                controller: c,
                autofocus: true,
                minLines: 1,
                maxLines: math.max(1, a.lines),
                decoration: const InputDecoration(
                  hintText: 'اكتب النص الجديد',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('خط عادي')),
                  ButtonSegment(value: true, label: Text('خط نسخ')),
                ],
                selected: {serif},
                onSelectionChanged: (v) => setD(() => serif = v.first),
              ),
              const SizedBox(height: 4),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: bold,
                onChanged: (v) => setD(() => bold = v ?? false),
                title: const Text('خط عريض (للعناوين)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('مسح فقط'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text),
              child: const Text('تم'),
            ),
          ],
        ),
      ),
    );
    if (r == null) return false;
    if (!isNew) _remember();
    setState(() {
      a.text = r.trim();
      a.serif = serif;
      a.bold = bold;
    });
    return true;
  }

  void _onScaleStart(ScaleStartDetails d) {
    _lastFocal = d.localFocalPoint;
    _lastScale = 1;
    if (_tool == _Tool.text) return;
    if (_tool == _Tool.replace || _tool == _Tool.redact) {
      _dragStart = d.localFocalPoint;
      return;
    }
    if (_tool == _Tool.eraser) {
      _erasedThisGesture = false;
      _eraseAt(d.localFocalPoint);
      return;
    }
    if (_tool == _Tool.move) {
      setState(() => _selected = _hit(d.localFocalPoint) ?? _selected);
      if (_selected != null) _remember();
      return;
    }
    if (d.pointerCount > 1) return;
    _remember();
    final ink = InkAnnot(
      color: _color,
      width: _tool == _Tool.highlight ? 0.025 : 0.004,
      highlight: _tool == _Tool.highlight,
    )..points.add(_norm(d.localFocalPoint));
    setState(() {
      _drawing = ink;
      _list.add(ink);
    });
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (_tool == _Tool.text) return;
    if (_tool == _Tool.replace || _tool == _Tool.redact) {
      final st = _dragStart;
      if (st != null) {
        setState(() => _dragRect = Rect.fromPoints(st, d.localFocalPoint));
      }
      return;
    }
    if (_tool == _Tool.eraser) {
      _eraseAt(d.localFocalPoint);
      return;
    }
    if (_tool == _Tool.move) {
      final s = _selected;
      if (s == null) return;
      final delta = d.localFocalPoint - _lastFocal;
      _lastFocal = d.localFocalPoint;
      setState(() {
        s.pos += Offset(delta.dx / _canvas.width, delta.dy / _canvas.height);
        if (d.pointerCount > 1 && d.scale != _lastScale) {
          s.scaleBy(d.scale / _lastScale);
          _lastScale = d.scale;
        }
      });
      return;
    }
    if (_drawing != null && d.pointerCount == 1) {
      setState(() => _drawing!.points.add(_norm(d.localFocalPoint)));
    }
  }

  void _onTapUp(TapUpDetails d) {
    if (_tool == _Tool.replace) {
      _replaceAt(tap: d.localPosition);
      return;
    }
    if (_tool == _Tool.text) {
      _addText(d.localPosition).then((_) {
        if (mounted) setState(() => _tool = _Tool.text);
      });
      return;
    }
    if (_tool == _Tool.eraser) {
      _erasedThisGesture = false;
      return _eraseAt(d.localPosition);
    }
    if (_tool != _Tool.move) return;
    setState(() => _selected = _hit(d.localPosition));
  }

  // ---------- الأدوات ----------
  Future<String?> _askText([String initial = '']) {
    final c = TextEditingController(text: initial);
    final now = DateTime.now();
    final date = '${now.day}/${now.month}/${now.year}';
    void insert(String v) {
      final sel = c.selection;
      final t = c.text;
      final at = sel.isValid ? sel.start : t.length;
      final end = sel.isValid ? sel.end : t.length;
      c.text = t.replaceRange(at, end, v);
      c.selection = TextSelection.collapsed(offset: at + v.length);
    }

    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اكتب في الملف'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: c,
              autofocus: true,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(hintText: 'اكتب هنا...'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.today, size: 18),
                  label: Text(date, textDirection: TextDirection.ltr),
                  onPressed: () => insert(date),
                ),
                ActionChip(
                  label: const Text('✓'),
                  onPressed: () => insert('✓'),
                ),
                ActionChip(
                  label: const Text('✗'),
                  onPressed: () => insert('✗'),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('تم'),
          ),
        ],
      ),
    );
  }

  /// [at]: مكان اللمس على الصفحة (لتعبئة النماذج). بدونه يوضع النص في المنتصف
  Future<void> _addText([Offset? at]) async {
    final t = await _askText();
    if (t == null || t.isEmpty) return;
    final pos = at == null
        ? const Offset(.3, .45)
        : Offset(
            (at.dx / _canvas.width).clamp(0.0, 0.95),
            ((at.dy / _canvas.height) - 0.018).clamp(0.0, 0.97),
          );
    final a = TextAnnot(pos, text: t, color: _color, size: 0.028);
    _remember();
    setState(() {
      _list.add(a);
      _selected = a;
      _tool = _Tool.move;
    });
  }

  // ---------- النصائح لأول مرة ----------
  String? _tipId;
  String? _tipText;

  void _tip(String id, String text) {
    // على الكمبيوتر الشرح ظاهر دائمًا في اللوحة الجانبية بدل النوافذ المنبثقة
    if (_wide || prefs.tipShown(id)) return;
    setState(() {
      _tipId = id;
      _tipText = text;
    });
  }

  void _dismissTip() {
    final id = _tipId;
    if (id != null) prefs.markTip(id);
    setState(() {
      _tipId = null;
      _tipText = null;
    });
  }

  /// شرح كل أداة بالماوس (الكمبيوتر)
  static const _mouseTips = {
    _Tool.text: 'اضغط على أي مكان في الصفحة (مثل خانات النماذج) واكتب مباشرة.',
    _Tool.pen: 'اضغط واسحب بالماوس للرسم على الصفحة. اختر اللون من الأسفل.',
    _Tool.eraser: 'اضغط على أي خط أو نص أو توقيع لحذفه. للتراجع: Ctrl+Z.',
    _Tool.highlight: 'اضغط واسحب بالماوس فوق الكلام لتظليله.',
    _Tool.replace: 'اضغط على كلمة لتغييرها، أو اضغط واسحب حول سطر كامل، ثم اكتب النص الجديد.',
    _Tool.move: 'اضغط على أي نص أو توقيع لتحديده، ثم اسحبه لمكانه. للتكبير والتصغير: عجلة الماوس أو الأزرار.',
    _Tool.redact: 'اضغط واسحب بالماوس فوق رقم قومي أو راتب أو أي بيانات لإخفائها بمستطيل أسود. تُحذف نهائيًا عند الحفظ.',
  };

  static const _tips = {
    _Tool.text: 'المس أي خانة في الصفحة واكتب فيها مباشرة. تقدر تضيف تاريخ اليوم وعلامة ✓ بضغطة.',
    _Tool.pen: 'ارسم على الصفحة. غيّر اللون من الدوائر بالأسفل.',
    _Tool.eraser: 'المس أي خط أو نص أو توقيع لحذفه. ولو مسحت بالغلط اضغط ↩ تراجع.',
    _Tool.highlight: 'مرّر إصبعك على الكلام لتظليله باللون الأصفر.',
    _Tool.replace: 'المس كلمة لتغييرها، أو اسحب حول سطر كامل، ثم اكتب النص الجديد مكانه.',
    _Tool.move: 'المس أي نص أو توقيع لتحديده، ثم اسحبه لمكانه وكبّره بإصبعين.',
    _Tool.redact: 'اسحب بإصبعك فوق رقم قومي أو راتب أو أي بيانات لإخفائها بمستطيل أسود. تُحذف نهائيًا عند الحفظ.',
  };

  /// النص المناسب: لمس للموبايل، ماوس للكمبيوتر
  String _say(String touch, String mouse) => isComputer ? mouse : touch;

  void _select(_Tool t) {
    setState(() {
      _tool = t;
      _selected = null;
      if (t == _Tool.highlight && _color != const Color(0xFFFFEB3B)) {
        _color = const Color(0xFFFFEB3B);
      }
    });
    final tip = isComputer ? _mouseTips[t] : _tips[t];
    if (tip != null) _tip('editor_${t.name}', tip);
  }

  Future<void> _moreTools() async {
    final t = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.border_color)),
            title: const Text('تظليل'),
            subtitle: const Text('لوّن الكلام المهم بالأصفر'),
            onTap: () => Navigator.pop(ctx, _Tool.highlight),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.find_replace)),
            title: const Text('استبدال الكلام'),
            subtitle: const Text('امسح كلمة أو سطر واكتب مكانه'),
            onTap: () => Navigator.pop(ctx, _Tool.replace),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.open_with)),
            title: const Text('تحريك وتكبير'),
            subtitle: const Text('حرّك التوقيع أو النص وغيّر حجمه'),
            onTap: () => Navigator.pop(ctx, _Tool.move),
          ),
          ListTile(
            leading: const CircleAvatar(
                backgroundColor: Colors.black, child: Icon(Icons.hide_source, color: Colors.white)),
            title: const Text('إخفاء بيانات حساسة'),
            subtitle: const Text('مستطيل أسود فوق رقم قومي أو راتب، يُحذف ما تحته نهائيًا'),
            onTap: () => Navigator.pop(ctx, _Tool.redact),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.delete_sweep_outlined)),
            title: const Text('مسح كل تعديلات الصفحة'),
            onTap: () => Navigator.pop(ctx, 'clear'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (t is _Tool) _select(t);
    if (t == 'clear') _clearPage();
  }

  Future<void> _addSignature() async {
    final file = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _SignaturePicker(),
    );
    if (file == null) return;
    final image = await SignatureStore.load(file);
    final a = ImageAnnot(const Offset(.55, .75), image: image);
    _remember();
    setState(() {
      _list.add(a);
      _selected = a;
      _tool = _Tool.move;
    });
    _tip('editor_signature', _say(
        'اسحب التوقيع لمكانه، وكبّره بإصبعين. اضغط «حفظ» أعلى الشاشة عند الانتهاء.',
        'اسحب التوقيع بالماوس لمكانه، وكبّره بعجلة الماوس أو زري + و −. ثم اضغط «حفظ».'));
    if (_wide) _focus.requestFocus();
  }

  /// مستطيل أسود يخفي البيانات الحساسة نهائيًا (الصفحة تُحفظ كصورة فلا يبقى الكلام تحته)
  void _addRedaction(Rect r) {
    _remember();
    final n = Rect.fromLTRB(r.left / _canvas.width, r.top / _canvas.height, r.right / _canvas.width, r.bottom / _canvas.height);
    setState(() => _list.add(ReplaceAnnot(n.topLeft,
        size: n.size, text: '', background: const Color(0xFF000000), color: const Color(0xFF000000), fontSize: 0.02)));
  }

  void _deleteSelected() {
    _remember();
    setState(() {
      _list.remove(_selected);
      _selected = null;
    });
  }

  Future<void> _clearPage() async {
    if (_list.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح كل التعديلات في هذه الصفحة؟'),
        content: const Text('يمكنك التراجع عن المسح بزر «تراجع».'),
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
    if (ok != true) return;
    _remember();
    setState(() {
      _list.clear();
      _selected = null;
    });
  }

  Future<void> _save() async {
    if (!_hasEdits) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = true;
      _selected = null;
    });
    try {
      final signed = _annots.values
          .expand((l) => l)
          .any((a) => a is ImageAnnot);
      final base = widget.name.replaceAll(
        RegExp(r'\.pdf$', caseSensitive: false),
        '',
      );
      final name = '$base (${signed ? 'موقّع' : 'معدّل'}).pdf';
      final out = await LocalLibrary.newPath(name);
      await PdfExporter.export(
        sourcePath: widget.path,
        annots: _annots,
        outPath: out,
      );
      await prefs.touchRecent(out, name, _page + 1);
      if (mounted) Navigator.pop(context, (out, name));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر حفظ الملف. حاول مرة أخرى.')),
      );
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_hasEdits) return true;
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الخروج بدون حفظ؟'),
        content: const Text('ستضيع التعديلات التي لم تحفظها.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('رجوع'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('خروج بدون حفظ'),
          ),
        ],
      ),
    );
    return r ?? false;
  }

  // ---------- الكمبيوتر: لوحة أدوات جانبية واضحة ----------
  Widget _desktopBody(PdfDocument doc) {
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      SizedBox(width: 290, child: _sidePanel(doc)),
      VerticalDivider(width: 1, color: scheme.outlineVariant),
      Expanded(
        child: Column(children: [
          Expanded(
            child: Listener(
              // عجلة الماوس: تكبير/تصغير العنصر المحدد، أو التنقل بين الصفحات
              onPointerSignal: (e) {
                if (e is! PointerScrollEvent) return;
                final s = _selected;
                if (s != null) {
                  _remember();
                  setState(() => s.scaleBy(e.scrollDelta.dy < 0 ? 1.08 : 0.93));
                } else if (e.scrollDelta.dy > 0 && _page < doc.pages.length - 1) {
                  _goPage(_page + 1);
                } else if (e.scrollDelta.dy < 0 && _page > 0) {
                  _goPage(_page - 1);
                }
              },
              child: MouseRegion(cursor: _cursor, child: _buildPage(doc)),
            ),
          ),
          _pageNav(doc),
        ]),
      ),
    ]);
  }

  MouseCursor get _cursor => switch (_tool) {
        _Tool.pen || _Tool.highlight => SystemMouseCursors.precise,
        _Tool.text => SystemMouseCursors.text,
        _Tool.replace || _Tool.redact => SystemMouseCursors.cell,
        _Tool.eraser => SystemMouseCursors.click,
        _Tool.move => _selected != null ? SystemMouseCursors.move : SystemMouseCursors.basic,
      };

  void _goPage(int p) => setState(() {
        _page = p;
        _selected = null;
      });

  Widget _pageNav(PdfDocument doc) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 48,
      color: scheme.surface,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(
          tooltip: 'الصفحة السابقة (Page Up)',
          icon: const Icon(Icons.chevron_right),
          onPressed: _page > 0 ? () => _goPage(_page - 1) : null,
        ),
        Text('صفحة ${_page + 1} من ${doc.pages.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
        IconButton(
          tooltip: 'الصفحة التالية (Page Down)',
          icon: const Icon(Icons.chevron_left),
          onPressed: _page < doc.pages.length - 1 ? () => _goPage(_page + 1) : null,
        ),
      ]),
    );
  }

  Widget _sidePanel(PdfDocument doc) {
    final scheme = Theme.of(context).colorScheme;
    Widget head(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Text(t, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800, fontSize: 13)),
        );
    Widget tool(IconData icon, String label, VoidCallback onTap, {bool active = false, String? keys}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Material(
            color: active ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Icon(icon, size: 20, color: active ? scheme.primary : scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(label,
                        style: TextStyle(fontWeight: active ? FontWeight.w800 : FontWeight.w600)),
                  ),
                  if (keys != null)
                    Text(keys, textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 11, color: scheme.outline)),
                ]),
              ),
            ),
          ),
        );
    final s = _selected;
    final hint = s != null
        ? 'اسحب العنصر المحدد لمكانه. كبّره أو صغّره بعجلة الماوس أو بالأزرار. Delete للحذف.'
        : _mouseTips[_tool]!;
    return Container(
      color: scheme.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        children: [
          head('أدوات التعديل'),
          tool(Icons.draw, 'إضافة توقيع', _addSignature),
          tool(Icons.text_fields, 'كتابة نص', () => _select(_Tool.text), active: _tool == _Tool.text),
          tool(Icons.find_replace, 'استبدال كلام موجود', () => _select(_Tool.replace), active: _tool == _Tool.replace),
          tool(Icons.border_color, 'تظليل', () => _select(_Tool.highlight), active: _tool == _Tool.highlight),
          tool(Icons.edit, 'رسم حر', () => _select(_Tool.pen), active: _tool == _Tool.pen),
          tool(Icons.open_with, 'تحديد وتحريك', () => _select(_Tool.move), active: _tool == _Tool.move),
          tool(Icons.hide_source, 'إخفاء بيانات حساسة', () => _select(_Tool.redact), active: _tool == _Tool.redact),
          tool(Icons.auto_fix_normal, 'ممحاة', () => _select(_Tool.eraser), active: _tool == _Tool.eraser),
          const SizedBox(height: 8),
          // شرح الأداة الحالية بالماوس (ظاهر دائمًا بدل النوافذ المنبثقة)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer.withValues(alpha: .6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.mouse_outlined, size: 18, color: scheme.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(child: Text(hint, style: TextStyle(height: 1.6, fontSize: 13, color: scheme.onSecondaryContainer))),
            ]),
          ),
          if (s != null) ...[
            head('العنصر المحدد'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              OutlinedButton.icon(
                onPressed: () {
                  _remember();
                  setState(() => s.scaleBy(0.85));
                },
                icon: const Icon(Icons.zoom_out, size: 18),
                label: const Text('تصغير'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  _remember();
                  setState(() => s.scaleBy(1.18));
                },
                icon: const Icon(Icons.zoom_in, size: 18),
                label: const Text('تكبير'),
              ),
              if (s is ReplaceAnnot || s is TextAnnot)
                OutlinedButton.icon(
                  onPressed: () async {
                    if (s is ReplaceAnnot) {
                      await _editReplace(s);
                      return;
                    }
                    if (s is TextAnnot) {
                      final t = await _askText(s.text);
                      if (t != null && t.isNotEmpty) {
                        _remember();
                        setState(() => s.text = t);
                      }
                    }
                  },
                  icon: const Icon(Icons.edit, size: 18),
                  label: const Text('تعديل النص'),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFD32F2F)),
                onPressed: _deleteSelected,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('حذف'),
              ),
            ]),
          ],
          head('اللون'),
          Wrap(spacing: 8, children: [
            for (final c in _colors)
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  final sel = _selected;
                  if (sel is TextAnnot && sel.color != c) _remember();
                  setState(() {
                    _color = c;
                    if (sel is TextAnnot) sel.color = c;
                  });
                },
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _color == c ? scheme.primary : scheme.outlineVariant,
                      width: _color == c ? 3 : 1,
                    ),
                  ),
                ),
              ),
          ]),
          head('الصفحة'),
          tool(Icons.delete_sweep_outlined, 'مسح كل تعديلات الصفحة', _clearPage),
          const SizedBox(height: 10),
          Text('اختصارات: Ctrl+Z تراجع • Ctrl+Y إعادة • Ctrl+S حفظ • Delete حذف المحدد • Esc إلغاء التحديد',
              style: TextStyle(fontSize: 11, color: scheme.outline, height: 1.7)),
        ],
      ),
    );
  }

  // ---------- الواجهة ----------
  @override
  Widget build(BuildContext context) {
    final doc = _doc;
    _wide = MediaQuery.sizeOf(context).width >= 900;
    final page = PopScope(
      canPop: !_hasEdits || _saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          _annots.clear();
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.grey.shade300,
        appBar: AppBar(
          title: Text(_wide ? 'تعديل: ${widget.name}' : 'تعديل', maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: isComputer ? 'تراجع (Ctrl+Z)' : 'تراجع خطوة',
              icon: const Icon(Icons.undo),
              onPressed: _undoStack.isEmpty ? null : _undo,
            ),
            IconButton(
              tooltip: isComputer ? 'إعادة (Ctrl+Y)' : 'إعادة',
              icon: const Icon(Icons.redo),
              onPressed: _redoStack.isEmpty ? null : _redo,
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFC62828),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: _saving || doc == null ? null : _save,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.save, color: Colors.white, size: 20),
                    SizedBox(width: 6),
                    Text(
                      'حفظ',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        body: _error != null
            ? Center(child: Text(_error!))
            : doc == null || _saving
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    if (_saving) ...[
                      const SizedBox(height: 16),
                      const Text('جارٍ حفظ الملف...'),
                    ],
                  ],
                ),
              )
            : _wide
            ? _desktopBody(doc)
            : Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(child: _buildPage(doc)),
                        if (_tipText != null)
                          Positioned(
                            left: 12,
                            right: 12,
                            bottom: 64,
                            child: Material(
                              elevation: 6,
                              color: const Color(0xFF1565C0),
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      const Icon(Icons.lightbulb, color: Colors.amberAccent),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(_tipText!,
                                            style: const TextStyle(color: Colors.white, height: 1.6)),
                                      ),
                                    ]),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: TextButton(
                                        onPressed: _dismissTip,
                                        child: const Text('فهمت',
                                            style: TextStyle(
                                                color: Colors.white, fontWeight: FontWeight.w800)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (_selected != null ||
                            _tool == _Tool.eraser ||
                            _tool == _Tool.replace ||
                            _tool == _Tool.redact ||
                            _tool == _Tool.text)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: _selected != null
                                ? _selectionBar()
                                : _tool == _Tool.eraser
                                ? _eraserBar()
                                : _tool == _Tool.redact
                                ? _hintBar(Icons.hide_source,
                                    _say('اسحب فوق البيانات لإخفائها بمستطيل أسود', 'اضغط واسحب فوق البيانات لإخفائها بمستطيل أسود'))
                                : _tool == _Tool.text
                                ? _hintBar(
                                    Icons.text_fields,
                                    _say('المس المكان الذي تريد الكتابة فيه (مثل خانات النماذج)',
                                        'اضغط على المكان الذي تريد الكتابة فيه (مثل خانات النماذج)'),
                                  )
                                : _replaceBar(),
                          ),
                      ],
                    ),
                  ),
                  _toolbar(doc),
                ],
              ),
      ),
    );
    if (!_wide) return page;
    // اختصارات لوحة المفاتيح على الكمبيوتر
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () {
          if (_undoStack.isNotEmpty) _undo();
        },
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () {
          if (_redoStack.isNotEmpty) _redo();
        },
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): () {
          if (_redoStack.isNotEmpty) _redo();
        },
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (!_saving && _doc != null) _save();
        },
        const SingleActivator(LogicalKeyboardKey.delete): () {
          if (_selected != null) _deleteSelected();
        },
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(() => _selected = null),
        const SingleActivator(LogicalKeyboardKey.pageDown): () {
          final d = _doc;
          if (d != null && _page < d.pages.length - 1) _goPage(_page + 1);
        },
        const SingleActivator(LogicalKeyboardKey.pageUp): () {
          if (_page > 0) _goPage(_page - 1);
        },
      },
      child: Focus(focusNode: _focus, autofocus: true, child: page),
    );
  }

  Widget _buildPage(PdfDocument doc) {
    final p = doc.pages[_page];
    return LayoutBuilder(
      builder: (context, cons) {
        final avail = Size(cons.maxWidth - 24, cons.maxHeight - 24);
        final ratio = p.width / p.height;
        var w = avail.width, h = w / ratio;
        if (h > avail.height) {
          h = avail.height;
          w = h * ratio;
        }
        _canvas = Size(w, h);
        _ensurePageImage(_page, w);
        final image = _pageImages[_page];
        return Center(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              width: w,
              height: h,
              decoration: const BoxDecoration(
                color: Colors.white,
                boxShadow: [BoxShadow(blurRadius: 6, color: Colors.black26)],
              ),
              child: GestureDetector(
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                onScaleEnd: (_) {
                  _drawing = null;
                  final r = _dragRect;
                  _dragStart = null;
                  if (_tool == _Tool.redact && r != null) {
                    setState(() => _dragRect = null);
                    if (r.width > 6 && r.height > 6) _addRedaction(r);
                  }
                  if (_tool == _Tool.replace && r != null) {
                    if (r.width < 12 && r.height < 12) {
                      setState(() => _dragRect = null);
                      _replaceAt(tap: r.center);
                    } else {
                      _replaceAt(drag: r);
                    }
                  }
                },
                onTapUp: _onTapUp,
                child: CustomPaint(
                  size: Size(w, h),
                  painter: _PagePainter(image, _list, _selected, _dragRect),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _hintBar(IconData icon, String text) => Material(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    ),
  );

  Widget _replaceBar() {
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.find_replace, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(_say('المس كلمة لتغييرها، أو اسحب حول سطر كامل',
                'اضغط على كلمة لتغييرها، أو اضغط واسحب حول سطر كامل'))),
          ],
        ),
      ),
    );
  }

  Widget _eraserBar() {
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Row(
          children: [
            const Icon(Icons.auto_fix_normal, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(_say('المس أي خط أو نص أو توقيع لحذفه', 'اضغط على أي خط أو نص أو توقيع لحذفه'))),
            TextButton.icon(
              onPressed: _list.isEmpty ? null : _clearPage,
              icon: const Icon(Icons.delete_sweep_outlined),
              label: const Text('مسح الصفحة'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selectionBar() {
    final s = _selected!;
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: 'تصغير',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: () {
              _remember();
              setState(() => s.scaleBy(0.85));
            },
          ),
          IconButton(
            tooltip: 'تكبير',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () {
              _remember();
              setState(() => s.scaleBy(1.18));
            },
          ),
          if (s is ReplaceAnnot)
            IconButton(
              tooltip: 'تعديل النص',
              icon: const Icon(Icons.edit),
              onPressed: () => _editReplace(s),
            ),
          if (s is TextAnnot)
            IconButton(
              tooltip: 'تعديل النص',
              icon: const Icon(Icons.edit),
              onPressed: () async {
                final t = await _askText(s.text);
                if (t != null && t.isNotEmpty) {
                  _remember();
                  setState(() => s.text = t);
                }
              },
            ),
          IconButton(
            tooltip: 'حذف',
            icon: const Icon(Icons.delete, color: Color(0xFFD32F2F)),
            onPressed: _deleteSelected,
          ),
          Text(_say('اسحب للتحريك • إصبعان للتكبير', 'اسحب للتحريك • عجلة الماوس للتكبير')),
        ],
      ),
    );
  }

  Widget _toolbar(PdfDocument doc) {
    Widget tool(IconData icon, String label, VoidCallback onTap, bool active) =>
        Expanded(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    color: active
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: active ? FontWeight.bold : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                tool(Icons.draw, 'توقيع', _addSignature, false),
                tool(Icons.text_fields, 'كتابة', () => _select(_Tool.text), _tool == _Tool.text),
                tool(Icons.edit, 'رسم', () => _select(_Tool.pen), _tool == _Tool.pen),
                tool(Icons.auto_fix_normal, 'ممحاة', () => _select(_Tool.eraser), _tool == _Tool.eraser),
                tool(
                  _tool == _Tool.highlight
                      ? Icons.border_color
                      : _tool == _Tool.replace
                          ? Icons.find_replace
                          : _tool == _Tool.move
                              ? Icons.open_with
                              : _tool == _Tool.redact
                                  ? Icons.hide_source
                                  : Icons.more_horiz,
                  _tool == _Tool.highlight
                      ? 'تظليل'
                      : _tool == _Tool.replace
                          ? 'استبدال'
                          : _tool == _Tool.move
                              ? 'تحريك'
                              : _tool == _Tool.redact
                                  ? 'إخفاء'
                                  : 'المزيد',
                  _moreTools,
                  _tool == _Tool.highlight || _tool == _Tool.replace || _tool == _Tool.move || _tool == _Tool.redact,
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _page > 0
                      ? () => setState(() {
                          _page--;
                          _selected = null;
                        })
                      : null,
                ),
                Text(
                  '${_page + 1} / ${doc.pages.length}',
                  textDirection: TextDirection.ltr,
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _page < doc.pages.length - 1
                      ? () => setState(() {
                          _page++;
                          _selected = null;
                        })
                      : null,
                ),
                const Spacer(),
                for (final c in _colors)
                  GestureDetector(
                    onTap: () {
                      final s = _selected;
                      if (s is TextAnnot && s.color != c) _remember();
                      setState(() {
                        _color = c;
                        if (s is TextAnnot) s.color = c;
                      });
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _color == c ? Colors.amber : Colors.black12,
                          width: _color == c ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PagePainter extends CustomPainter {
  _PagePainter(this.image, this.annots, this.selected, this.drag);
  final ui.Image? image;
  final List<Annot> annots;
  final BoxAnnot? selected;
  final Rect? drag;

  @override
  void paint(Canvas canvas, Size size) {
    final im = image;
    if (im != null) {
      canvas.drawImageRect(
        im,
        Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    paintAnnots(canvas, size, annots, selected: selected);
    final d = drag;
    if (d != null) {
      canvas.drawRect(d, Paint()..color = const Color(0x331976D2));
      canvas.drawRect(
        d,
        Paint()
          ..color = const Color(0xFF1976D2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

/// قائمة التوقيعات المحفوظة + إضافة توقيع جديد
class _SignaturePicker extends StatefulWidget {
  const _SignaturePicker();

  @override
  State<_SignaturePicker> createState() => _SignaturePickerState();
}

class _SignaturePickerState extends State<_SignaturePicker> {
  List<String>? _files;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final f = await SignatureStore.list();
    if (mounted) setState(() => _files = f);
  }

  Future<void> _new() async {
    final png = await Navigator.of(context).push<dynamic>(
      MaterialPageRoute(builder: (_) => const SignaturePadScreen()),
    );
    if (png == null) return;
    final f = await SignatureStore.save(png);
    if (mounted) Navigator.pop(context, f);
  }

  Future<void> _fromImage() async {
    final picked = await FilePicker.pickFile(type: FileType.image);
    if (picked == null) return;
    final path = await SignatureStore.saveFromImage(await picked.xFile.readAsBytes());
    if (!mounted) return;
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لم نجد توقيعًا واضحًا في الصورة. جرّب صورة بخلفية بيضاء.')));
      return;
    }
    Navigator.pop(context, path);
  }

  @override
  Widget build(BuildContext context) {
    final files = _files;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('اختر توقيعك', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (files == null)
              const Center(child: CircularProgressIndicator())
            else
              for (final f in files)
                Card(
                  child: ListTile(
                    title: SizedBox(
                      height: 56,
                      child: FsImage(
                        f,
                        fit: BoxFit.contain,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, f),
                    trailing: IconButton(
                      tooltip: 'حذف التوقيع',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await SignatureStore.delete(f);
                        _load();
                      },
                    ),
                  ),
                ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _new,
              icon: const Icon(Icons.add),
              label: Text(isComputer ? 'رسم توقيع جديد بالماوس' : 'رسم توقيع جديد'),
            ),
            if (isComputer) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _fromImage,
                icon: const Icon(Icons.image_outlined),
                label: const Text('توقيع من صورة (ممسوحة أو مصوّرة)'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
