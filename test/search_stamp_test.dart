import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/services/file_search.dart';
import 'package:qaree_pdf/services/pdf_stamp.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('srch');
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    prefs = await AppPrefs.load();
  });

  test('Arabic normalization ignores hamza, taa marbuta and diacritics', () {
    expect(FileSearch.normalize('أحمدُ'), FileSearch.normalize('احمد'));
    expect(FileSearch.normalize('مدرسة'), FileSearch.normalize('مدرسه'));
    expect(FileSearch.normalize('٢٠٢٧'), '2027');
  });

  testWidgets('finds words inside PDF, Word, Excel and PowerPoint', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final files = {
        'assets/sample/sample.pdf': 'دليل.pdf',
        'test/fixtures/plan.docx': 'خطة.docx',
        'test/fixtures/salaries.xlsx': 'رواتب.xlsx',
        'test/fixtures/deck.pptx': 'عرض.pptx',
      };
      for (final e in files.entries) {
        final p = '${tmp.path}/${e.value}';
        File(e.key).copySync(p);
        await prefs.touchRecent(p, e.value, 1);
      }
      expect(await FileSearch.refresh(), 4);
      expect(await FileSearch.refresh(), 0); // لا شيء تغيّر

      final pdf = await FileSearch.search('الموظفين');
      expect(pdf.any((h) => h.name == 'دليل.pdf' && h.part == 1), isTrue);
      final hamza = await FileSearch.search('الاجازات'); // بدون همزة
      expect(hamza.any((h) => h.name == 'دليل.pdf'), isTrue);
      expect((await FileSearch.search('التدريب')).any((h) => h.name == 'خطة.docx'), isTrue);
      expect((await FileSearch.search('المبيعات')).any((h) => h.name == 'رواتب.xlsx'), isTrue);
      final ppt = await FileSearch.search('الربع الرابع');
      expect(ppt.any((h) => h.name == 'عرض.pptx' && h.part == 1), isTrue);
      // البحث يجد الملف من اسمه أيضًا، حتى لو الكلمة غير موجودة داخله
      final byName = await FileSearch.search('رواتب');
      expect(byName.first.part, -1);
      expect(byName.first.name, 'رواتب.xlsx');
      final h = pdf.firstWhere((h) => h.part > 0);
      expect(FileSearch.normalize(h.snippet.substring(h.start, h.start + h.length)), FileSearch.normalize('الموظفين'));
    });
  });

  testWidgets('watermark and page numbers make a new file with the same pages', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final (path, name) = await PdfStamp.apply('test/sample.pdf', 'كتاب.pdf',
          StampOptions(text: 'سري', numbers: true));
      expect(name, contains('سري'));
      final a = await PdfDocument.openFile('test/sample.pdf');
      final b = await PdfDocument.openFile(path);
      expect(b.pages.length, a.pages.length);
      await a.dispose();
      await b.dispose();
    });
  });
}
