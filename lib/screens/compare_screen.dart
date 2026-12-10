import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../platform/env.dart';
import '../services/doc_kind.dart';
import '../services/local_library.dart';
import '../services/pdf_compare.dart';

/// يختار النسخة الأخرى للمقارنة: من الملفات الأخيرة أو من الجهاز
Future<(String, String)?> pickOtherPdf(BuildContext context, String exceptPath) {
  final pdfs = prefs.recentFiles.where((f) => f.path != exceptPath && DocKind.of(f.name) == DocKind.pdf).take(12).toList();
  return showModalBottomSheet<(String, String)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .7),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          Text('قارن مع أي نسخة؟', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('اختر النسخة القديمة أو الجديدة من نفس المستند', style: TextStyle(color: Theme.of(ctx).colorScheme.outline, fontSize: 12)),
          const SizedBox(height: 8),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.folder_open)),
            title: Text(isComputer ? 'ملف من الكمبيوتر' : 'ملف من الجهاز'),
            onTap: () async {
              final res = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
              if (res == null) return;
              final r = await LocalLibrary.importPicked(res);
              if (ctx.mounted) Navigator.pop(ctx, r);
            },
          ),
          for (final f in pdfs)
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, color: Color(0xFFD32F2F)),
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.pop(ctx, (f.path, f.name)),
            ),
        ]),
      ),
    ),
  );
}

/// عرض الاختلافات بين نسختين
class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key, required this.oldPath, required this.oldName, required this.newPath, required this.newName});
  final String oldPath, oldName, newPath, newName;
  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  CompareResult? _r;
  String? _error;
  bool _onlyChanges = true;

  @override
  void initState() {
    super.initState();
    PdfCompare.compare(widget.oldPath, widget.newPath).then((r) {
      if (mounted) setState(() => _r = r);
    }).catchError((_) {
      if (mounted) setState(() => _error = 'تعذّرت المقارنة. قد يكون أحد الملفين تالفًا أو ممسوحًا ضوئيًا (بدون نص).');
    });
  }

  static const _red = Color(0xFFC62828), _green = Color(0xFF2E7D32);

  Widget _entry(DiffEntry e, ColorScheme scheme) {
    final (bg, border, label) = switch (e.kind) {
      DiffKind.added => (const Color(0xFFE8F5E9), _green, 'مضاف'),
      DiffKind.removed => (const Color(0xFFFFEBEE), _red, 'محذوف'),
      DiffKind.changed => (const Color(0xFFFFF8E1), const Color(0xFFF9A825), 'معدّل'),
      DiffKind.same => (scheme.surfaceContainerLow, scheme.outlineVariant, ''),
    };
    final style = TextStyle(height: 1.8, fontSize: 14, color: e.kind == DiffKind.same ? scheme.outline : Colors.black87);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: BorderDirectional(start: BorderSide(color: border, width: 4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (label.isNotEmpty)
          Text('$label • صفحة ${e.page}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: border)),
        e.kind == DiffKind.changed
            ? Text.rich(TextSpan(style: style, children: [
                for (final w in e.words)
                  TextSpan(
                    text: '${w.text} ',
                    style: w.op == -1
                        ? const TextStyle(color: _red, decoration: TextDecoration.lineThrough, backgroundColor: Color(0x33E53935))
                        : w.op == 1
                            ? const TextStyle(color: _green, fontWeight: FontWeight.w800, backgroundColor: Color(0x3343A047))
                            : null,
                  ),
              ]))
            : Text(e.text,
                style: style.copyWith(
                    decoration: e.kind == DiffKind.removed ? TextDecoration.lineThrough : null,
                    color: e.kind == DiffKind.removed ? _red : (e.kind == DiffKind.added ? _green : null))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = _r;
    final entries = r == null ? <DiffEntry>[] : r.entries.where((e) => !_onlyChanges || e.kind != DiffKind.same).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مقارنة نسختين')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: _error != null
              ? Padding(padding: const EdgeInsets.all(32), child: Text(_error!, textAlign: TextAlign.center))
              : r == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(padding: const EdgeInsets.all(14), children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('القديم: ${widget.oldName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _red)),
                            Text('الجديد: ${widget.newName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _green)),
                            const SizedBox(height: 10),
                            r.identical
                                ? const Text('✓ النص في النسختين متطابق تمامًا', style: TextStyle(fontWeight: FontWeight.w800, color: _green))
                                : Wrap(spacing: 8, runSpacing: 6, children: [
                                    Chip(label: Text('معدّل ${r.count(DiffKind.changed)}'), backgroundColor: const Color(0xFFFFF8E1)),
                                    Chip(label: Text('مضاف ${r.count(DiffKind.added)}'), backgroundColor: const Color(0xFFE8F5E9)),
                                    Chip(label: Text('محذوف ${r.count(DiffKind.removed)}'), backgroundColor: const Color(0xFFFFEBEE)),
                                  ]),
                          ]),
                        ),
                      ),
                      SwitchListTile(
                        title: const Text('إظهار التغييرات فقط'),
                        value: _onlyChanges,
                        onChanged: (v) => setState(() => _onlyChanges = v),
                      ),
                      for (final e in entries) _entry(e, scheme),
                      const SizedBox(height: 8),
                      Text('المقارنة على النص فقط (لا تشمل الصور والتوقيعات والتنسيق).',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: scheme.outline)),
                    ]),
        ),
      ),
    );
  }
}
