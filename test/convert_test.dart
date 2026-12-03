import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/services/pdf_convert.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('conv');
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    prefs = await AppPrefs.load();
  });

  testWidgets('Arabic PDF becomes readable Markdown with headings', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final r = await PdfConvert.convert('assets/sample/sample.pdf', 'دليل.pdf', ConvertFormat.markdown);
      final md = File(r.path).readAsStringSync();
      // ignore: avoid_print
      print(md.substring(0, md.length.clamp(0, 700)));
      expect(md, contains('# دليل سياسات الموارد البشرية 2027'));
      expect(md, contains('الموظفين'));
      expect(md, isNot(contains('نيفظوملا')));
      expect(r.name, 'دليل.md');
    });
  });

  testWidgets('Word file is a valid docx in all three modes', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      for (final m in WordMode.values) {
        final r = await PdfConvert.convert('assets/sample/sample.pdf', 'دليل.pdf', ConvertFormat.word, mode: m);
        final zip = ZipDecoder().decodeBytes(File(r.path).readAsBytesSync());
        final names = zip.files.map((f) => f.name).toSet();
        expect(names, containsAll(['[Content_Types].xml', 'word/document.xml', 'word/styles.xml']));
        for (final f in zip.files.where((f) => f.name.endsWith('.xml') || f.name.endsWith('.rels'))) {
          XmlDocument.parse(String.fromCharCodes(f.content).isEmpty ? '<a/>' : utf8Decode(f.content));
        }
        final docXml = utf8Decode(zip.findFile('word/document.xml')!.content);
        final images = names.where((n) => n.startsWith('word/media/')).length;
        if (m == WordMode.editable) {
          expect(images, 0);
          expect(docXml, contains('Heading1'));
          expect(docXml, contains('<w:bidi/>'));
        } else {
          expect(images, 4);
        }
      }
    });
  });

  testWidgets('LaTeX and text outputs', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final tex = File((await PdfConvert.convert('assets/sample/sample.pdf', 'a.pdf', ConvertFormat.latex)).path)
          .readAsStringSync();
      expect(tex, contains(r'\setmainlanguage{arabic}'));
      expect(tex, contains(r'\section*{دليل سياسات الموارد البشرية 2027}'));
      expect(tex.trim(), endsWith(r'\end{document}'));
      final txt = File((await PdfConvert.convert('test/sample.pdf', 'b.pdf', ConvertFormat.text)).path)
          .readAsStringSync();
      expect(txt, contains('القراءة'));
    });
  });
}

String utf8Decode(List<int> b) => const Utf8Decoder().convert(b);
