import 'package:material_ui/material_ui.dart';

/// أنواع الملفات التي يقرؤها التطبيق
enum DocKind {
  pdf('PDF', 'PDF', Color(0xFFD32F2F), Icons.picture_as_pdf),
  docx('وورد', 'W', Color(0xFF1E5BB8), Icons.description),
  xlsx('إكسل', 'X', Color(0xFF1D7A45), Icons.grid_on),
  pptx('باوربوينت', 'P', Color(0xFFD24726), Icons.slideshow),
  legacy('صيغة قديمة', '?', Color(0xFF757575), Icons.help_outline),
  unknown('غير مدعوم', '?', Color(0xFF757575), Icons.help_outline);

  const DocKind(this.label, this.badge, this.color, this.icon);
  final String label;
  final String badge;
  final Color color;
  final IconData icon;

  bool get isOffice => this == docx || this == xlsx || this == pptx;

  static DocKind of(String pathOrName) {
    final n = pathOrName.toLowerCase();
    if (n.endsWith('.pdf')) return pdf;
    if (n.endsWith('.docx') || n.endsWith('.docm')) return docx;
    if (n.endsWith('.xlsx') || n.endsWith('.xlsm')) return xlsx;
    if (n.endsWith('.pptx') || n.endsWith('.pptm')) return pptx;
    if (n.endsWith('.doc') || n.endsWith('.xls') || n.endsWith('.ppt')) return legacy;
    return unknown;
  }

  /// امتدادات منتقي الملفات
  static const pickerExtensions = ['pdf', 'docx', 'xlsx', 'pptx', 'docm', 'xlsm', 'pptm'];
}
