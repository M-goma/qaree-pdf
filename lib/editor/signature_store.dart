import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import '../platform/fs.dart';

/// التوقيعات المحفوظة على الجهاز فقط (صور PNG بخلفية شفافة)
class SignatureStore {
  static Future<String> _dir() async {
    final d = '${await Fs.appDir()}/signatures';
    await Fs.ensureDir(d);
    return d;
  }

  static Future<List<String>> list() async {
    final d = await _dir();
    return Fs.list(d).where((p) => p.endsWith('.png')).toList()..sort((a, b) => b.compareTo(a));
  }

  static Future<String> save(Uint8List png) async {
    final p = '${await _dir()}/sig_${DateTime.now().millisecondsSinceEpoch}.png';
    await Fs.write(p, png);
    return p;
  }

  /// توقيع من صورة (ممسوحة أو مصوّرة): نزيل الخلفية الفاتحة ونقص الأطراف الفارغة
  static Future<String?> saveFromImage(Uint8List bytes) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    var im = img.bakeOrientation(decoded);
    if (im.width > 1400) im = img.copyResize(im, width: 1400);
    im = im.convert(numChannels: 4);
    int minX = im.width, minY = im.height, maxX = -1, maxY = -1;
    for (final p in im) {
      final lum = (p.r * 0.299 + p.g * 0.587 + p.b * 0.114) / p.maxChannelValue;
      if (lum > 0.78) {
        p.a = 0;
      } else {
        p.a = p.maxChannelValue * ((0.78 - lum) / 0.25).clamp(0.35, 1.0);
        if (p.x < minX) minX = p.x;
        if (p.y < minY) minY = p.y;
        if (p.x > maxX) maxX = p.x;
        if (p.y > maxY) maxY = p.y;
      }
    }
    if (maxX < 0) return null;
    im = img.copyCrop(im, x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1);
    return save(Uint8List.fromList(img.encodePng(im)));
  }

  static Future<void> delete(String path) => Fs.delete(path);

  static Future<ui.Image> load(String path) async {
    final codec = await ui.instantiateImageCodec(await Fs.read(path));
    return (await codec.getNextFrame()).image;
  }
}
