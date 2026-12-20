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
import 'package:qaree_pdf/screens/home_screen.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, String path) async {
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

Future<void> _shot(WidgetTester tester, Widget home, String out) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
    theme: ThemeData(colorSchemeSeed: const Color(0xFFC62828), fontFamily: 'Roboto'),
    builder: (c, child) => RepaintBoundary(key: const Key('shot'), child: child),
    home: home,
  ));
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
  await tester.runAsync(() async {
    final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    final img = await ro.toImage(pixelRatio: 1.2);
    final png = await img.toByteData(format: ImageByteFormat.png);
    File(out).writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('settings and about screens render', (tester) async {
    SharedPreferences.setMockInitialValues({'tip_tour_home': true, 'tip_tour_viewer': true, 'tip_tour_scan': true});
    PackageInfo.setMockInitialValues(appName: 'قارئ PDF', packageName: 'com.qareepdf.reader', version: '1.2.0', buildNumber: '5', buildSignature: '');
    await tester.runAsync(() async {
      await _font('Roboto', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
      await _font('MaterialIcons', '/opt/sdk/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf');
      prefs = await AppPrefs.load();
    });
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.5;
    await _shot(tester, const SettingsScreen(), '/tmp/settings.png');
    expect(find.text('قفل التطبيق بالبصمة'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('البحث عن تحديث'), 300);
    expect(find.text('الفيديو التعريفي'), findsOneWidget);
    expect(find.text('البحث عن تحديث'), findsOneWidget);
    await _shot(tester, const AboutScreen(), '/tmp/about.png');
    expect(find.text('الإصدار 1.2.0 (5)'), findsOneWidget);
    expect(find.text('تعرّف على البرنامج في دقيقة'), findsOneWidget);
    await _shot(tester, const HomeScreen(), '/tmp/home_trial.png');
    expect(find.text('مجاني بالكامل • بلا إعلانات'), findsOneWidget);
    expect(find.text('وقّع مستندًا'), findsOneWidget);
    expect(find.byTooltip('النسخة الكاملة'), findsNothing);
    // حذف ملف: يظهر تأكيد «موافق»، و«إلغاء» يبقي الملف
    await prefs.touchRecent('/x/test.pdf', 'تجربة الحذف.pdf', 1);
    await _shot(tester, const HomeScreen(), '/tmp/home_delete.png');
    await tester.tap(find.byTooltip('خيارات الملف').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('حذف').last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('موافق'), findsOneWidget);
    expect(find.text('حذف الملف؟'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('تجربة الحذف.pdf'), findsOneWidget);
    await _shot(tester, const SettingsScreen(), '/tmp/settings_trial.png');
    await tester.pump(const Duration(seconds: 2));
  });
}
