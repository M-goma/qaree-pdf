import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../main.dart';
import '../platform/pdf_source.dart';
import '../services/pdf_convert.dart';

/// وضع القراءة المريح: نص الملف بخط كبير يناسب شاشة الموبايل، بدل التكبير والتحريك
class ReadingModeScreen extends StatefulWidget {
  const ReadingModeScreen({super.key, required this.path, required this.name, this.startPage = 1});
  final String path, name;
  final int startPage;
  @override
  State<ReadingModeScreen> createState() => _ReadingModeScreenState();
}

class _ReadingModeScreenState extends State<ReadingModeScreen> {
  PdfDocument? _doc;
  final _cache = <int, Future<PageContent>>{};
  late double _size = double.tryParse(prefs.rawList('reading_size').firstOrNull ?? '') ?? 19;
  late int _theme = int.tryParse(prefs.rawList('reading_theme').firstOrNull ?? '') ?? 0;

  static const _themes = [
    (Color(0xFFFFFFFF), Color(0xFF212121), 'فاتح'),
    (Color(0xFFF6EEDC), Color(0xFF4E3B2A), 'ورقي'),
    (Color(0xFF15171A), Color(0xFFE0E0E0), 'داكن'),
  ];

  @override
  void initState() {
    super.initState();
    openPdf(widget.path).then((d) {
      if (mounted) {
        setState(() => _doc = d);
      } else {
        d.dispose();
      }
    });
  }

  @override
  void dispose() {
    _doc?.dispose();
    super.dispose();
  }

  void _setSize(double v) {
    setState(() => _size = v.clamp(14, 34));
    prefs.setRawList('reading_size', ['$_size']);
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg, _) = _themes[_theme];
    final d = _doc;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: fg,
        title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 16)),
        actions: [
          IconButton(tooltip: 'تصغير الخط', icon: const Icon(Icons.text_decrease), onPressed: () => _setSize(_size - 2)),
          IconButton(tooltip: 'تكبير الخط', icon: const Icon(Icons.text_increase), onPressed: () => _setSize(_size + 2)),
          PopupMenuButton<int>(
            tooltip: 'لون الصفحة',
            icon: const Icon(Icons.palette_outlined),
            onSelected: (i) {
              setState(() => _theme = i);
              prefs.setRawList('reading_theme', ['$i']);
            },
            itemBuilder: (_) => [
              for (final (i, t) in _themes.indexed)
                CheckedPopupMenuItem(value: i, checked: _theme == i, child: Text(t.$3)),
            ],
          ),
        ],
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                  itemCount: d.pages.length - widget.startPage + 1,
                  itemBuilder: (_, k) {
                    final n = widget.startPage + k;
                    return FutureBuilder<PageContent>(
                      future: _cache[n] ??= PdfConvert.extract(d.pages[n - 1]),
                      builder: (_, s) {
                        final c = s.data;
                        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Row(children: [
                              Expanded(child: Divider(color: fg.withValues(alpha: .15))),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: Text('صفحة $n', style: TextStyle(color: fg.withValues(alpha: .45), fontSize: 12)),
                              ),
                              Expanded(child: Divider(color: fg.withValues(alpha: .15))),
                            ]),
                          ),
                          if (c == null)
                            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
                          else if (c.isEmpty)
                            Text('هذه الصفحة صورة ولا تحتوي على نص.',
                                textAlign: TextAlign.center, style: TextStyle(color: fg.withValues(alpha: .5)))
                          else
                            for (final b in c.blocks)
                              Padding(
                                padding: EdgeInsets.only(bottom: _size * .7, top: b.type == BlockType.paragraph ? 0 : _size * .4),
                                child: SelectableText(
                                  b.type == BlockType.bullet ? '•  ${b.text}' : b.text,
                                  textDirection: b.rtl ? TextDirection.rtl : TextDirection.ltr,
                                  textAlign: b.rtl ? TextAlign.right : TextAlign.left,
                                  style: TextStyle(
                                    color: b.type == BlockType.paragraph || b.type == BlockType.bullet
                                        ? fg
                                        : Theme.of(context).colorScheme.primary,
                                    fontSize: switch (b.type) {
                                      BlockType.heading1 => _size * 1.45,
                                      BlockType.heading2 => _size * 1.2,
                                      _ => _size,
                                    },
                                    fontWeight: b.type == BlockType.paragraph || b.type == BlockType.bullet ? FontWeight.w400 : FontWeight.w800,
                                    height: 1.9,
                                  ),
                                ),
                              ),
                        ]);
                      },
                    );
                  },
                ),
              ),
            ),
    );
  }
}
