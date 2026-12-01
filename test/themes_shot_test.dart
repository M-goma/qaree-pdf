import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:qaree_pdf/main.dart';
import 'package:qaree_pdf/screens/settings_screen.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:qaree_pdf/ui/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, String path) async {
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

void main() {
  testWidgets('14 themes and MG card', (tester) async {
    expect(appThemes.length, 14);
    SharedPreferences.setMockInitialValues({'theme_index': 6, 'tip_tour_home': true});
    PackageInfo.setMockInitialValues(appName: 'x', packageName: 'x', version: '2.4.0', buildNumber: '19', buildSignature: '');
    await tester.runAsync(() async {
      await _font('NotoSansArabic', 'assets/fonts/NotoSansArabic.ttf');
      await _font('MaterialIcons', '/opt/sdk/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf');
      prefs = await AppPrefs.load();
    });
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.5;
    Future<void> shot(Widget home, int theme, String out) async {
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        locale: const Locale('ar'), supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        theme: buildTheme(appThemes[theme], Brightness.light),
        builder: (c, child) => RepaintBoundary(key: const Key('shot'), child: child),
        home: home,
      ));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
        final img = await ro.toImage(pixelRatio: 1.2);
        final png = await img.toByteData(format: ImageByteFormat.png);
        File(out).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await shot(const SettingsScreen(), 6, '/tmp/t_settings.png');
    expect(find.text('بني قهوة'), findsWidgets);
    expect(find.text('زيتوني'), findsOneWidget);
    await shot(const AboutScreen(), 6, '/tmp/t_about_brown.png');
    expect(find.text('MG'), findsOneWidget);
    await prefs.setThemeIndex(9);
    await shot(const AboutScreen(), 9, '/tmp/t_about_teal.png');
    await tester.pumpWidget(const SizedBox());
  });
}
