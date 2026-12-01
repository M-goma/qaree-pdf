import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_theme.dart';
import '../main.dart';

const kDeveloperName = 'MR-Gomaa';
const kDeveloperPhone = '01284133000';
const _whatsappNumber = '201284133000'; // الرقم بالصيغة الدولية لواتساب
const _whatsappMessage =
    'السلام عليكم، وصلت لك من تطبيق «قارئ الملفات»، وعندي فكرة تطبيق حابب أتكلم معاك فيها.';

/// بطاقة المطوّر في «حول التطبيق»
class DeveloperCard extends StatelessWidget {
  const DeveloperCard({super.key});

  Future<void> _open(BuildContext context, Uri uri) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر فتح التطبيق المطلوب على جهازك')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = appThemes[prefs.themeIndex.clamp(0, appThemes.length - 1)];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(colors: [scheme.primary, t.accent]),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: .3),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: .45), spreadRadius: 4)],
            ),
            alignment: Alignment.center,
            child: Text('MG',
                textDirection: TextDirection.ltr,
                style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                    color: scheme.primary)),
          ),
          const SizedBox(height: 8),
          const Text('المطوّر', style: TextStyle(color: Colors.white70, fontSize: 12)),
          const Text(kDeveloperName,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          const Text(
            'عندك فكرة تطبيق؟ تحب تعمل برنامج لشركتك أو مشروعك؟\nكلّمني وننفّذها معًا',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, height: 1.7),
          ),
          const SizedBox(height: 8),
          const Text('0128 413 3000',
              textDirection: TextDirection.ltr,
              style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: () => _open(
                    context,
                    Uri.parse(
                        'https://wa.me/$_whatsappNumber?text=${Uri.encodeComponent(_whatsappMessage)}'),
                  ),
                  icon: const Icon(Icons.chat),
                  label: const Text('واتساب'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: scheme.primary,
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: () => _open(context, Uri.parse('tel:$kDeveloperPhone')),
                  icon: const Icon(Icons.call),
                  label: const Text('اتصال'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
