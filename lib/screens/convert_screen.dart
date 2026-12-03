import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../platform/env.dart';
import '../platform/fs.dart';
import '../services/pdf_convert.dart';
import '../services/pdf_tools.dart';
import '../ui/file_actions.dart';

/// «حوّل من PDF»: إلى Word أو Markdown أو LaTeX أو نص — داخل التطبيق وبدون إنترنت
class ConvertScreen extends StatefulWidget {
  const ConvertScreen({super.key, required this.path, required this.name});
  final String path, name;
  @override
  State<ConvertScreen> createState() => _ConvertScreenState();
}

class _ConvertScreenState extends State<ConvertScreen> {
  ConvertFormat _format = ConvertFormat.word;
  WordMode _mode = WordMode.editable;
  bool _busy = false;
  String _progress = '';
  ConvertResult? _result;

  static const _colors = {
    ConvertFormat.word: Color(0xFF1E5BB8),
    ConvertFormat.markdown: Color(0xFF37474F),
    ConvertFormat.latex: Color(0xFF00796B),
    ConvertFormat.text: Color(0xFF8D6E63),
  };
  static const _badges = {
    ConvertFormat.word: 'W',
    ConvertFormat.markdown: 'MD',
    ConvertFormat.latex: 'TeX',
    ConvertFormat.text: 'TXT',
  };

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _progress = '';
    });
    try {
      final r = await PdfConvert.convert(widget.path, widget.name, _format, mode: _mode, onProgress: (d, t) {
        if (mounted) setState(() => _progress = 'صفحة $d من $t');
      });
      await prefs.touchRecent(r.path, r.name, 1);
      if (mounted) setState(() => _result = r);
    } on PdfToolException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذّر تحويل الملف. قد يكون تالفًا أو محميًا.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: Text(r == null ? 'تحويل الملف' : 'تم التحويل')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: r == null ? _options(scheme) : _done(scheme, r),
        ),
      ),
    );
  }

  Widget _options(ColorScheme scheme) => ListView(padding: const EdgeInsets.all(18), children: [
        Card(
          child: ListTile(
            leading: Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0xFFE53935), borderRadius: BorderRadius.circular(10)),
              child: const Text('PDF', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
            ),
            title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(Fs.exists(widget.path) ? FileActions.sizeLabel(Fs.size(widget.path)) : ''),
          ),
        ),
        const SizedBox(height: 12),
        const Text('حوّل إلى:', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.35,
          children: [
            for (final f in ConvertFormat.values)
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _busy ? null : () => setState(() => _format = f),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    color: _format == f ? _colors[f]!.withValues(alpha: .1) : scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _format == f ? _colors[f]! : scheme.outlineVariant, width: 2),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _colors[f], borderRadius: BorderRadius.circular(12)),
                      child: Text(_badges[f]!,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
                    ),
                    const SizedBox(height: 6),
                    Text(f.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(f.hint, style: TextStyle(fontSize: 12, color: scheme.outline)),
                  ]),
                ),
              ),
          ],
        ),
        if (_format == ConvertFormat.word) ...[
          const SizedBox(height: 14),
          RadioGroup<WordMode>(
            groupValue: _mode,
            onChanged: (v) {
              if (!_busy && v != null) setState(() => _mode = v);
            },
            child: Column(children: [
              for (final m in WordMode.values)
                Card(
                  color: _mode == m ? scheme.primaryContainer.withValues(alpha: .5) : null,
                  child: RadioListTile<WordMode>(
                    value: m,
                    title: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(m.hint),
                  ),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(12)),
          child: Text(
            _format == ConvertFormat.latex
                ? 'ملف LaTeX جاهز بإعدادات العربية. افتحه على Overleaf واختر المحوّل XeLaTeX.'
                : 'التحويل يتم على جهازك ولا يُرفع الملف لأي موقع. الملفات الممسوحة ضوئيًا (صور) لا تحتوي نصًا، فتتحول إلى Word بشكل الصفحة فقط.',
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF6D4C41), height: 1.7),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: _colors[_format]),
          onPressed: _busy ? null : _run,
          icon: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.transform),
          label: Text(_busy ? 'جارٍ التحويل... $_progress' : 'تحويل إلى ${_format.label}'),
        ),
      ]);

  Widget _done(ColorScheme scheme, ConvertResult r) => ListView(padding: const EdgeInsets.all(18), children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.check_circle, color: Color(0xFF2E7D32)),
          const SizedBox(width: 8),
          Text('تم التحويل إلى ${_format.label}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: Color(0xFF2E7D32))),
        ]),
        const SizedBox(height: 4),
        Text(r.name, textAlign: TextAlign.center, style: TextStyle(color: scheme.outline)),
        if (r.emptyPages > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _format == ConvertFormat.word
                  ? '${r.emptyPages} من ${r.pageCount} صفحات بدون نص (ممسوحة ضوئيًا)، فوُضعت كصورة داخل الملف.'
                  : '${r.emptyPages} من ${r.pageCount} صفحات بدون نص (ممسوحة ضوئيًا) لم تُحوَّل.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF8D6E63)),
            ),
          ),
        const SizedBox(height: 14),
        if (r.preview.trim().isNotEmpty)
          Container(
            constraints: const BoxConstraints(maxHeight: 280),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _format == ConvertFormat.word || _format == ConvertFormat.text ? Colors.white : const Color(0xFF263238),
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8)],
            ),
            child: SingleChildScrollView(
              child: Text(
                '${r.preview}${r.preview.length >= 900 ? '…' : ''}',
                textDirection: _format == ConvertFormat.latex ? TextDirection.ltr : null,
                style: TextStyle(
                  height: 1.8,
                  fontSize: 13,
                  color: _format == ConvertFormat.word || _format == ConvertFormat.text
                      ? Colors.black87
                      : const Color(0xFFC3E88D),
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => Navigator.pop(context, (r.path, r.name)),
          icon: const Icon(Icons.folder_open),
          label: const Text('فتح في التطبيق'),
        ),
        const SizedBox(height: 10),
        if (isComputer)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => FileActions.saveCopy(context, r.path, r.name),
            icon: Icon(isWeb ? Icons.download : Icons.save_alt),
            label: Text(FileActions.saveLabel),
          )
        else ...[
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: const Color(0xFF25D366)),
            onPressed: () => FileActions.whatsapp(context, r.path, r.name),
            icon: const Icon(Icons.chat),
            label: const Text('إرسال على واتساب'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => FileActions.share(r.path, r.name),
            icon: const Icon(Icons.share),
            label: const Text('مشاركة بتطبيق آخر'),
          ),
        ],
        TextButton(
          onPressed: () => setState(() => _result = null),
          child: const Text('تحويل لصيغة أخرى'),
        ),
      ]);
}
