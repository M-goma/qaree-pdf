import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/editor/editor_screen.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/screens/viewer_screen.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:qaree_pdf/ui/app_theme.dart';
import 'package:qaree_pdf/ui/file_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, String path) async {
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

Future<void> _settle(WidgetTester t, [int n = 25]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _snap(WidgetTester t, String out) => t.runAsync(() async {
      final ro = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      final img = await ro.toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ImageByteFormat.png);
      File(out).writeAsBytesSync(png!.buffer.asUint8List());
    });

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('ar'), supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      theme: buildTheme(appThemes[0], Brightness.light),
      builder: (c, child) => RepaintBoundary(key: const Key('shot'), child: child),
      home: home,
    );

void main() {
  testWidgets('cx screens', (tester) async {
    SharedPreferences.setMockInitialValues({'tip_tour_home': true, 'tip_tour_viewer': true, 'tip_tour_scan': true});
    await tester.runAsync(() async {
      await pdfrxInitialize();
      await _font('NotoSansArabic', 'assets/fonts/NotoSansArabic.ttf');
      await _font('MaterialIcons', '/opt/sdk/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf');
      prefs = await AppPrefs.load();
    });
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.5;
    // عارض PDF مع الشريط السفلي
    await tester.pumpWidget(_app(const ViewerScreen(path: 'test/sample.pdf', name: 'عقد عمل.pdf')));
    await _settle(tester, 40);
    expect(find.text('توقيع'), findsOneWidget);
    expect(find.text('الصفحات'), findsOneWidget);
    await _snap(tester, '/tmp/cx_viewer.png');
    // المحرر مع النصيحة الأولى
    await tester.pumpWidget(_app(const EditorScreen(path: 'test/sample.pdf', name: 'عقد عمل.pdf')));
    await _settle(tester, 30);
    await tester.tap(find.text('رسم'));
    await _settle(tester, 5);
    expect(find.text('فهمت'), findsOneWidget);
    await _snap(tester, '/tmp/cx_editor.png');
    await tester.tap(find.text('فهمت'));
    await tester.pump();
    expect(prefs.tipShown('editor_pen'), isTrue);
    // شاشة النجاح
    await tester.pumpWidget(_app(Builder(builder: (ctx) => Scaffold(
          body: Center(child: FilledButton(
            onPressed: () => showDoneSheet(ctx, path: 'test/sample.pdf', name: 'عقد عمل (موقّع).pdf', title: 'تم حفظ الملف الموقّع'),
            child: const Text('go'))),
        ))));
    await tester.tap(find.text('go'));
    await _settle(tester, 8);
    expect(find.text('واتساب'), findsOneWidget);
    await _snap(tester, '/tmp/cx_done.png');
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, 5);
  });
}
