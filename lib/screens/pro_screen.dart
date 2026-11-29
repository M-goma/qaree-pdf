import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../services/prefs.dart' show daysAr;
import '../ui/motion.dart';

void openProScreen(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const ProScreen()));
}

/// يعرض شاشة الترقية إن لم تكن النسخة الكاملة مفعّلة، ويعيد true إن كانت مفعّلة
bool requirePro(BuildContext context) {
  if (prefs.isPro) return true;
  openProScreen(context);
  return false;
}

class ProScreen extends StatelessWidget {
  const ProScreen({super.key});

  static const _features = [
    (Icons.draw, 'التوقيع الإلكتروني', 'وقّع العقود والنماذج من موبايلك'),
    (Icons.edit_note, 'التعديل على الملف', 'أضف نصًا، ارسم، وظلّل، ثم شارك'),
    (Icons.merge_type, 'دمج الملفات', 'اجمع عدة ملفات PDF في ملف واحد'),
    (Icons.view_carousel, 'إدارة الصفحات', 'احذف، دوّر، رتّب، واستخرج الصفحات'),
    (Icons.search, 'البحث داخل الملف', 'اعثر على أي كلمة فورًا'),
    (Icons.dark_mode, 'الوضع الليلي', 'قراءة مريحة للعين في الظلام'),
    (Icons.bookmark, 'العلامات المرجعية', 'احفظ الصفحات المهمة وارجع لها'),
    (Icons.history, 'سجل غير محدود', 'كل ملفاتك الأخيرة في مكان واحد'),
    (Icons.favorite, 'ادعم التطوير', 'وكل التحديثات القادمة مجانًا'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([prefs, purchases]),
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(title: const Text('النسخة الكاملة')),
          body: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Center(
                child: Spin3D(
                  seconds: 4,
                  child: Container(
                    width: 110,
                    height: 110,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: Alignment(-0.35, -0.4),
                        colors: [Color(0xFFFFF59D), Color(0xFFFFC107), Color(0xFFFF8F00)],
                      ),
                      boxShadow: [
                        BoxShadow(
                            color: Color(0x66FF8F00), blurRadius: 30, offset: Offset(0, 14)),
                      ],
                    ),
                    child: const Icon(Icons.workspace_premium, size: 64, color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                prefs.isPurchased
                    ? 'شكرًا لك! النسخة الكاملة مفعّلة'
                    : prefs.inTrial
                    ? 'أنت في التجربة المجانية 🎁\nمتبقٍّ ${daysAr(prefs.trialDaysLeft)}'
                    : 'ادفع مرة واحدة واستمتع للأبد',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'بلا اشتراك شهري • بلا إعلانات • ملفاتك لا تغادر جهازك',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.outline),
              ),
              const SizedBox(height: 24),
              for (final (icon, title, sub) in _features)
                ListTile(
                  leading: Icon(icon, color: scheme.primary),
                  title: Text(title),
                  subtitle: Text(sub),
                  trailing: prefs.isPurchased
                      ? const Icon(Icons.check_circle, color: Colors.green)
                      : null,
                ),
              const SizedBox(height: 24),
              if (!prefs.isPurchased) ...[
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: purchases.busy ? null : purchases.buy,
                  child: purchases.busy
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          'شراء مدى الحياة — ${purchases.priceLabel}',
                          style: const TextStyle(fontSize: 18),
                        ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: purchases.busy ? null : purchases.restore,
                  child: const Text('اشتريت من قبل؟ استعادة الشراء'),
                ),
              ],
              if (purchases.lastError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    purchases.lastError!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
