import 'dart:convert';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import '../editor/page_text.dart';
import '../platform/env.dart';
import '../platform/fs.dart';
import '../platform/pdf_source.dart';
import 'local_library.dart';
import 'pdf_tools.dart';

/// صيغ التحويل من PDF
enum ConvertFormat {
  word('Word', 'docx', 'للتعديل في وورد'),
  markdown('Markdown', 'md', 'للمواقع والملاحظات'),
  latex('LaTeX', 'tex', 'للأبحاث والرسائل'),
  text('نص فقط', 'txt', 'أخف ملف');

  const ConvertFormat(this.label, this.ext, this.hint);
  final String label, ext, hint;
}

/// شكل ملف وورد الناتج
enum WordMode {
  editable('نص قابل للتعديل (مقترح)',
      'العناوين والفقرات والقوائم تصبح نصًا تعدّله في وورد. الجداول المعقدة قد تتحول لنص.'),
  image('مطابق للشكل', 'كل صفحة كما هي تمامًا داخل وورد، لكن كصورة (لا يمكن تعديل الكلام).'),
  both('الاثنان معًا', 'النص للتعديل، وتحته صورة الصفحة للمقارنة.');

  const WordMode(this.label, this.hint);
  final String label, hint;
}

enum BlockType { heading1, heading2, paragraph, bullet }

/// جزء من محتوى الصفحة بعد فهم شكله
class Block {
  Block(this.type, this.text, {required this.rtl});
  final BlockType type;
  String text;
  final bool rtl;
}

class PageContent {
  PageContent(this.blocks);
  final List<Block> blocks;
  bool get isEmpty => blocks.isEmpty;
}

class ConvertResult {
  ConvertResult(this.path, this.name, this.preview, this.emptyPages, this.pageCount);
  final String path, name, preview;
  final int emptyPages; // صفحات بدون نص (ممسوحة ضوئيًا)
  final int pageCount;
}

/// التحويل من PDF إلى Word وMarkdown وLaTeX ونص — بدون إنترنت
class PdfConvert {
  static final _arabicLetter = RegExp(r'[\u0621-\u065F\u0670-\u06D3\u0640]');
  static final _bulletStart = RegExp(r'^\s*([•●▪■◦\-–*]|\d{1,2}[\.\)\-]|[٠-٩]{1,2}[\.\)\-])\s+');

  static Future<ConvertResult> convert(
    String sourcePath,
    String name,
    ConvertFormat format, {
    WordMode mode = WordMode.editable,
    void Function(int done, int total)? onProgress,
  }) async {
    final doc = await openPdf(sourcePath);
    try {
      final total = doc.pages.length;
      final pages = <PageContent>[];
      final images = <Uint8List?>[];
      var empty = 0;
      for (var i = 0; i < total; i++) {
        final page = doc.pages[i];
        final content = format == ConvertFormat.word && mode == WordMode.image
            ? PageContent([])
            : await extract(page);
        if (content.isEmpty && !(format == ConvertFormat.word && mode == WordMode.image)) empty++;
        pages.add(content);
        // صور الصفحات: لوضع «مطابق للشكل»، أو لأي صفحة ممسوحة ضوئيًا داخل وورد
        final needImage = format == ConvertFormat.word && (mode != WordMode.editable || content.isEmpty);
        images.add(needImage ? await _pageJpeg(page) : null);
        onProgress?.call(i + 1, total);
      }
      if (empty == total && format != ConvertFormat.word) {
        throw PdfToolException(
            'الملف ممسوح ضوئيًا (صور) ولا يحتوي نصًا. حوّله إلى Word بوضع «مطابق للشكل» بدلًا من ذلك.');
      }
      final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
      final out = await LocalLibrary.newPath('$base.${format.ext}');
      final Uint8List bytes;
      switch (format) {
        case ConvertFormat.word:
          bytes = await compute(_buildDocx, (pages, images, mode == WordMode.both));
        case ConvertFormat.markdown:
          bytes = Uint8List.fromList(utf8.encode(toMarkdown(pages)));
        case ConvertFormat.latex:
          bytes = Uint8List.fromList(utf8.encode(toLatex(pages, title: base)));
        case ConvertFormat.text:
          bytes = Uint8List.fromList(utf8.encode(toText(pages)));
      }
      await Fs.write(out, bytes);
      final preview = format == ConvertFormat.word
          ? toText(pages)
          : format == ConvertFormat.markdown
              ? toMarkdown(pages)
              : format == ConvertFormat.latex
                  ? toLatex(pages, title: base)
                  : toText(pages);
      return ConvertResult(out, baseName(out), preview.substring(0, math.min(preview.length, 900)), empty, total);
    } finally {
      await doc.dispose();
    }
  }

  // ------------------------------------------------------------------
  // فهم محتوى الصفحة: أسطر ← فقرات وعناوين وقوائم
  // ------------------------------------------------------------------

  static Future<PageContent> extract(PdfPage page) async {
    final PdfPageText t;
    try {
      t = await page.loadStructuredText();
    } catch (_) {
      return PageContent([]);
    }
    final s = t.fullText;
    final rects = t.charRects;
    final lines = <_Line>[];
    var start = 0;
    for (var i = 0; i <= s.length; i++) {
      if (i == s.length || s[i] == '\n' || s[i] == '\r') {
        if (i > start) {
          final l = _makeLine(s, rects, start, i);
          if (l != null) lines.add(l);
        }
        start = i + 1;
      }
    }
    if (lines.isEmpty) return PageContent([]);

    // الحجم الشائع للخط = حجم الفقرات العادية
    final heights = lines.map((l) => l.height).toList()..sort();
    final body = heights[heights.length ~/ 2];

    // العنوان الرئيسي = أكبر خط في الصفحة (لو واضح)، وباقي الخطوط الكبيرة عناوين فرعية
    final maxRatio = lines.map((l) => l.height / body).reduce(math.max);
    final h1Min = math.max(1.5, maxRatio * 0.9);

    final blocks = <Block>[];
    _Line? prev;
    for (final l in lines) {
      final text = l.text.trim();
      if (text.isEmpty) continue;
      final ratio = l.height / body;
      final bullet = _bulletStart.firstMatch(text);
      BlockType type;
      if (ratio >= h1Min && text.length < 120) {
        type = BlockType.heading1;
      } else if (ratio >= 1.18 && text.length < 140) {
        type = BlockType.heading2;
      } else if (bullet != null) {
        type = BlockType.bullet;
      } else {
        type = BlockType.paragraph;
      }
      final clean = type == BlockType.bullet ? text.substring(bullet!.end).trim() : text;
      final last = blocks.isEmpty ? null : blocks.last;
      // نكمل نفس الفقرة لو السطر قريب وبنفس الحجم
      final gap = prev == null ? 999.0 : (prev.bottom - l.top);
      final sameSize = prev != null && (l.height - prev.height).abs() < body * 0.2;
      if (last != null &&
          type == BlockType.paragraph &&
          (last.type == BlockType.paragraph || last.type == BlockType.bullet) &&
          sameSize &&
          gap < body * 1.5) {
        last.text = '${last.text} $clean';
      } else if (last != null && type == last.type && type != BlockType.paragraph && type != BlockType.bullet &&
          gap < body * 0.6) {
        last.text = '${last.text} $clean'; // عنوان على سطرين
      } else {
        blocks.add(Block(type, clean, rtl: _arabicLetter.hasMatch(clean)));
      }
      prev = l;
    }
    return PageContent(blocks);
  }

  static _Line? _makeLine(String s, List<PdfRect> rects, int a, int b) {
    double top = -1e9, bottom = 1e9, hSum = 0;
    var n = 0;
    for (var i = a; i < b && i < rects.length; i++) {
      final r = rects[i];
      final h = r.top - r.bottom;
      if (h <= 0 || s[i].trim().isEmpty) continue;
      top = math.max(top, r.top);
      bottom = math.min(bottom, r.bottom);
      hSum += h;
      n++;
    }
    if (n == 0) return null;
    var text = _readable(s, rects, a, b);
    if (_arabicLetter.hasMatch(text)) {
      // علامات الترقيم في آخر السطر العربي تأتي أحيانًا في مكان خاطئ: «عام .2027» ← «عام 2027.»
      text = text.replaceAllMapped(RegExp(r'\s([.،:!؟])(\d[\d/.,-]*)\s*$'), (m) => ' ${m[2]}${m[1]}');
      text = text.replaceAllMapped(RegExp(r'^\s*([.،:!؟])\s*(.+)$'), (m) => '${m[2]}${m[1]}');
    }
    return _Line(text, hSum / n, top, bottom);
  }

  /// يصحح الكلمات العربية المخزّنة مقلوبة (بترتيب الرسم) اعتمادًا على أماكن الحروف
  static String _readable(String s, List<PdfRect> rects, int a, int b) {
    final out = StringBuffer();
    var i = a;
    while (i < b) {
      if (!_arabicLetter.hasMatch(s[i])) {
        out.write(s[i]);
        i++;
        continue;
      }
      var j = i;
      while (j < b && _arabicLetter.hasMatch(s[j])) {
        j++;
      }
      var word = s.substring(i, j);
      if (j - i >= 2 && j - 1 < rects.length) {
        final ra = rects[i], rb = rects[j - 1];
        final rev = (ra.left + ra.right) / 2 < (rb.left + rb.right) / 2 - 0.5;
        final idx = [for (var k = i; k < j; k++) k];
        final order = rev ? idx.reversed.toList() : idx;
        word = fixLamAlef([for (final k in order) s[k]], [for (final k in order) (rects[k].left + rects[k].right) / 2],
            [for (final k in order) rects[k].right - rects[k].left]);
      }
      out.write(word);
      i = j;
    }
    return out.toString();
  }

  static Future<Uint8List?> _pageJpeg(PdfPage page) async {
    const scale = 2.0;
    final w = (page.width * scale).round(), h = (page.height * scale).round();
    final r = await page.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xFFFFFFFF);
    if (r == null) return null;
    final bgra = Uint8List.fromList(r.pixels);
    r.dispose();
    return compute(_jpeg, (bgra, w, h));
  }

  static Uint8List _jpeg((Uint8List, int, int) a) {
    final im = img.Image.fromBytes(width: a.$2, height: a.$3, bytes: a.$1.buffer, numChannels: 4, order: img.ChannelOrder.bgra);
    return img.encodeJpg(im, quality: 80);
  }

  // ------------------------------------------------------------------
  // الكتّاب: نص، Markdown، LaTeX، Word
  // ------------------------------------------------------------------

  static String toText(List<PageContent> pages) => pages
      .where((p) => !p.isEmpty)
      .map((p) => p.blocks.map((b) => b.type == BlockType.bullet ? '• ${b.text}' : b.text).join('\n\n'))
      .join('\n\n');

  static String toMarkdown(List<PageContent> pages) {
    final out = StringBuffer();
    for (final p in pages) {
      for (final b in p.blocks) {
        final t = b.text.replaceAllMapped(RegExp(r'([\\`*_{}\[\]<>|])'), (m) => '\\${m[1]}');
        switch (b.type) {
          case BlockType.heading1:
            out.writeln('# $t\n');
          case BlockType.heading2:
            out.writeln('## $t\n');
          case BlockType.bullet:
            out.writeln('- $t');
          case BlockType.paragraph:
            out.writeln('$t\n');
        }
      }
    }
    return out.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  static String _tex(String s) => s
      .replaceAll('\\', r'\textbackslash{}')
      .replaceAllMapped(RegExp(r'([&%$#_{}])'), (m) => '\\${m[1]}')
      .replaceAll('~', r'\textasciitilde{}')
      .replaceAll('^', r'\textasciicircum{}');

  static String toLatex(List<PageContent> pages, {required String title}) {
    final arabic = pages.any((p) => p.blocks.any((b) => b.rtl));
    final out = StringBuffer()
      ..writeln('% تم التحويل بواسطة «قارئ الملفات». جمّع الملف بـ XeLaTeX (على Overleaf: Menu ← Compiler ← XeLaTeX)')
      ..writeln(r'\documentclass[12pt,a4paper]{article}')
      ..writeln(r'\usepackage{fontspec}')
      ..writeln(r'\usepackage{polyglossia}');
    if (arabic) {
      out
        ..writeln(r'\setmainlanguage{arabic}')
        ..writeln(r'\setotherlanguage{english}')
        ..writeln(r'\newfontfamily\arabicfont[Script=Arabic]{Amiri}')
        ..writeln(r'\setmainfont{Amiri}');
    } else {
      out.writeln(r'\setmainlanguage{english}');
    }
    out
      ..writeln(r'\usepackage[margin=2.5cm]{geometry}')
      ..writeln()
      ..writeln(r'\begin{document}')
      ..writeln();
    var inList = false;
    for (final p in pages) {
      for (final b in p.blocks) {
        final t = _tex(b.text);
        if (b.type != BlockType.bullet && inList) {
          out.writeln(r'\end{itemize}');
          inList = false;
        }
        switch (b.type) {
          case BlockType.heading1:
            out.writeln('\\section*{$t}\n');
          case BlockType.heading2:
            out.writeln('\\subsection*{$t}\n');
          case BlockType.bullet:
            if (!inList) {
              out.writeln(r'\begin{itemize}');
              inList = true;
            }
            out.writeln('  \\item $t');
          case BlockType.paragraph:
            out.writeln('$t\n');
        }
      }
    }
    if (inList) out.writeln(r'\end{itemize}');
    out.writeln(r'\end{document}');
    return out.toString();
  }
}

class _Line {
  _Line(this.text, this.height, this.top, this.bottom);
  final String text;
  final double height, top, bottom;
}

// ----------------------------------------------------------------------
// ملف Word (docx) مبني يدويًا: ملف مضغوط فيه XML
// ----------------------------------------------------------------------

String _x(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

Uint8List _buildDocx((List<PageContent>, List<Uint8List?>, bool) args) {
  final (pages, images, both) = args;
  final body = StringBuffer();
  final rels = StringBuffer();
  var imgId = 0;

  String para(Block b) {
    final style = switch (b.type) {
      BlockType.heading1 => 'Heading1',
      BlockType.heading2 => 'Heading2',
      BlockType.bullet => 'ListParagraph',
      BlockType.paragraph => 'Normal',
    };
    final text = b.type == BlockType.bullet ? '•  ${b.text}' : b.text;
    final bidi = b.rtl ? '<w:bidi/><w:jc w:val="right"/>' : '';
    final rtl = b.rtl ? '<w:rtl/>' : '';
    return '<w:p><w:pPr><w:pStyle w:val="$style"/>$bidi</w:pPr>'
        '<w:r><w:rPr>$rtl</w:rPr><w:t xml:space="preserve">${_x(text)}</w:t></w:r></w:p>';
  }

  String picture(int id, int w, int h) {
    // عرض الصورة بعرض الصفحة (16 سم) مع الحفاظ على النسبة
    const cx = 5760000; // EMU
    final cy = (cx * h / w).round();
    return '<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:drawing>'
        '<wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="$cx" cy="$cy"/>'
        '<wp:docPr id="$id" name="page$id"/>'
        '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
        '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:nvPicPr><pic:cNvPr id="$id" name="page$id.jpg"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="rImg$id"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
        '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';
  }

  final archive = Archive();
  for (var i = 0; i < pages.length; i++) {
    if (i > 0) body.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
    for (final b in pages[i].blocks) {
      body.write(para(b));
    }
    final jpg = images[i];
    if (jpg != null && (pages[i].isEmpty || both || pages[i].blocks.isEmpty)) {
      final dim = img.decodeJpg(jpg);
      imgId++;
      archive.add(ArchiveFile.bytes('word/media/page$imgId.jpg', jpg));
      rels.write('<Relationship Id="rImg$imgId" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
          'Target="media/page$imgId.jpg"/>');
      body.write(picture(imgId, dim?.width ?? 1000, dim?.height ?? 1414));
    }
  }

  void add(String name, String content) => archive.add(ArchiveFile.bytes(name, utf8.encode(content)));
  add('[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="jpg" ContentType="image/jpeg"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
      '</Types>');
  add('_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
      '</Relationships>');
  add('docProps/core.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:creator>قارئ الملفات</dc:creator></cp:coreProperties>');
  add('word/_rels/document.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '$rels</Relationships>');
  add('word/styles.xml', _stylesXml);
  add('word/document.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">'
      '<w:body>$body'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="567" w:footer="567" w:gutter="0"/>'
      '</w:sectPr></w:body></w:document>');
  return ZipEncoder().encodeBytes(archive);
}

const _stylesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:docDefaults><w:rPrDefault><w:rPr>'
    '<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Arial"/><w:sz w:val="24"/><w:szCs w:val="24"/>'
    '<w:lang w:val="en-US" w:bidi="ar-EG"/></w:rPr></w:rPrDefault>'
    '<w:pPrDefault><w:pPr><w:spacing w:after="160" w:line="300" w:lineRule="auto"/></w:pPr></w:pPrDefault>'
    '</w:docDefaults>'
    '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>'
    '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>'
    '<w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="360" w:after="160"/><w:outlineLvl w:val="0"/></w:pPr>'
    '<w:rPr><w:b/><w:bCs/><w:color w:val="1E5BB8"/><w:sz w:val="36"/><w:szCs w:val="36"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/>'
    '<w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="120"/><w:outlineLvl w:val="1"/></w:pPr>'
    '<w:rPr><w:b/><w:bCs/><w:color w:val="2E4A7D"/><w:sz w:val="28"/><w:szCs w:val="28"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="ListParagraph"><w:name w:val="List Paragraph"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:ind w:left="360" w:right="360"/><w:spacing w:after="60"/></w:pPr></w:style>'
    '</w:styles>';
