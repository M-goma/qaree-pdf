import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/screens/home_screen.dart';
import 'package:qaree_pdf/screens/pages_screen.dart';
import 'package:qaree_pdf/screens/scan_review_screen.dart';
import 'package:qaree_pdf/screens/settings_screen.dart';
import 'package:qaree_pdf/screens/viewer_screen.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:qaree_pdf/ui/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, String path) async {
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

void main() {
  testWidgets('store source screenshots', (tester) async {
    final now = DateTime.now();
    String ago(Duration d) => now.subtract(d).toIso8601String();
    SharedPreferences.setMockInitialValues({
      'tip_tour_home': true, 'tip_tour_viewer': true, 'tip_tour_scan': true,
      'recent_files': [
        '{"path":"/x/1","name":"خطة التدريب 2027.docx","lastPage":1,"openedAt":"${ago(const Duration(minutes: 20))}"}',
        '{"path":"/x/2","name":"رواتب نوفمبر.xlsx","lastPage":1,"openedAt":"${ago(const Duration(hours: 3))}"}',
        '{"path":"/x/3","name":"عرض الربع الرابع.pptx","lastPage":1,"openedAt":"${ago(const Duration(days: 1))}"}',
        '{"path":"/x/4","name":"عقد عمل موقّع.pdf","lastPage":2,"openedAt":"${ago(const Duration(days: 2))}"}',
      ],
    });
    PackageInfo.setMockInitialValues(appName: 'x', packageName: 'x', version: '2.6.0', buildNumber: '21', buildSignature: '');
    await tester.runAsync(() async {
      await pdfrxInitialize();
      await _font('NotoSansArabic', 'assets/fonts/NotoSansArabic.ttf');
      await _font('MaterialIcons', '/opt/sdk/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf');
      await _font('NotoColorEmoji', '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
      prefs = await AppPrefs.load();
    });
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.5;
    Future<void> shot(Widget home, String out, {int theme = 0, bool dark = false, int wait = 25}) async {
      final base = buildTheme(appThemes[theme], dark ? Brightness.dark : Brightness.light);
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        locale: const Locale('ar'), supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        theme: base.copyWith(textTheme: base.textTheme.apply(fontFamilyFallback: const ['NotoColorEmoji'])),
        builder: (c, child) => RepaintBoundary(key: const Key('shot'), child: child),
        home: home,
      ));
      for (var i = 0; i < wait; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
        final img = await ro.toImage(pixelRatio: 2.5);
        final png = await img.toByteData(format: ImageByteFormat.png);
        File(out).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await shot(const HomeScreen(), '/tmp/store_src/1_home.png');
    await shot(const ViewerScreen(path: 'test/sample.pdf', name: 'عقد عمل.pdf'), '/tmp/store_src/2_viewer.png', theme: 1, wait: 40);
    await shot(const ViewerScreen(path: '/tmp/replaced.pdf', name: 'شهادة (معدّل).pdf'), '/tmp/store_src/3_replace.png', wait: 40);
    await shot(const ScanReviewScreen(images: ['/tmp/paper_color.jpg', '/tmp/paper_color.jpg']), '/tmp/store_src/4_scan.png', theme: 2);
    await shot(const PagesScreen(path: 'test/sample.pdf', name: 'كتاب.pdf'), '/tmp/store_src/6_pages.png', theme: 3, wait: 40);
    await prefs.setThemeIndex(6);
    await shot(const SettingsScreen(), '/tmp/store_src/7_themes.png', theme: 6);
    await prefs.setThemeIndex(1);
    await shot(const HomeScreen(), '/tmp/store_src/8_dark.png', theme: 1, dark: true);
    await shot(const AboutScreen(), '/tmp/store_src/9_about.png', theme: 1, dark: true);
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 10; i++) { await tester.pump(const Duration(milliseconds: 200)); }
  });
}
