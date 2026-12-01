import 'package:flutter/foundation.dart';

/// على أي منصة يعمل التطبيق الآن
bool get isWeb => kIsWeb;
bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
bool get isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
bool get isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// كمبيوتر (برنامج أو متصفح): لا كاميرا ماسح ولا واتساب مباشر
bool get isComputer => isDesktop || isWeb;

/// اسم الملف من مساره (يدعم / و \)
String baseName(String path) => path.split(RegExp(r'[\\/]')).last;

/// المجلد الأب للمسار
String dirName(String path) {
  final i = path.lastIndexOf(RegExp(r'[\\/]'));
  return i <= 0 ? path : path.substring(0, i);
}
