import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// خطوة في الجولة التعريفية: عنصر يُضاء + شرح قصير
class TourStep {
  const TourStep({
    required this.key,
    required this.title,
    required this.body,
    required this.icon,
    this.radius = 20,
    this.padding = 6,
  });
  final GlobalKey key;
  final String title;
  final String body;
  final IconData icon;
  final double radius;
  final double padding;
}

/// يعرض الجولة فوق الشاشة الحالية. يعيد true لو أكملها المستخدم، false لو تخطاها
Future<bool> showTour(BuildContext context, List<TourStep> steps) {
  final visible = steps.where((s) => s.key.currentContext != null).toList();
  if (visible.isEmpty) return Future.value(false);
  final done = Completer<bool>();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _TourOverlay(
      steps: visible,
      onFinish: (completed) {
        entry.remove();
        if (!done.isCompleted) done.complete(completed);
      },
    ),
  );
  Overlay.of(context, rootOverlay: true).insert(entry);
  return done.future;
}

class _TourOverlay extends StatefulWidget {
  const _TourOverlay({required this.steps, required this.onFinish});
  final List<TourStep> steps;
  final void Function(bool completed) onFinish;

  @override
  State<_TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<_TourOverlay> {
  int _i = 0;

  Rect _rectOf(TourStep s) {
    final box = s.key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return Rect.zero;
    final o = box.localToGlobal(Offset.zero);
    return (o & box.size).inflate(s.padding);
  }

  void _next() {
    HapticFeedback.selectionClick();
    if (_i < widget.steps.length - 1) {
      setState(() => _i++);
    } else {
      widget.onFinish(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.steps[_i];
    final target = _rectOf(step);
    final size = MediaQuery.sizeOf(context);
    final scheme = Theme.of(context).colorScheme;
    final last = _i == widget.steps.length - 1;
    // نضع البطاقة في المساحة الأكبر: تحت العنصر أو فوقه
    final below = target.center.dy < size.height * 0.55;
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // تعتيم مع فتحة حول العنصر (حركة ناعمة بين الخطوات)
          Positioned.fill(
            child: GestureDetector(
              onTap: _next,
              child: TweenAnimationBuilder<Rect?>(
                tween: RectTween(end: target),
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic,
                builder: (_, r, _) => CustomPaint(
                  painter: _HolePainter(r ?? target, step.radius),
                ),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
            left: 16,
            right: 16,
            top: below ? (target.bottom + 14).clamp(0.0, size.height - 220) : null,
            bottom: below ? null : (size.height - target.top + 14).clamp(0.0, size.height - 220),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 24, offset: Offset(0, 10))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: scheme.primaryContainer,
                        child: Icon(step.icon, color: scheme.primary, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(step.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Text(step.body, style: const TextStyle(height: 1.7)),
                    const SizedBox(height: 6),
                    Row(children: [
                      if (!last)
                        TextButton(
                          onPressed: () => widget.onFinish(false),
                          child: Text('تخطي', style: TextStyle(color: scheme.outline)),
                        ),
                      const Spacer(),
                      for (var k = 0; k < widget.steps.length; k++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          width: k == _i ? 18 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: k == _i ? scheme.primary : scheme.outlineVariant,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _next,
                        child: Text(last ? 'فهمت' : 'التالي'),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HolePainter extends CustomPainter {
  _HolePainter(this.hole, this.radius);
  final Rect hole;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(hole, Radius.circular(radius));
    final path = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addRRect(r),
    );
    canvas.drawPath(path, Paint()..color = const Color(0xC00A0A14));
    canvas.drawRRect(
      r,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant _HolePainter old) => old.hole != hole || old.radius != radius;
}
