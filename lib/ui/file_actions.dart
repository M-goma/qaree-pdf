import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../main.dart';
import '../screens/office_viewer_screen.dart';
import '../screens/text_viewer_screen.dart';
import '../screens/viewer_screen.dart';
import '../platform/env.dart';
import '../platform/fs.dart';
import '../services/doc_kind.dart';
import '../services/file_meta.dart';
import '../services/file_search.dart';
import '../services/reminders.dart';
import 'package:file_picker/file_picker.dart';

/// إجراءات موحّدة على أي ملف: فتح، واتساب، مشاركة، طباعة، إعادة تسمية، معلومات
class FileActions {
  static const _share = MethodChannel('qaree/share');

  /// على الكمبيوتر: يفتح الملف بجانب القائمة بدل شاشة جديدة
  static void Function(String path, String name)? paneOpener;

  static void open(BuildContext context, String path, String name) {
    final pane = paneOpener;
    if (pane != null) {
      Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
      pane(path, name);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screenFor(path, name)));
  }

  /// الشاشة المناسبة لنوع الملف
  static Widget screenFor(String path, String name, {Key? key}) => switch (DocKind.of(name)) {
        DocKind.pdf => ViewerScreen(key: key, path: path, name: name),
        DocKind.text => TextViewerScreen(key: key, path: path, name: name),
        _ => OfficeViewerScreen(key: key, path: path, name: name),
      };

  static Future<void> share(String path, String name) => SharePlus.instance.share(
        ShareParams(files: [XFile(path)], fileNameOverrides: [name]),
      );

  /// على الكمبيوتر: حفظ نسخة من الملف في أي مكان (وفي المتصفح: تنزيل)
  static Future<void> saveCopy(BuildContext context, String path, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: await Fs.read(path),
        dialogTitle: 'حفظ نسخة من الملف',
        mimeType: DocKind.of(name) == DocKind.pdf ? 'application/pdf' : 'application/octet-stream',
      );
      if (uri != null && !isWeb) {
        messenger.showSnackBar(SnackBar(content: Text('تم الحفظ: ${baseName(uri.toFilePath())}')));
      }
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('تعذّر حفظ الملف')));
    }
  }

  /// اسم زر الحفظ على الكمبيوتر
  static String get saveLabel => isWeb ? 'تنزيل' : 'حفظ نسخة';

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
    final bytes = await Fs.read(path);
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
  }

  static String sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes بايت';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} ك.ب';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} م.ب';
  }

  static Future<void> info(BuildContext context, String path, String name) async {
    final exists = Fs.exists(path);
    final kind = DocKind.of(name);
    final modified = Fs.modified(path);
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
              if (exists) _row('الحجم', sizeLabel(Fs.size(path))),
              if (modified != null)
                _row('آخر تعديل',
                    '${modified.year}/${two(modified.month)}/${two(modified.day)} ${two(modified.hour)}:${two(modified.minute)}'),
              _row('المكان', isWeb ? 'داخل متصفحك فقط (لا يُرفع للإنترنت)' : 'داخل التطبيق فقط (لا يُرفع للإنترنت)'),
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
    final dir = dirName(path);
    var target = '$dir/$newName';
    if (Fs.exists(target)) target = '$dir/${safe}_${DateTime.now().millisecondsSinceEpoch}$ext';
    try {
      await Fs.rename(path, target);
      await prefs.renameRecent(path, target, newName);
      await Reminders.moveFile(path, target, newName);
      await FileSearch.forget(path);
      await FileMeta.move(path, target);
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
  final size = Fs.exists(path) ? FileActions.sizeLabel(Fs.size(path)) : '';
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
      return PointerInterceptor(child: SafeArea(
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
                if (isComputer)
                  act(isWeb ? Icons.download : Icons.save_alt, FileActions.saveLabel, const Color(0xFF1565C0), () {
                    Navigator.pop(ctx);
                    FileActions.saveCopy(context, path, name);
                  })
                else ...[
                  act(Icons.chat, 'واتساب', const Color(0xFF25D366), () {
                    Navigator.pop(ctx);
                    FileActions.whatsapp(context, path, name);
                  }),
                  act(Icons.share, 'مشاركة', const Color(0xFF1565C0), () {
                    Navigator.pop(ctx);
                    FileActions.share(path, name);
                  }),
                ],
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
      ));
    },
  );
}

/// قائمة المشاركة: واتساب / مشاركة / طباعة
Future<void> showShareSheet(BuildContext context, String path, String name) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => PointerInterceptor(child: SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (isComputer)
          ListTile(
            leading: CircleAvatar(child: Icon(isWeb ? Icons.download : Icons.save_alt)),
            title: Text(isWeb ? 'تنزيل الملف' : 'حفظ نسخة في الكمبيوتر'),
            subtitle: const Text('ثم أرسله بالبريد أو واتساب ويب'),
            onTap: () {
              Navigator.pop(ctx);
              FileActions.saveCopy(context, path, name);
            },
          ),
        if (!isComputer) ListTile(
          leading: const CircleAvatar(
              backgroundColor: Color(0xFF25D366), child: Icon(Icons.chat, color: Colors.white)),
          title: const Text('إرسال على واتساب'),
          onTap: () {
            Navigator.pop(ctx);
            FileActions.whatsapp(context, path, name);
          },
        ),
        if (!isComputer) ListTile(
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
    )),
  );
}
