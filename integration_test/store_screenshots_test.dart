// يلتقط لقطات المتجر الحقيقية من التطبيق نفسه على المحاكي (يعمل عبر flutter drive في GitHub Actions)
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/services/local_library.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sampleName = 'دليل سياسات الموارد البشرية.pdf';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> wait(WidgetTester t, [int ms = 1500]) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('store screenshots', (tester) async {
    pdfrxFlutterInitialize();

    // بيانات تجريبية فقط (لا بيانات شخصية): تخطي الترحيب والجولات
    final sp = await SharedPreferences.getInstance();
    await sp.clear();
    await sp.setBool('onboarded', true);
    for (final id in ['tour_home', 'tour_viewer', 'tour_scan', 'editor_text', 'editor_pen']) {
      await sp.setBool('tip_$id', true);
    }
    prefs = await AppPrefs.load();

    // ملفات تظهر في «الملفات الأخيرة» (أسماء تجريبية)
    await prefs.touchRecent('/demo/3.pptx', 'عرض الربع الرابع.pptx', 1);
    await prefs.touchRecent('/demo/2.xlsx', 'رواتب نوفمبر.xlsx', 1);
    await prefs.touchRecent('/demo/1.docx', 'خطة التدريب 2027.docx', 1);
    final data = await rootBundle.load('assets/sample/sample.pdf');
    final tmp = File('${(await getTemporaryDirectory()).path}/sample.pdf');
    await tmp.writeAsBytes(data.buffer.asUint8List());
    final path = await LocalLibrary.import(tmp.path, _sampleName);
    await prefs.touchRecent(path, _sampleName, 1);

    await tester.pumpWidget(const QareeApp());
    await wait(tester, 2500);
    await binding.convertFlutterSurfaceToImage();
    await wait(tester, 500);

    // 1) الرئيسية
    await binding.takeScreenshot('01_home');

    // 2) قراءة صفحة
    await tester.tap(find.text(_sampleName).first);
    await wait(tester, 3500);
    await binding.takeScreenshot('02_reader');

    // 3) البحث داخل الملف
    await tester.tap(find.text('بحث'));
    await wait(tester, 800);
    await tester.enterText(find.byType(TextField).first, '2027');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await wait(tester, 3000);
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(tester, 1200);
    await binding.takeScreenshot('03_search');
    await tester.tap(find.byIcon(Icons.close).first);
    await wait(tester, 800);

    // 4) الصفحات (صور مصغرة وترتيب)
    await tester.tap(find.text('الصفحات'));
    await wait(tester, 3500);
    await binding.takeScreenshot('04_pages');
    // زر الرجوع في الهاتف (مرتين: من الصفحات ثم من الملف)
    await tester.binding.handlePopRoute();
    await wait(tester, 1200);
    await tester.binding.handlePopRoute();
    await wait(tester, 1500);

    // 5) الإعدادات (الثيمات)
    await tester.tap(find.byTooltip('الإعدادات'));
    await wait(tester, 2000);
    await binding.takeScreenshot('05_settings');

    // 6) حول التطبيق (مجاني بالكامل + بطاقة المطوّر)
    await tester.scrollUntilVisible(find.text('حول التطبيق'), 200);
    await tester.tap(find.text('حول التطبيق'));
    await wait(tester, 2000);
    await binding.takeScreenshot('06_about');
  });
}
