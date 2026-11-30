import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:pdfrx/pdfrx.dart';

import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'ui/app_theme.dart';
import 'services/prefs.dart';
import 'services/purchase_service.dart';

late final AppPrefs prefs;
late final PurchaseService purchases;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks([
      'Noto Sans Arabic',
      'Noto Naskh Arabic',
    ], ofl);
  });
  prefs = await AppPrefs.load();
  await prefs.startTrialIfNeeded();
  purchases = PurchaseService(prefs);
  purchases.init(); // لا ننتظره حتى لا يتأخر فتح التطبيق
  runApp(const QareeApp());
}

class QareeApp extends StatelessWidget {
  const QareeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final t = appThemes[prefs.themeIndex.clamp(0, appThemes.length - 1)];
        return MaterialApp(
          title: 'قارئ الملفات',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: buildTheme(t, Brightness.light),
          darkTheme: buildTheme(t, Brightness.dark),
          themeMode: const [
            ThemeMode.system,
            ThemeMode.light,
            ThemeMode.dark,
          ][prefs.themeModeIndex.clamp(0, 2)],
          themeAnimationDuration: const Duration(milliseconds: 450),
          home: prefs.onboarded
              ? const HomeScreen()
              : OnboardingScreen(onDone: prefs.setOnboarded),
        );
      },
    );
  }
}
