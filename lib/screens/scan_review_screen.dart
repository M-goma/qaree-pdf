import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../services/pdf_tools.dart';

/// مراجعة صفحات المسح قبل الحفظ: تدوير، حذف، إضافة صفحة
class ScanReviewScreen extends StatefulWidget {
  const ScanReviewScreen({super.key, required this.images, this.enhance = false, this.allowCamera = false});
  final List<String> images;
  final bool enhance;
  final bool allowCamera; // إضافة صفحات بالكاميرا العادية

  @override
  State<ScanReviewScreen> createState() => _ScanReviewScreenState();
}

class _ScanReviewScreenState extends State<ScanReviewScreen> {
  late final List<String> _pages = [...widget.images];
  late final List<int> _quarters = List.filled(widget.images.length, 0, growable: true);
  bool _saving = false;

  void _rotate(int i) => setState(() => _quarters[i] = (_quarters[i] + 1) % 4);

  void _rotateAll() => setState(() {
        for (var i = 0; i < _quarters.length; i++) {
          _quarters[i] = (_quarters[i] + 1) % 4;
        }
      });

  void _delete(int i) => setState(() {
        _pages.removeAt(i);
        _quarters.removeAt(i);
      });

  Future<void> _addPage() async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera);
    if (x == null) return;
    setState(() {
      _pages.add(x.path);
      _quarters.add(0);
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final (path, name) = await PdfTools.imagesToPdf(
        _pages,
        enhance: widget.enhance,
        prefix: 'مسح ضوئي',
        quarters: _quarters,
      );
      await prefs.touchRecent(path, name, 1);
      for (final p in widget.images) {
        try {
          if (p.contains('/scans/')) await File(p).delete();
        } catch (_) {}
      }
      if (mounted) Navigator.pop(context, (path, name));
    } on PdfToolException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('مراجعة المسح (${_pages.length})'),
        actions: [
          IconButton(
            tooltip: 'تدوير كل الصفحات',
            icon: const Icon(Icons.rotate_90_degrees_cw),
            onPressed: _pages.isEmpty ? null : _rotateAll,
          ),
        ],
      ),
      body: _saving
          ? const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('جارٍ حفظ ملف PDF...'),
              ]),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'الصفحة مقلوبة؟ اضغط ↻ تحتها حتى تعتدل، ثم احفظ.',
                    style: TextStyle(color: scheme.outline),
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      childAspectRatio: 0.68,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                    ),
                    itemCount: _pages.length,
                    itemBuilder: (context, i) => Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: AnimatedRotation(
                                turns: _quarters[i] / 4,
                                duration: const Duration(milliseconds: 250),
                                child: Image.file(File(_pages[i]), fit: BoxFit.contain),
                              ),
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              IconButton(
                                tooltip: 'تدوير',
                                icon: const Icon(Icons.rotate_right),
                                onPressed: () => _rotate(i),
                              ),
                              Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold)),
                              IconButton(
                                tooltip: 'حذف الصفحة',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _delete(i),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        if (widget.allowCamera) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(52)),
                              onPressed: _addPage,
                              icon: const Icon(Icons.add_a_photo),
                              label: const Text('صفحة أخرى'),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(52)),
                            onPressed: _pages.isEmpty ? null : _save,
                            icon: const Icon(Icons.picture_as_pdf),
                            label: const Text('حفظ PDF'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
