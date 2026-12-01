import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../platform/env.dart';
import '../platform/fs.dart';
import '../platform/office_web_view.dart';

import '../main.dart';
import '../services/doc_kind.dart';
import '../services/pdf_tools.dart';
import 'pro_screen.dart';
import '../ui/file_actions.dart';

/// عارض وورد وإكسل وباوربوينت داخل التطبيق (بدون إنترنت)
class OfficeViewerScreen extends StatefulWidget {
  const OfficeViewerScreen({super.key, required this.path, required this.name, this.autoExport = false});
  final String path;
  final String name;
  final bool autoExport; // مهمة «حوّل إلى PDF»: يبدأ الحفظ كـ PDF تلقائيًا بعد العرض

  @override
  State<OfficeViewerScreen> createState() => _OfficeViewerScreenState();
}

class _OfficeViewerScreenState extends State<OfficeViewerScreen> {
  late final DocKind _kind = DocKind.of(widget.name);
  late final OfficeWebView _web = OfficeWebView(onMessage: _onMessage);
  bool _loading = true;
  String? _error;
  int _parts = 0;
  String? _partName;

  // حفظ كـ PDF
  bool _exporting = false;
  final List<String> _pages = [];
  int _exportTotal = 0;

  @override
  void initState() {
    super.initState();
    prefs.touchRecent(widget.path, widget.name, 1);
    _web.init().then((err) {
      if (err != null && mounted) setState(() => _error = err);
    });
  }

  @override
  void dispose() {
    _web.dispose();
    super.dispose();
  }

  Future<void> _sendFile() async {
    try {
      final b64 = base64Encode(await Fs.read(widget.path));
      const chunk = 400000;
      for (var i = 0; i < b64.length; i += chunk) {
        final part = b64.substring(i, i + chunk > b64.length ? b64.length : i + chunk);
        await _web.call('push', part);
      }
      await _web.call('render', _kind.name);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذّر قراءة الملف');
    }
  }

  void _onMessage(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    switch (m['type']) {
      case 'ready':
        _sendFile();
      case 'rendered':
        setState(() {
          _loading = false;
          _parts = (m['parts'] as num?)?.toInt() ?? 0;
        });
        if (widget.autoExport) {
          Future.delayed(const Duration(milliseconds: 600), () {
            if (mounted && !_exporting) _exportPdf();
          });
        }
      case 'part':
        setState(() => _partName = m['name'] as String?);
      case 'error':
        setState(() {
          _loading = false;
          _exporting = false;
          _error = 'تعذّر عرض الملف. قد يكون تالفًا أو محميًا بكلمة مرور.';
        });
      case 'page':
        _savePage(m);
      case 'exportDone':
        _finishExport();
    }
  }

  // ---------- حفظ كـ PDF ----------
  Future<void> _exportPdf() async {
    if (!requirePro(context)) return;
    _pages.clear();
    setState(() {
      _exporting = true;
      _exportTotal = 0;
    });
    await _web.call('exportPages');
  }

  Future<void> _savePage(Map<String, dynamic> m) async {
    final p = '${await Fs.tempDir()}/office_page_${DateTime.now().microsecondsSinceEpoch}.jpg';
    await Fs.write(p, base64Decode(m['data'] as String));
    _pages.add(p);
    if (mounted) setState(() => _exportTotal = (m['total'] as num).toInt());
  }

  Future<void> _finishExport() async {
    // ننتظر حتى تُكتب كل الصفحات
    for (var i = 0; i < 50 && _pages.length < _exportTotal; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    try {
      final base = widget.name.replaceAll(RegExp(r'\.[a-z]+$', caseSensitive: false), '');
      final (path, name) = await PdfTools.imagesToPdf(List.of(_pages), prefix: base);
      await prefs.touchRecent(path, name, 1);
      for (final p in _pages) {
        try {
          await Fs.delete(p);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _exporting = false);
      await showDoneSheet(context, path: path, name: name, title: 'تم الحفظ كـ PDF');
    } on PdfToolException catch (e) {
      if (!mounted) return;
      setState(() => _exporting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _share() => showShareSheet(context, widget.path, widget.name);

  @override
  Widget build(BuildContext context) {
    final c = _kind.color;
    final partLabel = switch (_kind) {
      DocKind.docx => '$_parts صفحة',
      DocKind.xlsx => _partName ?? '$_parts ورقة',
      DocKind.pptx => '$_parts شريحة',
      _ => '',
    };
    return Scaffold(
      appBar: AppBar(
        backgroundColor: c,
        foregroundColor: Colors.white,
        titleTextStyle: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (!_loading && _error == null)
              Text('${_kind.label} • $partLabel',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
              tooltip: isComputer ? FileActions.saveLabel : 'مشاركة',
              icon: Icon(isComputer ? Icons.save_alt : Icons.share),
              onPressed: _share),
        ],
      ),
      floatingActionButton: _loading || _error != null
          ? null
          : PointerInterceptor(child: FloatingActionButton.extended(
              backgroundColor: c,
              foregroundColor: Colors.white,
              onPressed: _exporting ? null : _exportPdf,
              icon: _exporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.picture_as_pdf),
              label: Text(_exporting
                  ? (_exportTotal == 0 ? 'جارٍ التحويل...' : '${_pages.length} / $_exportTotal')
                  : 'حفظ كـ PDF'),
            )),
      floatingActionButtonLocation: _kind == DocKind.xlsx
          ? FloatingActionButtonLocation.startTop
          : FloatingActionButtonLocation.startFloat,
      body: Stack(
        children: [
          _web.view(),
          if (_loading && _error == null)
            Container(
              color: const Color(0xFFE9EBEF),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(color: c),
                  const SizedBox(height: 16),
                  Text('جارٍ فتح ملف ${_kind.label}...'),
                ]),
              ),
            ),
          if (_error != null)
            Container(
              color: Theme.of(context).colorScheme.surface,
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.error_outline, size: 56, color: c),
                  const SizedBox(height: 12),
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _share,
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('فتح في تطبيق آخر'),
                  ),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
