import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import '../platform/env.dart';

/// شاشة رسم التوقيع بالإصبع. تعيد صورة PNG بخلفية شفافة ومقصوصة حول التوقيع.
class SignaturePadScreen extends StatefulWidget {
  const SignaturePadScreen({super.key});

  @override
  State<SignaturePadScreen> createState() => _SignaturePadScreenState();
}

class _SignaturePadScreenState extends State<SignaturePadScreen> {
  final List<List<Offset>> _strokes = [];
  Color _color = const Color(0xFF0D47A1);
  Size _size = Size.zero;
  static const _stroke = 3.5;

  Future<Uint8List?> _export() async {
    final pts = _strokes.expand((s) => s).toList();
    if (pts.isEmpty) return null;
    double minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
    for (final p in pts) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    const pad = 8.0,
        scale = 3.0; // دقة عالية حتى يبقى التوقيع واضحًا عند الطباعة
    final w = (maxX - minX + pad * 2), h = (maxY - minY + pad * 2);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(scale);
    final paint = Paint()
      ..color = _color
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in _strokes) {
      if (s.isEmpty) continue;
      final path = Path()
        ..moveTo(s.first.dx - minX + pad, s.first.dy - minY + pad);
      for (final p in s.skip(1)) {
        path.lineTo(p.dx - minX + pad, p.dy - minY + pad);
      }
      if (s.length == 1) {
        c.drawCircle(
          Offset(s.first.dx - minX + pad, s.first.dy - minY + pad),
          _stroke / 2,
          Paint()..color = _color,
        );
      } else {
        c.drawPath(path, paint);
      }
    }
    final img = await rec.endRecording().toImage(
      (w * scale).ceil(),
      (h * scale).ceil(),
    );
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ارسم توقيعك'),
        actions: [
          IconButton(
            tooltip: 'تراجع',
            icon: const Icon(Icons.undo),
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() => _strokes.removeLast()),
          ),
          IconButton(
            tooltip: 'مسح',
            icon: const Icon(Icons.delete_outline),
            onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('لون الحبر: '),
                for (final c in const [Color(0xFF0D47A1), Colors.black])
                  GestureDetector(
                    onTap: () => setState(() => _color = c),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _color == c
                              ? Colors.amber
                              : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: Colors.grey.shade400),
                borderRadius: BorderRadius.circular(12),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: LayoutBuilder(
                  builder: (context, cons) {
                    _size = cons.biggest;
                    return GestureDetector(
                      onPanStart: (d) =>
                          setState(() => _strokes.add([d.localPosition])),
                      onPanUpdate: (d) =>
                          setState(() => _strokes.last.add(d.localPosition)),
                      child: CustomPaint(
                        size: _size,
                        painter: _PadPainter(_strokes, _color, _stroke),
                        child: _strokes.isEmpty
                            ? Center(
                                child: Text(
                                  isComputer ? 'وقّع هنا بالماوس (اضغط واسحب)' : 'وقّع هنا بإصبعك',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 18,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: _strokes.isEmpty
                  ? null
                  : () async {
                      final png = await _export();
                      if (context.mounted) Navigator.pop(context, png);
                    },
              icon: const Icon(Icons.check),
              label: const Text('حفظ التوقيع'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PadPainter extends CustomPainter {
  _PadPainter(this.strokes, this.color, this.width);
  final List<List<Offset>> strokes;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final guide = Paint()
      ..color = Colors.grey.shade300
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(24, size.height * .7),
      Offset(size.width - 24, size.height * .7),
      guide,
    );
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length < 2) {
        if (s.isNotEmpty) {
          canvas.drawCircle(s.first, width / 2, Paint()..color = color);
        }
        continue;
      }
      final p = Path()..moveTo(s.first.dx, s.first.dy);
      for (final o in s.skip(1)) {
        p.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(p, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
