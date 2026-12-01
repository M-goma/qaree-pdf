import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

/// نسخة المتصفح: صفحة العرض داخل إطار من نفس الموقع، والتواصل برسائل postMessage
class OfficeWebView {
  OfficeWebView({required this.onMessage});
  final void Function(String message) onMessage;

  static int _n = 0;
  final String _type = 'qaree-office-${_n++}';
  late final web.HTMLIFrameElement _frame;
  JSFunction? _listener;
  final ready = ValueNotifier<bool>(false);

  Future<String?> init() async {
    _frame = web.HTMLIFrameElement()
      ..src = 'assets/assets/office/viewer.html'
      ..style.border = 'none'
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.background = '#E9EBEF';
    ui_web.platformViewRegistry.registerViewFactory(_type, (int _) => _frame);
    _listener = ((web.MessageEvent e) {
      if (e.origin != web.window.location.origin) return;
      final d = e.data;
      if (d == null || !d.isA<JSObject>()) return;
      final q = (d as JSObject).getProperty<JSAny?>('qaree'.toJS);
      if (q != null && q.isA<JSString>()) onMessage((q as JSString).toDart);
    }).toJS;
    web.window.addEventListener('message', _listener);
    ready.value = true;
    return null;
  }

  Future<void> call(String method, [String? arg]) async {
    final msg = JSObject()
      ..setProperty('qareeCall'.toJS, method.toJS)
      ..setProperty('arg'.toJS, arg?.toJS);
    _frame.contentWindow?.postMessage(msg, web.window.location.origin.toJS);
  }

  Widget view() => HtmlElementView(viewType: _type);

  void dispose() {
    if (_listener != null) web.window.removeEventListener('message', _listener);
    ready.dispose();
  }
}
