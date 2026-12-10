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
import 'platform/fs.dart';
import 'services/app_lock.dart';
import 'services/reminders.dart';

late final AppPrefs prefs;

/// ملف طُلب فتحه عند تشغيل البرنامج على الكمبيوتر (ضغط مزدوج / فتح باستخدام)
String? launchFile;

Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();
  launchFile = args.isEmpty ? null : args.first;
  await Fs.init();
  pdfrxFlutterInitialize();
  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks([
      'Noto Sans Arabic',
      'Noto Naskh Arabic',
    ], ofl);
  });
  prefs = await AppPrefs.load();
  await Reminders.init();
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
          builder: (context, child) => LockGate(child: child ?? const SizedBox()),
          home: prefs.onboarded
              ? const HomeScreen()
              : OnboardingScreen(onDone: prefs.setOnboarded),
        );
      },
    );
  }
}
