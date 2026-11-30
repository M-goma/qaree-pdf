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
import 'package:qaree_pdf/screens/home_screen.dart';
import 'package:qaree_pdf/screens/onboarding_screen.dart';
import 'package:qaree_pdf/screens/pro_screen.dart';
import 'package:qaree_pdf/screens/settings_screen.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:qaree_pdf/services/purchase_service.dart';
import 'package:qaree_pdf/ui/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, String path) async {
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

Future<void> _shot(WidgetTester tester, Widget home, String out, {int theme = 0, bool dark = false, double wait = 1.2}) async {
  await tester.pumpWidget(MaterialApp(
    key: UniqueKey(),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
    theme: buildTheme(appThemes[theme], dark ? Brightness.dark : Brightness.light),
    builder: (c, child) => RepaintBoundary(key: const Key('shot'), child: child),
    home: home,
  ));
  for (var i = 0; i < (wait * 10).round(); i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.runAsync(() async {
    final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    final img = await ro.toImage(pixelRatio: 1.2);
    final png = await img.toByteData(format: ImageByteFormat.png);
    File(out).writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('showcase screens', (tester) async {
    SharedPreferences.setMockInitialValues({
      'trial_welcomed': true,
      'recent_files': [
        '{"path":"/x/1","name":"خطة التدريب 2027.docx","lastPage":1,"openedAt":"2026-11-29T10:00:00"}',
        '{"path":"/x/2","name":"رواتب نوفمبر.xlsx","lastPage":1,"openedAt":"2026-11-29T09:00:00"}',
        '{"path":"/x/3","name":"عرض الربع الرابع.pptx","lastPage":1,"openedAt":"2026-11-28T09:00:00"}',
        '{"path":"/x/4","name":"عقد عمل موقّع.pdf","lastPage":2,"openedAt":"2026-11-28T08:00:00"}',
      ],
    });
    PackageInfo.setMockInitialValues(appName: 'قارئ PDF', packageName: 'com.qareepdf.reader', version: '1.8.0', buildNumber: '12', buildSignature: '');
    await tester.runAsync(() async {
      await _font('NotoSansArabic', 'assets/fonts/NotoSansArabic.ttf');
      await _font('MaterialIcons', '/opt/sdk/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf');
      prefs = await AppPrefs.load();
      await prefs.startTrialIfNeeded();
      purchases = PurchaseService(prefs);
    });
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.5;
    await _shot(tester, OnboardingScreen(onDone: () {}), '/tmp/s_onboarding.png');
    await _shot(tester, const HomeScreen(), '/tmp/s_home_red.png');
    await _shot(tester, const HomeScreen(), '/tmp/s_home_blue_dark.png', theme: 1, dark: true);
    await _shot(tester, const ProScreen(), '/tmp/s_pro_purple.png', theme: 3);
    await _shot(tester, const SettingsScreen(), '/tmp/s_settings_green.png', theme: 2);
    // صفحة الترحيب أثناء الانتقال (تأثير المكعب)
    await _shot(tester, OnboardingScreen(onDone: () {}), '/tmp/s_onb2.png');
    final pv = tester.widget<PageView>(find.byType(PageView));
    pv.controller!.jumpTo(pv.controller!.position.viewportDimension * 0.45);
    await tester.pump();
    await tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      final img = await ro.toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ImageByteFormat.png);
      File('/tmp/s_cube.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
