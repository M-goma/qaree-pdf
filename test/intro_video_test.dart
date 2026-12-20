import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qaree_pdf/screens/intro_video.dart';
import 'package:qaree_pdf/screens/onboarding_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('بطاقة الفيديو تعرض المدة والعنوان', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: IntroVideoCard()),
      ),
    ));
    expect(find.text('تعرّف على البرنامج في دقيقة'), findsOneWidget);
    expect(find.text(kIntroLength), findsOneWidget);
  });

  testWidgets('زر الفيديو في أول شريحة فقط من شاشة الترحيب', (t) async {
    await t.pumpWidget(MaterialApp(home: OnboardingScreen(onDone: () {})));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('شاهد الفيديو'), findsOneWidget);
  });
}
