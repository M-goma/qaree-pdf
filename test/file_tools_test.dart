import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/services/file_notes.dart';
import 'package:qaree_pdf/services/pdf_tools.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('ftools');
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    prefs = await AppPrefs.load();
  });

  test('page ranges are understood (Arabic and Western digits)', () {
    expect(PdfTools.parseRanges('1-3, 5', 9), [
      [1, 2, 3],
      [5]
    ]);
    expect(PdfTools.parseRanges('٢-٣، ٧', 9), [
      [2, 3],
      [7]
    ]);
    expect(PdfTools.parseRanges('0-2', 9), isNull);
    expect(PdfTools.parseRanges('5-12', 9), isNull);
    expect(PdfTools.parseRanges('', 9), isNull);
  });

  testWidgets('split makes one file per group with the right pages', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final files = await PdfTools.split('test/sample.pdf', 'كتاب.pdf', [
        [1, 2],
        [4]
      ]);
      expect(files.length, 2);
      final a = await PdfDocument.openFile(files[0].$1);
      final b = await PdfDocument.openFile(files[1].$1);
      expect(a.pages.length, 2);
      expect(b.pages.length, 1);
      expect(files[0].$2, contains('جزء 1'));
      await a.dispose();
      await b.dispose();
    });
  });

  testWidgets('compress makes an image-heavy PDF much smaller and keeps pages', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      final rnd = Random(1);
      final paths = <String>[];
      for (var k = 0; k < 2; k++) {
        final im = img.Image(width: 1700, height: 2200);
        for (final p in im) {
          p
            ..r = rnd.nextInt(256)
            ..g = rnd.nextInt(256)
            ..b = rnd.nextInt(256);
        }
        final f = '${tmp.path}/noise$k.png';
        File(f).writeAsBytesSync(img.encodePng(im));
        paths.add(f);
      }
      final (big, _) = await PdfTools.imagesToPdf(paths, outPath: '${tmp.path}/big.pdf');
      final (out, name, before, after) = await PdfTools.compress(big, 'big.pdf', CompressLevel.max);
      expect(after, lessThan(before * 0.6));
      expect(name, contains('مصغّر'));
      final d = await PdfDocument.openFile(out);
      expect(d.pages.length, 2);
      await d.dispose();
    });
  });

  test('notes are saved per file and follow a rename', () async {
    await FileNotes.put('/a.pdf', FileNote(id: '1', page: 2, x: .5, y: .5, text: 'راجع البند'));
    await FileNotes.put('/a.pdf', FileNote(id: '2', page: 1, x: .2, y: .1, text: 'أول'));
    expect(FileNotes.of('/a.pdf').map((n) => n.text), ['أول', 'راجع البند']);
    await prefs.touchRecent('/a.pdf', 'a.pdf', 1);
    await prefs.renameRecent('/a.pdf', '/b.pdf', 'b.pdf');
    expect(FileNotes.of('/a.pdf'), isEmpty);
    expect(FileNotes.of('/b.pdf').length, 2);
    await FileNotes.remove('/b.pdf', '1');
    expect(FileNotes.of('/b.pdf').single.text, 'أول');
  });
}
