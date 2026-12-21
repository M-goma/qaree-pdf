import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/services/backup.dart';
import 'package:qaree_pdf/services/file_meta.dart';
import 'package:qaree_pdf/services/file_notes.dart';
import 'package:qaree_pdf/services/local_library.dart';
import 'package:qaree_pdf/services/pdf_compare.dart';
import 'package:qaree_pdf/services/pdf_tools.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('more');
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    prefs = await AppPrefs.load();
  });

  test('compare finds changed, added and removed paragraphs with word detail', () {
    final a = [('مدة العقد سنة واحدة', 1), ('الراتب 10000 جنيه شهريا', 1), ('بند سيحذف تماما من العقد', 2)];
    final b = [('مدة العقد سنة واحدة', 1), ('الراتب 12000 جنيه شهريا', 1), ('فترة الاختبار ثلاثة أشهر فقط', 2)];
    final d = PdfCompare.diffParagraphs(a, b);
    expect(d.first.kind, DiffKind.same);
    final changed = d.firstWhere((e) => e.kind == DiffKind.changed);
    expect(changed.words.where((w) => w.op == -1).map((w) => w.text), ['10000']);
    expect(changed.words.where((w) => w.op == 1).map((w) => w.text), ['12000']);
    expect(d.any((e) => e.kind == DiffKind.removed), isTrue);
    expect(d.any((e) => e.kind == DiffKind.added), isTrue);
  });

  testWidgets('compare of a file with itself is identical', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final r = await PdfCompare.compare('assets/sample/sample.pdf', 'assets/sample/sample.pdf');
      expect(r.identical, isTrue);
    });
  });

  testWidgets('pages to JPG, insert blank page and image, crop margins', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final imgs = await PdfTools.pagesToImages('test/sample.pdf', 'كتاب.pdf', pages: [1, 3]);
      expect(imgs.length, 2);
      expect(img.decodeJpg(File(imgs.first).readAsBytesSync()), isNotNull);

      final photo = '${tmp.path}/p.png';
      File(photo).writeAsBytesSync(img.encodePng(img.Image(width: 400, height: 600)..clear(img.ColorRgb8(20, 120, 200))));
      final (ins, _) = await PdfTools.insertPages('test/sample.pdf', 'كتاب.pdf', 1, images: [photo], blank: true);
      final src = await PdfDocument.openFile('test/sample.pdf');
      final d = await PdfDocument.openFile(ins);
      expect(d.pages.length, src.pages.length + 2);
      await d.dispose();

      final (crop, _) = await PdfTools.cropMargins('test/sample.pdf', 'كتاب.pdf');
      final c = await PdfDocument.openFile(crop);
      expect(c.pages.length, src.pages.length);
      expect(c.pages.first.width, lessThan(src.pages.first.width));
      await c.dispose();
      await src.dispose();
    });
  });

  testWidgets('favorites, folders and backup round trip', (tester) async {
    await tester.runAsync(() async {
      final p = await LocalLibrary.newPath('عقد.pdf');
      File(p).writeAsBytesSync(File('test/sample.pdf').readAsBytesSync());
      await prefs.touchRecent(p, 'عقد.pdf', 2);
      await FileMeta.toggleStar(p);
      await FileMeta.setFolder(p, 'عقود');
      await FileNotes.put(p, FileNote(id: '1', page: 1, x: .5, y: .5, text: 'راجع'));
      expect(FileMeta.isStarred(p), isTrue);
      expect(FileMeta.folders(), ['عقود']);

      final zip = await Backup.build();
      // جهاز جديد: نمسح كل شيء ثم نستعيد
      File(p).deleteSync();
      await prefs.clearRecent();
      await FileNotes.clear(p);
      await FileMeta.forget(p);
      expect(prefs.recentFiles, isEmpty);

      final n = await Backup.restore(zip);
      expect(n, greaterThanOrEqualTo(1));
      expect(File(p).existsSync(), isTrue);
      expect(prefs.recentFiles.single.name, 'عقد.pdf');
      expect(FileMeta.folderOf(p), 'عقود');
      expect(FileNotes.of(p).single.text, 'راجع');
    });
  });

  testWidgets('delete pages and rotate one page keep the original', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final src = await PdfDocument.openFile('test/sample.pdf');
      final n = src.pages.length;
      final secondWidth = src.pages[1].width;
      final secondHeight = src.pages[1].height;
      await src.dispose();
      expect(n, greaterThan(3));

      final (del, name) = await PdfTools.deletePages('test/sample.pdf', 'كتاب.pdf', {1, 3}, n);
      expect(name, contains('بعد حذف صفحات'));
      final d = await PdfDocument.openFile(del);
      expect(d.pages.length, n - 2);
      expect(d.pages.first.width, closeTo(secondWidth, .5)); // الصفحة 2 صارت الأولى
      await d.dispose();
      expect(() => PdfTools.deletePages('test/sample.pdf', 'كتاب.pdf', {for (var i = 1; i <= n; i++) i}, n),
          throwsA(isA<PdfToolException>()));

      final (rot, _) = await PdfTools.rotatePage('test/sample.pdf', 'كتاب.pdf', 2, n);
      final r = await PdfDocument.openFile(rot);
      expect(r.pages.length, n);
      expect(r.pages[1].width, closeTo(secondHeight, .5)); // دارت 90°
      await r.dispose();
      final orig = await PdfDocument.openFile('test/sample.pdf');
      expect(orig.pages.length, n);
      await orig.dispose();
    });
  });
}
