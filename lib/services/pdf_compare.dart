import '../platform/pdf_source.dart';
import 'pdf_convert.dart';

enum DiffKind { same, added, removed, changed }

/// جزء من كلمة بعد المقارنة: -1 محذوف، 0 كما هو، 1 مضاف
class WordDiff {
  WordDiff(this.text, this.op);
  final String text;
  final int op;
}

class DiffEntry {
  DiffEntry(this.kind, {this.text = '', this.words = const [], this.page = 0});
  final DiffKind kind;
  final String text;
  final List<WordDiff> words; // للفقرات المعدّلة
  final int page; // صفحة الفقرة في النسخة الجديدة (أو القديمة لو محذوفة)
}

class CompareResult {
  CompareResult(this.entries);
  final List<DiffEntry> entries;
  int count(DiffKind k) => entries.where((e) => e.kind == k).length;
  bool get identical => entries.every((e) => e.kind == DiffKind.same);
}

/// مقارنة نص نسختين من ملف PDF: الفقرات المضافة والمحذوفة والمعدّلة، والكلمات التي تغيّرت
class PdfCompare {
  static Future<List<(String, int)>> _paragraphs(String path) async {
    final d = await openPdf(path);
    try {
      final out = <(String, int)>[];
      for (var i = 0; i < d.pages.length; i++) {
        final c = await PdfConvert.extract(d.pages[i]);
        for (final b in c.blocks) {
          final t = b.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (t.isNotEmpty) out.add((t, i + 1));
        }
      }
      return out;
    } finally {
      await d.dispose();
    }
  }

  static Future<CompareResult> compare(String oldPath, String newPath) async {
    final a = await _paragraphs(oldPath), b = await _paragraphs(newPath);
    return CompareResult(diffParagraphs(a, b));
  }

  /// مقارنة على مستوى الفقرات ثم الكلمات داخل الفقرات المتقابلة
  static List<DiffEntry> diffParagraphs(List<(String, int)> a, List<(String, int)> b) {
    final ops = _lcs(a.map((e) => e.$1).toList(), b.map((e) => e.$1).toList());
    final out = <DiffEntry>[];
    var i = 0, j = 0;
    final removed = <(String, int)>[], added = <(String, int)>[];
    void flush() {
      // نقابل المحذوف بالمضاف بالترتيب: لو متشابهين تُعرض كفقرة معدّلة
      final n = removed.length < added.length ? removed.length : added.length;
      for (var k = 0; k < n; k++) {
        final w = diffWords(removed[k].$1, added[k].$1);
        final same = w.where((x) => x.op == 0).fold<int>(0, (s, x) => s + x.text.length);
        final total = removed[k].$1.length + added[k].$1.length;
        if (total > 0 && same * 2 / total > 0.35) {
          out.add(DiffEntry(DiffKind.changed, words: w, page: added[k].$2));
        } else {
          out.add(DiffEntry(DiffKind.removed, text: removed[k].$1, page: removed[k].$2));
          out.add(DiffEntry(DiffKind.added, text: added[k].$1, page: added[k].$2));
        }
      }
      for (final r in removed.skip(n)) {
        out.add(DiffEntry(DiffKind.removed, text: r.$1, page: r.$2));
      }
      for (final r in added.skip(n)) {
        out.add(DiffEntry(DiffKind.added, text: r.$1, page: r.$2));
      }
      removed.clear();
      added.clear();
    }

    for (final op in ops) {
      switch (op) {
        case 0:
          flush();
          out.add(DiffEntry(DiffKind.same, text: b[j].$1, page: b[j].$2));
          i++;
          j++;
        case -1:
          removed.add(a[i++]);
        case 1:
          added.add(b[j++]);
      }
    }
    flush();
    return out;
  }

  static List<WordDiff> diffWords(String x, String y) {
    final a = x.split(' '), b = y.split(' ');
    final ops = _lcs(a, b);
    final out = <WordDiff>[];
    var i = 0, j = 0;
    for (final op in ops) {
      final w = op == -1 ? a[i++] : (op == 1 ? b[j++] : (i++ >= 0 ? b[j++] : ''));
      if (out.isNotEmpty && out.last.op == op) {
        out[out.length - 1] = WordDiff('${out.last.text} $w', op);
      } else {
        out.add(WordDiff(w, op));
      }
    }
    return out;
  }

  /// أطول تتابع مشترك: يعيد قائمة عمليات (0 مشترك، -1 من الأول فقط، 1 من الثاني فقط)
  static List<int> _lcs(List<String> a, List<String> b) {
    final n = a.length, m = b.length;
    // نتجاوز البدايات والنهايات المتطابقة لتقليل الحساب
    var pre = 0;
    while (pre < n && pre < m && a[pre] == b[pre]) {
      pre++;
    }
    var suf = 0;
    while (suf < n - pre && suf < m - pre && a[n - 1 - suf] == b[m - 1 - suf]) {
      suf++;
    }
    final aa = a.sublist(pre, n - suf), bb = b.sublist(pre, m - suf);
    final p = aa.length, q = bb.length;
    final ops = <int>[for (var k = 0; k < pre; k++) 0];
    if (p * q > 4000000) {
      // ملف ضخم جدًا: نكتفي بعرضه كحذف ثم إضافة
      ops.addAll([for (var k = 0; k < p; k++) -1, for (var k = 0; k < q; k++) 1]);
    } else {
      final t = List.generate(p + 1, (_) => List<int>.filled(q + 1, 0));
      for (var x = p - 1; x >= 0; x--) {
        for (var y = q - 1; y >= 0; y--) {
          t[x][y] = aa[x] == bb[y] ? t[x + 1][y + 1] + 1 : (t[x + 1][y] >= t[x][y + 1] ? t[x + 1][y] : t[x][y + 1]);
        }
      }
      var x = 0, y = 0;
      while (x < p && y < q) {
        if (aa[x] == bb[y]) {
          ops.add(0);
          x++;
          y++;
        } else if (t[x + 1][y] >= t[x][y + 1]) {
          ops.add(-1);
          x++;
        } else {
          ops.add(1);
          y++;
        }
      }
      while (x++ < p) {
        ops.add(-1);
      }
      while (y++ < q) {
        ops.add(1);
      }
    }
    ops.addAll([for (var k = 0; k < suf; k++) 0]);
    return ops;
  }
}
