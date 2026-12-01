import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'env.dart';

class Fs {
  static Future<void> init() async {}

  /// مكان ملفات التطبيق (على الكمبيوتر: مجلد بيانات البرنامج، لا يزحم «المستندات»)
  static Future<String> appDir() async =>
      (isDesktop ? await getApplicationSupportDirectory() : await getApplicationDocumentsDirectory()).path;

  static Future<String> tempDir() async => (await getTemporaryDirectory()).path;

  static Future<void> ensureDir(String dir) async {
    final d = Directory(dir);
    if (!d.existsSync()) await d.create(recursive: true);
  }

  static Future<Uint8List> read(String path) => File(path).readAsBytes();
  static Future<void> write(String path, List<int> bytes) async {
    await File(path).parent.create(recursive: true);
    await File(path).writeAsBytes(bytes, flush: true);
  }

  static bool exists(String path) => File(path).existsSync();
  static int size(String path) => File(path).lengthSync();
  static DateTime? modified(String path) => exists(path) ? File(path).lastModifiedSync() : null;

  static Future<void> delete(String path) async {
    final f = File(path);
    if (f.existsSync()) await f.delete();
  }

  static Future<void> rename(String from, String to) => File(from).rename(to);
  static Future<void> copy(String from, String to) => File(from).copy(to);

  /// الملفات داخل مجلد (بدون المجلدات الفرعية)
  static List<String> list(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    return d.listSync().whereType<File>().map((f) => f.path).toList();
  }
}
