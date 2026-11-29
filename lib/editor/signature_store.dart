import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

/// التوقيعات المحفوظة على الجهاز فقط (صور PNG بخلفية شفافة)
class SignatureStore {
  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/signatures');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Future<List<File>> list() async {
    final d = await _dir();
    final files =
        d
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.png'))
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static Future<File> save(Uint8List png) async {
    final d = await _dir();
    final f = File(
      '${d.path}/sig_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await f.writeAsBytes(png);
    return f;
  }

  static Future<void> delete(File f) async {
    if (f.existsSync()) await f.delete();
  }

  static Future<ui.Image> load(File f) async {
    final codec = await ui.instantiateImageCodec(await f.readAsBytes());
    return (await codec.getNextFrame()).image;
  }
}
