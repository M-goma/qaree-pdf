import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;

import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/editor/editor_screen.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qaree_pdf/screens/pages_screen.dart';

Future<void> _font(String family, String path) async {
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

void main() {
  testWidgets('editor renders, draws and shows tools', (tester) async {
    SharedPreferences.setMockInitialValues({'tip_tour_home': true, 'tip_tour_viewer': true, 'tip_tour_scan': true});
    await tester.runAsync(() async {
      prefs = await AppPrefs.load();
      await pdfrxInitialize();
      await _font('Roboto', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
      await _font('MaterialIcons', '/opt/sdk/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf');
    });
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.5;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      builder: (c, child) => RepaintBoundary(key: const Key('shot'), child: child),
      theme: ThemeData(colorSchemeSeed: const Color(0xFFC62828), fontFamily: 'Roboto'),
      home: const EditorScreen(path: 'test/sample.pdf', name: 'عقد.pdf'),
    ));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    // قلم: ارسم خطًا
    await tester.tap(find.text('رسم'));
    await tester.pump();
    final page = find.byType(CustomPaint).at(1);
    final c = tester.getCenter(page);
    await tester.dragFrom(c - const Offset(100, 150), const Offset(200, 40));
    await tester.pump();
    int count() => (tester.state(find.byType(EditorScreen)) as dynamic).debugAnnotCount as int;
    await tester.dragFrom(c + const Offset(-100, 100), const Offset(200, 0));
    await tester.pump();
    expect(count(), 2);
    // تراجع ثم إعادة
    await tester.tap(find.byTooltip('تراجع خطوة'));
    await tester.pump();
    expect(count(), 1);
    await tester.tap(find.byTooltip('إعادة'));
    await tester.pump();
    expect(count(), 2);
    // الممحاة: المس الخط الثاني
    await tester.tap(find.text('ممحاة'));
    await tester.pump();
    expect(find.text('المس أي خط أو نص أو توقيع لحذفه'), findsOneWidget);
    await tester.tapAt(c + const Offset(0, 100));
    await tester.pump();
    expect(count(), 1);
    // التراجع يعيد ما مُسح
    await tester.tap(find.byTooltip('تراجع خطوة'));
    await tester.pump();
    expect(count(), 2);
    await tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      final img = await ro.toImage(pixelRatio: 1.5);
      final png = await img.toByteData(format: ImageByteFormat.png);
      File('/tmp/editor_eraser.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    // مسح الصفحة
    await tester.tap(find.text('مسح الصفحة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مسح').last);
    await tester.pumpAndSettle();
    expect(count(), 0);
    await tester.tap(find.byTooltip('تراجع خطوة'));
    await tester.pump();
    expect(count(), 2);
    expect(find.text('توقيع'), findsOneWidget);
    expect(find.text('حفظ'), findsOneWidget);
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      final img = await ro.toImage(pixelRatio: 1.5);
      final png = await img.toByteData(format: ImageByteFormat.png);
      File('/tmp/editor_ui.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('pages screen: select, rotate, delete', (tester) async {
    await tester.runAsync(() async {
      await pdfrxInitialize();
      await _font('Roboto', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    });
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.5;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      theme: ThemeData(colorSchemeSeed: const Color(0xFFC62828), fontFamily: 'Roboto'),
      builder: (c, child) => RepaintBoundary(key: const Key('shot'), child: child),
      home: const PagesScreen(path: 'test/sample.pdf', name: 'كتاب.pdf'),
    ));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(find.text('صفحة 1'), findsOneWidget);
    // دوّر الصفحة الأولى
    await tester.tap(find.byTooltip('تدوير').first);
    await tester.pump();
    expect(find.text('مدوّرة 90 درجة'), findsOneWidget);
    // حدد الصفحة الثانية واحذفها
    await tester.tap(find.text('صفحة 2'));
    await tester.pump();
    expect(find.text('محدد: 1'), findsOneWidget);
    await tester.tap(find.byTooltip('حذف المحدد'));
    await tester.pump();
    expect(find.text('كانت 3'), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      final img = await ro.toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ImageByteFormat.png);
      File('/tmp/pages.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
