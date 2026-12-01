import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../platform/fs.dart';
import '../platform/pdf_source.dart';
import '../services/pdf_tools.dart';
import '../ui/tour.dart';
import '../platform/env.dart';

/// مراجعة صفحات المسح قبل الحفظ: تدوير، حذف، إضافة صفحة
class ScanReviewScreen extends StatefulWidget {
  const ScanReviewScreen({super.key, required this.images, this.allowCamera = false});
  final List<String> images;
  final bool allowCamera; // إضافة صفحات بالكاميرا العادية

  @override
  State<ScanReviewScreen> createState() => _ScanReviewScreenState();
}

class _ScanReviewScreenState extends State<ScanReviewScreen> {
  late final List<String> _pages = [...widget.images];
  late final List<int> _quarters = List.filled(widget.images.length, 0, growable: true);
  bool _saving = false;
  final _kColors = GlobalKey(), _kSave = GlobalKey(), _kRotate = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (prefs.tipShown('tour_scan')) return;
      await Future.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      await showTour(context, [
        TourStep(key: _kColors, icon: Icons.palette, radius: 16, title: 'اختر نوع الألوان',
            body: 'ألوان أصلية للأختام والتوقيعات، أو محسّنة، أو رمادي، أو أبيض وأسود. التطبيق يتذكر اختيارك.'),
        TourStep(key: _kRotate, icon: Icons.rotate_right, radius: 26, title: 'الصفحة مقلوبة؟',
            body: 'اضغط هنا لتدوير كل الصفحات، أو زر التدوير تحت أي صفحة لتدويرها وحدها.'),
        TourStep(key: _kSave, icon: Icons.picture_as_pdf, radius: 16, title: 'احفظ الملف',
            body: isComputer
                ? 'عند الانتهاء اضغط «حفظ PDF»، ثم احفظ نسخة أو اطبعه مباشرة.'
                : 'عند الانتهاء اضغط «حفظ PDF»، ثم أرسله على واتساب أو اطبعه مباشرة.'),
      ]);
      await prefs.markTip('tour_scan');
    });
  }
  String _progressText = '';
  late ScanColor _color =
      ScanColor.values[prefs.scanColorIndex.clamp(0, ScanColor.values.length - 1)];

  /// معاينة فورية تقريبية لنوع الألوان على الصور المصغّرة
  static const _grayMatrix = <double>[
    0.30, 0.59, 0.11, 0, 0,
    0.30, 0.59, 0.11, 0, 0,
    0.30, 0.59, 0.11, 0, 0,
    0, 0, 0, 1, 0,
  ];
  static const _enhancedMatrix = <double>[
    1.22, 0, 0, 0, -10,
    0, 1.22, 0, 0, -10,
    0, 0, 1.22, 0, -10,
    0, 0, 0, 1, 0,
  ];
  static const _bwMatrix = <double>[
    0.9, 1.77, 0.33, 0, -250,
    0.9, 1.77, 0.33, 0, -250,
    0.9, 1.77, 0.33, 0, -250,
    0, 0, 0, 1, 0,
  ];

  Widget _preview(Widget child) => switch (_color) {
        ScanColor.original => child,
        ScanColor.enhanced => ColorFiltered(
            colorFilter: const ColorFilter.matrix(_enhancedMatrix), child: child),
        ScanColor.gray => ColorFiltered(
            colorFilter: const ColorFilter.matrix(_grayMatrix), child: child),
        ScanColor.bw => ColorFiltered(
            colorFilter: const ColorFilter.matrix(_bwMatrix), child: child),
      };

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
        color: _color,
        prefix: 'مسح ضوئي',
        quarters: _quarters,
        onProgress: (d, t) {
          if (mounted) setState(() => _progressText = '${(d * 100 / t).round()}% ($d من $t)');
        },
      );
      await prefs.touchRecent(path, name, 1);
      for (final p in widget.images) {
        try {
          if (p.contains('/scans/') || p.startsWith('/tmp/')) await Fs.delete(p);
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
        title: Text('${isComputer ? 'مراجعة الصفحات' : 'مراجعة المسح'} (${_pages.length})'),
        actions: [
          IconButton(
            key: _kRotate,
            tooltip: 'تدوير كل الصفحات',
            icon: const Icon(Icons.rotate_90_degrees_cw),
            onPressed: _pages.isEmpty ? null : _rotateAll,
          ),
        ],
      ),
      body: _saving
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text('جارٍ حفظ ملف PDF... $_progressText'),
              ]),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'الصفحة مقلوبة؟ اضغط زر التدوير تحتها حتى تعتدل، ثم احفظ.',
                    style: TextStyle(color: scheme.outline),
                  ),
                ),
                SizedBox(
                  key: _kColors,
                  height: 46 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final c in ScanColor.values)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            avatar: Icon(switch (c) {
                              ScanColor.original => Icons.palette,
                              ScanColor.enhanced => Icons.auto_awesome,
                              ScanColor.gray => Icons.filter_b_and_w,
                              ScanColor.bw => Icons.contrast,
                            }, size: 18),
                            label: Text(c.label),
                            selected: _color == c,
                            onSelected: (_) {
                              setState(() => _color = c);
                              prefs.setScanColorIndex(c.index);
                            },
                          ),
                        ),
                    ],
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
                                child: _preview(FsImage(_pages[i], fit: BoxFit.contain)),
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
                            key: _kSave,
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
