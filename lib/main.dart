import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart' show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:pdfrx/pdfrx.dart';

import 'screens/home_screen.dart';
import 'services/prefs.dart';
import 'services/purchase_service.dart';

late final AppPrefs prefs;
late final PurchaseService purchases;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Noto Sans Arabic', 'Noto Naskh Arabic'], ofl);
  });
  prefs = await AppPrefs.load();
  await prefs.startTrialIfNeeded();
  purchases = PurchaseService(prefs);
  purchases.init(); // لا ننتظره حتى لا يتأخر فتح التطبيق
  runApp(const QareeApp());
}

class QareeApp extends StatelessWidget {
  const QareeApp({super.key});

  static const seed = Color(0xFFC62828);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'قارئ PDF',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorSchemeSeed: seed,
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: seed,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: const HomeScreen(),
    );
  }
}
