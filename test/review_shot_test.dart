import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/screens/scan_review_screen.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:qaree_pdf/ui/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, String path) async {
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

void main() {
  testWidgets('review screen color chips', (tester) async {
    SharedPreferences.setMockInitialValues({'tip_tour_home': true, 'tip_tour_viewer': true, 'tip_tour_scan': true});
    await tester.runAsync(() async {
      await _font('NotoSansArabic', 'assets/fonts/NotoSansArabic.ttf');
      await _font('MaterialIcons', '/opt/sdk/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf');
      prefs = await AppPrefs.load();
    });
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.5;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'), supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      theme: buildTheme(appThemes[0], Brightness.light),
      builder: (c, child) => RepaintBoundary(key: const Key('shot'), child: child),
      home: const ScanReviewScreen(images: ['/tmp/paper_color.jpg', '/tmp/paper_color.jpg']),
    ));
    Future<void> shot(String out) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
        final img = await ro.toImage(pixelRatio: 1.2);
        final png = await img.toByteData(format: ImageByteFormat.png);
        File(out).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await shot('/tmp/review_color.png');
    await tester.tap(find.textContaining('رمادي'));
    await shot('/tmp/review_gray.png');
    expect(prefs.scanColorIndex, 2);
  });
}
