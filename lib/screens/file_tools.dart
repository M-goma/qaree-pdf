// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../editor/page_text.dart';
import '../main.dart';
import '../platform/env.dart';
import '../platform/fs.dart';
import '../services/file_notes.dart';
import '../services/pdf_tools.dart';
import '../services/reminders.dart';
import '../ui/file_actions.dart';

// =====================================================================
// الملاحظات على الملف
// =====================================================================

/// نافذة كتابة/تعديل ملاحظة. تعيد النص، أو '' للحذف، أو null للإلغاء
Future<(String, int)?> editNoteDialog(BuildContext context, {FileNote? note}) {
  final c = TextEditingController(text: note?.text ?? '');
  var color = note?.color ?? FileNotes.colors.first;
  return showDialog<(String, int)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        icon: const Icon(Icons.sticky_note_2_outlined),
        title: Text(note == null ? 'ملاحظة جديدة' : 'الملاحظة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: c,
              autofocus: note == null,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: 'اكتب ملاحظتك...',
                filled: true,
                fillColor: Color(color).withValues(alpha: .35),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final k in FileNotes.colors)
                  GestureDetector(
                    onTap: () => set(() => color = k),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Color(k),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: color == k ? Colors.black87 : Colors.black12,
                          width: color == k ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          if (note != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, ('', color)),
              child: const Text('حذف', style: TextStyle(color: Color(0xFFD32F2F))),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              final t = c.text.trim();
              if (t.isNotEmpty) Navigator.pop(ctx, (t, color));
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    ),
  );
}

/// قائمة ملاحظات الملف + زر «ملاحظة جديدة»
/// تعيد: 'add' لبدء إضافة ملاحظة، أو FileNote للانتقال إليها
Future<Object?> showNotesSheet(BuildContext context, String path) {
  return showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final notes = FileNotes.of(path);
      final scheme = Theme.of(ctx).colorScheme;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .7),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'ملاحظات الملف (${notes.length})',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                if (notes.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'لا توجد ملاحظات بعد.\nأضف ملاحظة لاصقة على أي مكان في الصفحة: تذكير ببند، سؤال، أو شيء ناقص.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.outline, height: 1.7),
                    ),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final n in notes)
                          Card(
                            color: n.colorValue.withValues(alpha: .3),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: n.colorValue,
                                child: Text(
                                  '${n.page}',
                                  style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w800),
                                ),
                              ),
                              title: Text(n.text, maxLines: 3, overflow: TextOverflow.ellipsis),
                              subtitle: Text('صفحة ${n.page}'),
                              onTap: () => Navigator.pop(ctx, n),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => Navigator.pop(ctx, 'add'),
                  icon: const Icon(Icons.add),
                  label: const Text('ملاحظة جديدة'),
                ),
                const SizedBox(height: 6),
                Text(
                  'الملاحظات تظهر داخل التطبيق فقط، ولا تُضاف للملف عند إرساله.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: scheme.outline),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// أيقونة الملاحظة على الصفحة
class NotePin extends StatelessWidget {
  const NotePin({super.key, required this.note});
  final FileNote note;

  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 30,
    decoration: BoxDecoration(
      color: note.colorValue,
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(8),
        topRight: Radius.circular(8),
        bottomLeft: Radius.circular(8),
      ),
      boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2))],
    ),
    child: const Icon(Icons.sticky_note_2, size: 18, color: Colors.black54),
  );
}

// =====================================================================
// التذكير بالملف
// =====================================================================

Future<void> showReminderSheet(BuildContext context, String path, String name) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showModalBottomSheet<(DateTime, String)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _ReminderSheet(path: path, name: name),
  );
  if (result == null) return;
  final ok = await Reminders.add(path: path, name: name, when: result.$1, text: result.$2);
  final w = result.$1;
  String two(int v) => v.toString().padLeft(2, '0');
  final h = w.hour % 12 == 0 ? 12 : w.hour % 12;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        ok
            ? 'سنذكّرك ${_dayLabel(w)} الساعة $h:${two(w.minute)} ${w.hour < 12 ? 'ص' : 'م'}'
            : 'لم يتم الحفظ: اسمح للتطبيق بالإشعارات من إعدادات الموبايل.',
      ),
    ),
  );
}

String _dayLabel(DateTime w) {
  final now = DateTime.now();
  final d = DateTime(w.year, w.month, w.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  if (d == 0) return 'اليوم';
  if (d == 1) return 'غدًا';
  return 'يوم ${w.year}/${w.month}/${w.day}';
}

class _ReminderSheet extends StatefulWidget {
  const _ReminderSheet({required this.path, required this.name});
  final String path, name;
  @override
  State<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<_ReminderSheet> {
  final _text = TextEditingController();
  int _choice = 1;
  DateTime? _custom;
  late List<FileReminder> _existing = Reminders.of(widget.path);

  DateTime _when() {
    final now = DateTime.now();
    final tomorrow9 = DateTime(now.year, now.month, now.day + 1, 9);
    return switch (_choice) {
      0 => now.add(const Duration(hours: 1)),
      1 => tomorrow9,
      2 => DateTime(now.year, now.month, now.day + 7, 9),
      _ => _custom ?? tomorrow9,
    };
  }

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365 * 2)),
      initialDate: now,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    if (t == null) return;
    final dt = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (dt.isBefore(DateTime.now())) return;
    setState(() {
      _custom = dt;
      _choice = 3;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String two(int v) => v.toString().padLeft(2, '0');
    String fmt(DateTime w) {
      final h = w.hour % 12 == 0 ? 12 : w.hour % 12;
      return '${_dayLabel(w)} $h:${two(w.minute)} ${w.hour < 12 ? 'ص' : 'م'}';
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'ذكّرني بهذا الملف',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              widget.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.outline),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, l) in ['بعد ساعة', 'غدًا 9 ص', 'بعد أسبوع'].indexed)
                  ChoiceChip(label: Text(l), selected: _choice == i, onSelected: (_) => setState(() => _choice = i)),
                ChoiceChip(
                  avatar: const Icon(Icons.event, size: 18),
                  label: Text(_custom == null ? 'اختر موعدًا…' : fmt(_custom!)),
                  selected: _choice == 3,
                  onSelected: (_) => _pickCustom(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.edit_note),
                hintText: 'ماذا تريد أن تفعل؟ (مثال: وقّع العقد وأرسله)',
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: () => Navigator.pop(context, (_when(), _text.text.trim())),
              icon: const Icon(Icons.alarm_add),
              label: Text('حفظ التذكير (${fmt(_when())})'),
            ),
            if (_existing.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'تذكيرات هذا الملف',
                style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800),
              ),
              for (final r in _existing)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.alarm),
                  title: Text(fmt(r.when)),
                  subtitle: r.text.isEmpty ? null : Text(r.text),
                  trailing: IconButton(
                    tooltip: 'إلغاء التذكير',
                    icon: const Icon(Icons.alarm_off, color: Color(0xFFD32F2F)),
                    onPressed: () async {
                      await Reminders.cancel(r);
                      setState(() => _existing = Reminders.of(widget.path));
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

// =====================================================================
// تصغير الحجم
// =====================================================================

class CompressScreen extends StatefulWidget {
  const CompressScreen({super.key, required this.path, required this.name});
  final String path, name;
  @override
  State<CompressScreen> createState() => _CompressScreenState();
}

class _CompressScreenState extends State<CompressScreen> {
  CompressLevel _level = CompressLevel.balanced;
  bool _busy = false;
  String _progress = '';
  (String, String, int, int)? _result;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _progress = '';
    });
    try {
      final r = await PdfTools.compress(
        widget.path,
        widget.name,
        _level,
        onProgress: (d, t) {
          if (mounted) setState(() => _progress = 'صفحة $d من $t');
        },
      );
      await prefs.touchRecent(r.$1, r.$2, 1);
      if (mounted) setState(() => _result = r);
    } on PdfToolException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذّر تصغير الملف. قد يكون تالفًا أو محميًا.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = FileActions.sizeLabel(Fs.size(widget.path));
    final r = _result;
    Widget fileBox(String label, String sz, Color c, double w) => Container(
      width: w,
      height: w * 1.25,
      decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(color: c, fontWeight: FontWeight.w900),
          ),
          Text(
            sz,
            style: TextStyle(color: c, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('تصغير حجم الملف')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              fileBox('PDF', size, const Color(0xFFC62828), 86),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Icon(Icons.arrow_back, size: 30)),
              fileBox('PDF', r == null ? '؟' : FileActions.sizeLabel(r.$4), const Color(0xFF2E7D32), 68),
            ],
          ),
          const SizedBox(height: 12),
          if (r != null)
            Text(
              'أصغر ${(100 - r.$4 * 100 / r.$3).round()}%',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Color(0xFF2E7D32)),
            )
          else
            Text(widget.name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 16),
          if (r == null) ...[
            for (final l in CompressLevel.values)
              Card(
                color: _level == l ? const Color(0xFFE8F5E9) : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: _level == l ? const Color(0xFF2E7D32) : scheme.outlineVariant, width: 1.5),
                ),
                child: RadioListTile<CompressLevel>(
                  value: l,
                  groupValue: _level,
                  onChanged: _busy ? null : (v) => setState(() => _level = v!),
                  title: Text(l.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(l.hint),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.info_outline, size: 16, color: scheme.outline),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'الصفحات تتحول لصور مضغوطة، فلن يمكن البحث في النص أو نسخه في الملف المصغّر. الملف الأصلي لا يتغير.',
                    style: TextStyle(fontSize: 12, color: scheme.outline, height: 1.6),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: _busy ? null : _run,
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.compress),
              label: Text(_busy ? 'جارٍ التصغير... $_progress' : 'تصغير وحفظ'),
            ),
          ] else ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () => Navigator.pop(context, (r.$1, r.$2)),
              icon: const Icon(Icons.folder_open),
              label: const Text('فتح الملف المصغّر'),
            ),
            const SizedBox(height: 10),
            if (isComputer)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => FileActions.saveCopy(context, r.$1, r.$2),
                icon: const Icon(Icons.save_alt),
                label: Text(FileActions.saveLabel),
              )
            else
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: const Color(0xFF25D366),
                ),
                onPressed: () => FileActions.whatsapp(context, r.$1, r.$2),
                icon: const Icon(Icons.chat),
                label: const Text('إرسال على واتساب'),
              ),
          ],
        ],
      ),
    );
  }
}

// =====================================================================
// تقسيم الملف
// =====================================================================

/// يعيد مجموعات الصفحات، أو null للإلغاء
Future<List<List<int>>?> showSplitDialog(BuildContext context, int pageCount) {
  final c = TextEditingController();
  var mode = 0; // 0 كل صفحة، 1 كل N صفحات، 2 نطاقات
  var every = 2;
  String? error;
  return showDialog<List<List<int>>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        icon: const Icon(Icons.call_split),
        title: const Text('تقسيم الملف'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('الملف فيه $pageCount صفحات. كل جزء يُحفظ كملف مستقل، والأصل لا يتغير.'),
            const SizedBox(height: 8),
            RadioListTile<int>(
              contentPadding: EdgeInsets.zero,
              value: 0,
              groupValue: mode,
              onChanged: (v) => set(() => mode = v!),
              title: const Text('كل صفحة في ملف'),
            ),
            RadioListTile<int>(
              contentPadding: EdgeInsets.zero,
              value: 1,
              groupValue: mode,
              onChanged: (v) => set(() => mode = v!),
              title: Row(
                children: [
                  const Text('كل '),
                  DropdownButton<int>(
                    value: every,
                    items: [
                      for (final n in [2, 3, 4, 5, 10]) DropdownMenuItem(value: n, child: Text('$n')),
                    ],
                    onChanged: (v) => set(() {
                      every = v!;
                      mode = 1;
                    }),
                  ),
                  const Text(' صفحات في ملف'),
                ],
              ),
            ),
            RadioListTile<int>(
              contentPadding: EdgeInsets.zero,
              value: 2,
              groupValue: mode,
              onChanged: (v) => set(() => mode = v!),
              title: const Text('صفحات محددة'),
            ),
            if (mode == 2)
              TextField(
                controller: c,
                autofocus: true,
                keyboardType: TextInputType.text,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  hintText: 'مثال: 1-3, 5, 7-9',
                  helperText: 'كل جزء مفصول بفاصلة يصبح ملفًا',
                  errorText: error,
                  border: const OutlineInputBorder(),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              List<List<int>>? g;
              if (mode == 0) {
                g = [
                  for (var i = 1; i <= pageCount; i++) [i],
                ];
              } else if (mode == 1) {
                g = [
                  for (var s = 1; s <= pageCount; s += every) [for (var i = s; i < s + every && i <= pageCount; i++) i],
                ];
              } else {
                g = PdfTools.parseRanges(c.text, pageCount);
                if (g == null) {
                  set(() => error = 'اكتب أرقام صفحات من 1 إلى $pageCount');
                  return;
                }
              }
              Navigator.pop(ctx, g);
            },
            child: const Text('تقسيم'),
          ),
        ],
      ),
    ),
  );
}

// =====================================================================
// القراءة بصوت عالٍ
// =====================================================================

/// يقرأ صفحات الملف بصوت الجهاز، صفحة بعد صفحة
class ReadAloud extends ChangeNotifier {
  ReadAloud({required this.document, required this.goToPage});
  final PdfDocument document;
  final Future<void> Function(int page) goToPage;

  final _tts = FlutterTts();
  bool playing = false;
  bool paused = false;
  int page = 1;
  double rate = 0.5;
  String? message;
  int _run = 0; // لإيقاف أي قراءة قديمة

  Future<bool> _prepare() async {
    try {
      await _tts.awaitSpeakCompletion(true);
      final langs = <String>[];
      try {
        final l = await _tts.getLanguages;
        if (l is List) langs.addAll(l.map((e) => '$e'));
      } catch (_) {}
      final ar = langs.firstWhere((l) => l.toLowerCase().startsWith('ar'), orElse: () => '');
      if (langs.isNotEmpty && ar.isEmpty) {
        message = isWindows
            ? 'لا يوجد صوت عربي على الكمبيوتر. أضفه من إعدادات ويندوز: الوقت واللغة ← الكلام.'
            : 'لا يوجد صوت عربي على جهازك. ثبّت «اللغة العربية» من إعدادات تحويل النص إلى كلام.';
        notifyListeners();
        return false;
      }
      await _tts.setLanguage(ar.isEmpty ? 'ar' : ar);
      await _tts.setSpeechRate(rate);
      return true;
    } catch (_) {
      message = 'القراءة بصوت غير متاحة على هذا الجهاز.';
      notifyListeners();
      return false;
    }
  }

  Future<void> start(int fromPage) async {
    await stop();
    if (!await _prepare()) return;
    final run = ++_run;
    playing = true;
    paused = false;
    message = null;
    page = fromPage;
    notifyListeners();
    for (var p = fromPage; p <= document.pages.length && run == _run; p++) {
      page = p;
      notifyListeners();
      if (p != fromPage) await goToPage(p);
      final text = await readablePageText(document.pages[p - 1]);
      if (text.trim().isEmpty) {
        message = 'صفحة $p صورة ولا تحتوي على نص للقراءة';
        notifyListeners();
        continue;
      }
      message = null;
      notifyListeners();
      // نقسم النص لجمل قصيرة حتى يعمل الإيقاف المؤقت بسرعة
      for (final chunk in _chunks(text)) {
        if (run != _run) return;
        while (paused && run == _run) {
          await Future.delayed(const Duration(milliseconds: 200));
        }
        if (run != _run) return;
        await _tts.speak(chunk);
      }
    }
    if (run == _run) {
      playing = false;
      notifyListeners();
    }
  }

  static Iterable<String> _chunks(String text) sync* {
    final parts = text.replaceAll('\n', ' ').split(RegExp(r'(?<=[.!؟?،:؛])\s+'));
    final buf = StringBuffer();
    for (final p in parts) {
      if (buf.length + p.length > 280 && buf.isNotEmpty) {
        yield buf.toString();
        buf.clear();
      }
      buf.write('$p ');
    }
    if (buf.isNotEmpty) yield buf.toString();
  }

  Future<void> togglePause() async {
    paused = !paused;
    if (paused) await _tts.stop();
    notifyListeners();
  }

  Future<void> setRate(double r) async {
    rate = r;
    await _tts.setSpeechRate(r);
    notifyListeners();
  }

  Future<void> stop() async {
    _run++;
    playing = false;
    paused = false;
    try {
      await _tts.stop();
    } catch (_) {}
    notifyListeners();
  }

  @override
  void dispose() {
    _run++;
    _tts.stop();
    super.dispose();
  }
}

/// شريط التحكم في القراءة بصوت
class ReadAloudBar extends StatelessWidget {
  const ReadAloudBar({super.key, required this.r});
  final ReadAloud r;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: r,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      return Material(
        elevation: 10,
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: r.paused || !r.playing ? 'تشغيل' : 'إيقاف مؤقت',
                icon: Icon(r.paused || !r.playing ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 30),
                onPressed: r.playing ? r.togglePause : () => r.start(r.page),
              ),
              IconButton(tooltip: 'إيقاف', icon: const Icon(Icons.stop_rounded), onPressed: r.stop),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  r.message ?? (r.playing ? 'يقرأ صفحة ${r.page}' : 'انتهت القراءة'),
                  maxLines: 2,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              PopupMenuButton<double>(
                tooltip: 'السرعة',
                icon: const Icon(Icons.speed),
                onSelected: r.setRate,
                itemBuilder: (_) => [
                  for (final (v, l) in [(0.35, 'بطيء'), (0.5, 'عادي'), (0.65, 'سريع')])
                    CheckedPopupMenuItem(value: v, checked: r.rate == v, child: Text(l)),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
