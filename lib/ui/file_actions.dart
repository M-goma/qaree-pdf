import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../main.dart';
import '../screens/office_viewer_screen.dart';
import '../screens/viewer_screen.dart';
import '../services/doc_kind.dart';

/// إجراءات موحّدة على أي ملف: فتح، واتساب، مشاركة، طباعة، إعادة تسمية، معلومات
class FileActions {
  static const _share = MethodChannel('qaree/share');

  static void open(BuildContext context, String path, String name) {
    final kind = DocKind.of(name);
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => kind == DocKind.pdf
          ? ViewerScreen(path: path, name: name)
          : OfficeViewerScreen(path: path, name: name),
    ));
  }

  static Future<void> share(String path, String name) => SharePlus.instance.share(
        ShareParams(files: [XFile(path)], fileNameOverrides: [name]),
      );

  /// يرسل الملف إلى واتساب مباشرة، ولو واتساب غير مثبّت يفتح قائمة المشاركة
  static Future<void> whatsapp(BuildContext context, String path, String name) async {
    try {
      final ok = await _share.invokeMethod<bool>('whatsapp', {'path': path, 'name': name});
      if (ok == true) return;
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('واتساب غير مثبّت على جهازك، اختر تطبيقًا آخر للمشاركة')));
      }
    } catch (_) {}
    await share(path, name);
  }

  static Future<void> printFile(BuildContext context, String path, String name) async {
    if (DocKind.of(name) != DocKind.pdf) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('للطباعة: احفظ الملف كـ PDF أولًا من زر «حفظ كـ PDF»')));
      return;
    }
    final bytes = await File(path).readAsBytes();
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
  }

  static String sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes بايت';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} ك.ب';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} م.ب';
  }

  static Future<void> info(BuildContext context, String path, String name) async {
    final f = File(path);
    final exists = f.existsSync();
    final kind = DocKind.of(name);
    final modified = exists ? f.lastModifiedSync() : null;
    String two(int v) => v.toString().padLeft(2, '0');
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('معلومات الملف', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              _row('الاسم', name),
              _row('النوع', kind.label),
              if (exists) _row('الحجم', sizeLabel(f.lengthSync())),
              if (modified != null)
                _row('آخر تعديل',
                    '${modified.year}/${two(modified.month)}/${two(modified.day)} ${two(modified.hour)}:${two(modified.minute)}'),
              _row('المكان', 'داخل التطبيق فقط (لا يُرفع للإنترنت)'),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 90, child: Text(k, style: const TextStyle(color: Colors.grey))),
            Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
          ],
        ),
      );

  /// إعادة تسمية ملف داخل مكتبة التطبيق
  static Future<void> rename(BuildContext context, String path, String name) async {
    final kind = DocKind.of(name);
    final ext = name.contains('.') ? name.substring(name.lastIndexOf('.')) : '';
    final base = ext.isEmpty ? name : name.substring(0, name.length - ext.length);
    final c = TextEditingController(text: base);
    final newBase = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعادة تسمية'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(suffixText: ext, border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (newBase == null || newBase.isEmpty || newBase == base) return;
    final safe = newBase.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final newName = '$safe$ext';
    final dir = File(path).parent.path;
    var target = '$dir/$newName';
    if (File(target).existsSync()) target = '$dir/${safe}_${DateTime.now().millisecondsSinceEpoch}$ext';
    try {
      await File(path).rename(target);
      await prefs.renameRecent(path, target, newName);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('أصبح اسم ملف ${kind.label}: $newName')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('تعذّرت إعادة التسمية. جرّب اسمًا آخر بدون رموز خاصة.')));
      }
    }
  }
}

/// شاشة النجاح بعد أي عملية (حفظ، توقيع، دمج، مسح...) مع الخطوة التالية بضغطة
Future<void> showDoneSheet(
  BuildContext context, {
  required String path,
  required String name,
  required String title,
  bool alreadyOpen = false,
}) {
  final f = File(path);
  final size = f.existsSync() ? FileActions.sizeLabel(f.lengthSync()) : '';
  HapticFeedback.mediumImpact();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      Widget act(IconData icon, String label, Color color, VoidCallback onTap) => Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(children: [
                  Icon(icon, color: color),
                  const SizedBox(height: 4),
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                ]),
              ),
            ),
          );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircleAvatar(
                radius: 32,
                backgroundColor: Color(0xFFE8F5E9),
                child: Icon(Icons.check_rounded, size: 40, color: Color(0xFF2E7D32)),
              ),
              const SizedBox(height: 10),
              Text(title,
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text('$name${size.isEmpty ? '' : ' • $size'}',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.outline, fontSize: 12)),
              const SizedBox(height: 16),
              Row(children: [
                if (!alreadyOpen)
                  act(Icons.folder_open, 'فتح', Theme.of(ctx).colorScheme.primary, () {
                    Navigator.pop(ctx);
                    FileActions.open(context, path, name);
                  }),
                act(Icons.chat, 'واتساب', const Color(0xFF25D366), () {
                  Navigator.pop(ctx);
                  FileActions.whatsapp(context, path, name);
                }),
                act(Icons.share, 'مشاركة', const Color(0xFF1565C0), () {
                  Navigator.pop(ctx);
                  FileActions.share(path, name);
                }),
                act(Icons.print, 'طباعة', const Color(0xFF6A1B9A), () {
                  Navigator.pop(ctx);
                  FileActions.printFile(context, path, name);
                }),
              ]),
              if (alreadyOpen) ...[
                const SizedBox(height: 8),
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تم')),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// قائمة المشاركة: واتساب / مشاركة / طباعة
Future<void> showShareSheet(BuildContext context, String path, String name) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const CircleAvatar(
              backgroundColor: Color(0xFF25D366), child: Icon(Icons.chat, color: Colors.white)),
          title: const Text('إرسال على واتساب'),
          onTap: () {
            Navigator.pop(ctx);
            FileActions.whatsapp(context, path, name);
          },
        ),
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.share)),
          title: const Text('مشاركة بتطبيق آخر'),
          subtitle: const Text('بريد، تيليجرام، درايف...'),
          onTap: () {
            Navigator.pop(ctx);
            FileActions.share(path, name);
          },
        ),
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.print)),
          title: const Text('طباعة أو حفظ PDF'),
          onTap: () {
            Navigator.pop(ctx);
            FileActions.printFile(context, path, name);
          },
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
}
