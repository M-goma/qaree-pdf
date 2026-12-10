import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../main.dart';
import '../platform/pdf_source.dart';
import '../services/pdf_stamp.dart';
import '../services/pdf_tools.dart';

/// علامة مائية وأرقام صفحات مع معاينة مباشرة
class StampScreen extends StatefulWidget {
  const StampScreen({super.key, required this.path, required this.name});
  final String path, name;
  @override
  State<StampScreen> createState() => _StampScreenState();
}

class _StampScreenState extends State<StampScreen> {
  final o = StampOptions(text: 'سري');
  late final _text = TextEditingController(text: o.text);
  PdfDocument? _doc;
  bool _busy = false;
  String _progress = '';

  static const _presets = ['سري', 'نسخة للمراجعة', 'مسودة', 'لا يُعتمد إلا بختم', 'CONFIDENTIAL'];
  static const _colors = [Color(0xFFD32F2F), Color(0xFF212121), Color(0xFF1565C0), Color(0xFF757575), Color(0xFF2E7D32)];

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
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final (path, name) = await PdfStamp.apply(widget.path, widget.name, o, onProgress: (d, t) {
        if (mounted) setState(() => _progress = 'صفحة $d من $t');
      });
      await prefs.touchRecent(path, name, 1);
      if (mounted) Navigator.pop(context, (path, name));
    } on PdfToolException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر حفظ الملف')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _preview() {
    final d = _doc;
    if (d == null) return const SizedBox(height: 300, child: Center(child: CircularProgressIndicator()));
    final p = d.pages.first;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: AspectRatio(
          aspectRatio: p.width / p.height,
          child: Container(
            decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 10)]),
            child: Stack(fit: StackFit.expand, children: [
              PdfPageView(document: d, pageNumber: 1),
              CustomPaint(painter: _StampPainter(o, d.pages.length)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget head(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 16, 2, 8),
          child: Text(t, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800)),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('علامة مائية وأرقام صفحات')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            _preview(),
            head('العلامة المائية'),
            TextField(
              controller: _text,
              onChanged: (v) => setState(() => o.text = v),
              decoration: InputDecoration(
                hintText: 'اكتب النص (اتركه فارغًا لأرقام الصفحات فقط)',
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in _presets)
                ActionChip(
                  label: Text(t),
                  onPressed: () => setState(() {
                    o.text = t;
                    _text.text = t;
                  }),
                ),
            ]),
            const SizedBox(height: 10),
            SegmentedButton<WatermarkStyle>(
              segments: [for (final s in WatermarkStyle.values) ButtonSegment(value: s, label: Text(s.label, style: const TextStyle(fontSize: 12)))],
              selected: {o.style},
              onSelectionChanged: (v) => setState(() => o.style = v.first),
            ),
            const SizedBox(height: 10),
            Row(children: [
              for (final c in _colors)
                GestureDetector(
                  onTap: () => setState(() => o.color = c),
                  child: Container(
                    margin: const EdgeInsetsDirectional.only(end: 8),
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(color: o.color == c ? scheme.primary : Colors.transparent, width: 3),
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              const Icon(Icons.opacity, size: 20),
              Expanded(
                child: Slider(
                  value: o.opacity,
                  min: .08,
                  max: .6,
                  label: 'الشفافية',
                  onChanged: (v) => setState(() => o.opacity = v),
                ),
              ),
            ]),
            head('أرقام الصفحات'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('ترقيم الصفحات أسفل كل صفحة'),
              value: o.numbers,
              onChanged: (v) => setState(() => o.numbers = v),
            ),
            if (o.numbers)
              Wrap(spacing: 6, children: [
                for (final f in NumberFormatStyle.values)
                  ChoiceChip(label: Text(f.label), selected: o.numberFormat == f, onSelected: (_) => setState(() => o.numberFormat = f)),
              ]),
            const SizedBox(height: 12),
            Text('الملف الجديد يُحفظ كنسخة، والأصل لا يتغير. الصفحات في النسخة الجديدة تصبح صورًا عالية الدقة، فلا يمكن نسخ نصها (مناسب للملفات السرية).',
                style: TextStyle(fontSize: 12, color: scheme.outline, height: 1.7)),
            const SizedBox(height: 14),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: _busy || (!o.hasWatermark && !o.numbers) ? null : _save,
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.branding_watermark_outlined),
              label: Text(_busy ? 'جارٍ الحفظ... $_progress' : 'حفظ نسخة'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _StampPainter extends CustomPainter {
  _StampPainter(this.o, this.total);
  final StampOptions o;
  final int total;
  @override
  void paint(Canvas canvas, Size size) => paintStamp(canvas, size, o, page: 1, total: total);
  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
