import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_windows/webview_windows.dart' as win;

/// أندرويد: WebView من النظام. ويندوز: Microsoft Edge WebView2
class OfficeWebView {
  OfficeWebView({required this.onMessage});
  final void Function(String message) onMessage;

  WebViewController? _android;
  win.WebviewController? _win;
  StreamSubscription<dynamic>? _sub;
  final ready = ValueNotifier<bool>(false);

  /// يعيد رسالة خطأ لو المتصفح الداخلي غير متاح
  Future<String?> init() async {
    if (Platform.isWindows) {
      try {
        final c = win.WebviewController();
        _win = c;
        await c.initialize();
        await c.setBackgroundColor(const Color(0xFFE9EBEF));
        await c.setPopupWindowPolicy(win.WebviewPopupWindowPolicy.deny);
        _sub = c.webMessage.listen((m) => onMessage(m is String ? m : jsonEncode(m)));
        final html = '${File(Platform.resolvedExecutable).parent.path}'
            r'\data\flutter_assets\assets\office\viewer.html';
        await c.loadUrl(Uri.file(html, windows: true).toString());
        ready.value = true;
        return null;
      } catch (_) {
        return 'عرض ملفات أوفيس يحتاج «Microsoft Edge WebView2» (موجود في ويندوز 10 و11). ثبّته من موقع مايكروسوفت ثم أعد المحاولة.';
      }
    }
    if (!Platform.isAndroid) return 'عرض ملفات أوفيس غير متاح على هذا النظام بعد.';
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFE9EBEF))
      ..addJavaScriptChannel('Bridge', onMessageReceived: (m) => onMessage(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        // لا نسمح بفتح أي رابط خارجي من داخل الملف
        onNavigationRequest: (r) => r.url.startsWith('file:') || r.url.startsWith('about:')
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
      ));
    final platform = c.platform;
    if (platform is AndroidWebViewController) platform.setAllowFileAccess(false);
    _android = c;
    await c.loadFlutterAsset('assets/office/viewer.html');
    ready.value = true;
    return null;
  }

  /// يستدعي دالة في صفحة العرض: app.push / app.render / app.exportPages
  Future<void> call(String method, [String? arg]) {
    final js = arg == null ? 'app.$method()' : "app.$method('$arg')";
    if (_win != null) return _win!.executeScript(js);
    return _android!.runJavaScript(js);
  }

  Widget view() => ValueListenableBuilder<bool>(
        valueListenable: ready,
        builder: (_, r, _) => !r
            ? const SizedBox.expand()
            : _win != null
                ? win.Webview(_win!)
                : WebViewWidget(controller: _android!),
      );

  void dispose() {
    _sub?.cancel();
    _win?.dispose();
    ready.dispose();
  }
}
