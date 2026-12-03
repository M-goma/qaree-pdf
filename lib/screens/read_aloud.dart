import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../main.dart';
import '../platform/env.dart';
import '../services/pdf_convert.dart';

/// صوت عربي متاح على الجهاز
class TtsVoice {
  TtsVoice(this.name, this.locale, this.quality, this.network);
  final String name, locale, quality;
  final bool network;

  int get score =>
      const {'very high': 5, 'high': 4, 'normal': 3, 'unknown': 2, 'low': 1, 'very low': 0}[quality] ?? 2;
}

/// يقرأ الملف بصوت الجهاز: فقرة بعد فقرة، بأفضل صوت عربي متاح
class ReadAloud extends ChangeNotifier {
  ReadAloud({required this.document, required this.goToPage});
  final PdfDocument document;
  final Future<void> Function(int page) goToPage;

  final _tts = FlutterTts();
  bool playing = false;
  bool paused = false;
  int page = 1;
  double speed = 1.0; // 0.8 بطيء، 1 عادي، 1.25 سريع
  String? message;
  String? current; // الجملة التي تُقرأ الآن
  List<TtsVoice> voices = [];
  TtsVoice? voice;
  int _run = 0;
  bool _ready = false;

  /// السرعة «العادية» تختلف بين الأنظمة: 0.5 على أندرويد، و1.0 على ويندوز والمتصفح
  double get _rate => (isAndroid ? 0.5 : 1.0) * speed;

  Future<bool> _prepare() async {
    if (_ready) return true;
    try {
      await _tts.awaitSpeakCompletion(true);
      final list = <TtsVoice>[];
      try {
        final v = await _tts.getVoices;
        if (v is List) {
          for (final m in v) {
            if (m is! Map) continue;
            final locale = '${m['locale'] ?? ''}';
            if (!locale.toLowerCase().startsWith('ar')) continue;
            list.add(TtsVoice('${m['name']}', locale, '${m['quality'] ?? 'unknown'}', '${m['network_required']}' == '1'));
          }
        }
      } catch (_) {}
      // الأفضل أولًا: أعلى جودة، ثم الأصوات التي تعمل بدون إنترنت
      list.sort((a, b) => b.score != a.score ? b.score - a.score : (a.network ? 1 : 0) - (b.network ? 1 : 0));
      voices = list;
      if (list.isEmpty) {
        // بعض المحركات لا تعرض قائمة الأصوات؛ نجرّب اللغة العربية مباشرة
        final ok = await _tts.isLanguageAvailable('ar');
        if (ok != true) {
          message = isWindows
              ? 'لا يوجد صوت عربي على الكمبيوتر. أضفه من إعدادات ويندوز: الوقت واللغة ← الكلام ← إضافة أصوات.'
              : 'لا يوجد صوت عربي على جهازك. افتح إعدادات الموبايل ← تحويل النص إلى كلام ← محرك Google ← تثبيت البيانات الصوتية ← العربية.';
          notifyListeners();
          return false;
        }
        await _tts.setLanguage('ar');
      } else {
        final saved = prefs.rawList('tts_voice');
        voice = list.firstWhere((v) => saved.isNotEmpty && v.name == saved.first, orElse: () => list.first);
        await _applyVoice();
      }
      await _tts.setSpeechRate(_rate);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      _ready = true;
      return true;
    } catch (_) {
      message = 'القراءة بصوت غير متاحة على هذا الجهاز.';
      notifyListeners();
      return false;
    }
  }

  Future<void> _applyVoice() async {
    final v = voice;
    if (v == null) return;
    await _tts.setLanguage(v.locale);
    await _tts.setVoice({'name': v.name, 'locale': v.locale});
  }

  Future<void> chooseVoice(TtsVoice v) async {
    voice = v;
    await prefs.setRawList('tts_voice', [v.name]);
    await _applyVoice();
    notifyListeners();
    if (playing) await start(page);
  }

  /// يجرّب الصوت بجملة قصيرة
  Future<void> preview(TtsVoice v) async {
    await stop();
    voice = v;
    await _applyVoice();
    await _tts.setSpeechRate(_rate);
    await _tts.speak('مرحبًا، هذا مثال للقراءة بصوت عالٍ في تطبيق قارئ الملفات.');
  }

  Future<void> start(int fromPage) async {
    await stop();
    if (!await _prepare()) return;
    final run = ++_run;
    playing = true;
    paused = false;
    message = null;
    notifyListeners();
    for (var p = fromPage; p <= document.pages.length && run == _run; p++) {
      page = p;
      notifyListeners();
      if (p != fromPage) await goToPage(p);
      final items = await _pageItems(document.pages[p - 1]);
      if (items.isEmpty) {
        message = 'صفحة $p صورة ولا تحتوي على نص للقراءة';
        notifyListeners();
        continue;
      }
      message = null;
      for (final it in items) {
        if (run != _run) return;
        while (paused && run == _run) {
          await Future.delayed(const Duration(milliseconds: 200));
        }
        if (run != _run) return;
        current = it;
        notifyListeners();
        await _tts.speak(it);
      }
    }
    if (run == _run) {
      playing = false;
      current = null;
      notifyListeners();
    }
  }

  /// نص الصفحة مرتبًا: عنوان، ثم فقرات — كل فقرة تُقرأ وحدها بوقفة طبيعية
  static Future<List<String>> _pageItems(PdfPage page) async {
    final c = await PdfConvert.extract(page);
    final out = <String>[];
    for (final b in c.blocks) {
      final t = clean(b.text);
      if (t.isEmpty) continue;
      // الفقرات الطويلة تُقسم على الجمل (حد المحرك حوالي 4000 حرف)
      if (t.length <= 900) {
        out.add(t);
      } else {
        final buf = StringBuffer();
        for (final s in t.split(RegExp(r'(?<=[.!؟?؛])\s+'))) {
          if (buf.length + s.length > 900 && buf.isNotEmpty) {
            out.add(buf.toString().trim());
            buf.clear();
          }
          buf.write('$s ');
        }
        if (buf.isNotEmpty) out.add(buf.toString().trim());
      }
    }
    return out;
  }

  /// تنظيف النص قبل نطقه: رموز الزينة، خطوط التنقيط، أرقام الصفحات المنفردة، التطويل
  static String clean(String s) {
    var t = s
        .replaceAll('ـ', '') // تطويل
        .replaceAll(RegExp(r'[•●▪■◦►▶✓✔✗✘☐☑★☆※]'), ' ')
        .replaceAll(RegExp(r'[._\-–—=~*]{3,}'), ' ') // خطوط التنقيط والفواصل
        .replaceAll(RegExp(r'[|«»"“”()\[\]{}<>]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (RegExp(r'^[\d٠-٩\s/\-]+$').hasMatch(t)) return ''; // رقم صفحة وحده
    return t;
  }

  Future<void> togglePause() async {
    paused = !paused;
    if (paused) await _tts.stop();
    notifyListeners();
  }

  Future<void> setSpeed(double s) async {
    speed = s;
    await _tts.setSpeechRate(_rate);
    notifyListeners();
  }

  Future<void> stop() async {
    _run++;
    playing = false;
    paused = false;
    current = null;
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

  Future<void> _pickVoice(BuildContext context) async {
    if (r.voices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('محرك النطق لا يعرض قائمة أصوات. يمكنك تغيير الصوت من إعدادات تحويل النص إلى كلام في جهازك.')));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .7),
          child: ListenableBuilder(
            listenable: r,
            builder: (ctx, _) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
              Text('اختر الصوت', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('اضغط ▶ لتجربة الصوت، ثم اختر الأوضح لك.',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.outline, fontSize: 12)),
              const SizedBox(height: 8),
              for (final (i, v) in r.voices.indexed)
                Card(
                  color: r.voice?.name == v.name ? Theme.of(ctx).colorScheme.primaryContainer : null,
                  child: ListTile(
                    leading: IconButton(
                      tooltip: 'تجربة',
                      icon: const Icon(Icons.play_circle_outline),
                      onPressed: () => r.preview(v),
                    ),
                    title: Text('صوت ${i + 1}${i == 0 ? ' (الأفضل جودة)' : ''}'),
                    subtitle: Text([
                      {'very high': 'جودة ممتازة', 'high': 'جودة عالية', 'normal': 'جودة عادية'}[v.quality] ?? 'جودة غير معروفة',
                      if (v.network) 'يحتاج إنترنت',
                      v.locale,
                    ].join(' • ')),
                    trailing: r.voice?.name == v.name ? const Icon(Icons.check) : null,
                    onTap: () {
                      Navigator.pop(ctx);
                      r.chooseVoice(v);
                    },
                  ),
                ),
              if (isAndroid)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'لصوت أوضح: إعدادات الموبايل ← تحويل النص إلى كلام ← محرك Google ← تثبيت البيانات الصوتية ← العربية، واختر الصوت عالي الجودة.',
                    style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.outline, height: 1.7),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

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
              padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: r.paused || !r.playing ? 'تشغيل' : 'إيقاف مؤقت',
                    icon: Icon(r.paused || !r.playing ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 30),
                    onPressed: r.playing ? r.togglePause : () => r.start(r.page),
                  ),
                  IconButton(tooltip: 'إيقاف', icon: const Icon(Icons.stop_rounded), onPressed: r.stop),
                  Flexible(
                    child: Text(
                      r.message ?? (r.playing ? 'يقرأ صفحة ${r.page}' : 'اضغط ▶ للقراءة'),
                      maxLines: 2,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  IconButton(
                    tooltip: 'الصوت',
                    icon: const Icon(Icons.record_voice_over_outlined),
                    onPressed: () => _pickVoice(context),
                  ),
                  PopupMenuButton<double>(
                    tooltip: 'السرعة',
                    icon: const Icon(Icons.speed),
                    onSelected: r.setSpeed,
                    itemBuilder: (_) => [
                      for (final (v, l) in [(0.8, 'بطيء'), (1.0, 'عادي'), (1.25, 'سريع'), (1.5, 'أسرع')])
                        CheckedPopupMenuItem(value: v, checked: r.speed == v, child: Text(l)),
                    ],
                  ),
                ]),
                if (r.current != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                    child: Text(
                      r.current!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: scheme.onPrimaryContainer.withValues(alpha: .75)),
                    ),
                  ),
              ]),
            ),
          );
        },
      );
}
