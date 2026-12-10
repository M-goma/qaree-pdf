import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../platform/env.dart';

/// قفل التطبيق بالبصمة أو بقفل شاشة الجهاز (رقم سري / نمط / Windows Hello)
class AppLock {
  static final _auth = LocalAuthentication();

  /// غير متاح في نسخة المتصفح
  static bool get supported => !isWeb;

  static bool get enabled => supported && prefs.rawList('app_lock').isNotEmpty;

  static Future<bool> deviceCanLock() async {
    if (!supported) return false;
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static bool authenticating = false;

  static Future<bool> unlock({String reason = 'افتح «قارئ الملفات»'}) async {
    authenticating = true;
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (_) {
      return false;
    } finally {
      // نترك وقتًا لرجوع التطبيق من نافذة النظام قبل مراقبة الخروج مرة أخرى
      Future.delayed(const Duration(milliseconds: 800), () => authenticating = false);
    }
  }

  /// تفعيل/إيقاف القفل بعد التحقق من صاحب الجهاز
  static Future<String?> setEnabled(bool on) async {
    if (on && !await deviceCanLock()) {
      return 'لا يوجد قفل شاشة على جهازك. فعّل البصمة أو رقمًا سريًا من إعدادات الجهاز أولًا.';
    }
    if (!await unlock(reason: on ? 'تأكيد تفعيل القفل' : 'تأكيد إيقاف القفل')) return 'لم يتم التأكيد';
    await prefs.setRawList('app_lock', on ? ['1'] : const []);
    return null;
  }
}

/// يغطي التطبيق بشاشة قفل عند الفتح، وعند الرجوع إليه بعد دقيقة أو أكثر
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool _locked = AppLock.enabled;
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _tryUnlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!AppLock.enabled || AppLock.authenticating) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null && DateTime.now().difference(left) >= const Duration(minutes: 1)) {
        setState(() => _locked = true);
        _tryUnlock();
      }
    }
  }

  Future<void> _tryUnlock() async {
    if (await AppLock.unlock() && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_locked) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    return Stack(children: [
      Offstage(child: widget.child),
      Positioned.fill(
        child: Material(
          color: scheme.surface,
          child: SafeArea(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Image.asset('assets/icon.png', width: 96, height: 96),
                ),
                const SizedBox(height: 18),
                Text('قارئ الملفات مقفول', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('ملفاتك محمية. افتح بالبصمة أو بقفل شاشة جهازك.', style: TextStyle(color: scheme.outline)),
                const SizedBox(height: 24),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(220, 52)),
                  onPressed: _tryUnlock,
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('فتح'),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}
