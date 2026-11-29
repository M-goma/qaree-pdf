import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// بطاقة تميل ثلاثيًا (3D) تحت الإصبع، ثم ترجع بنعومة
class Tilt3D extends StatefulWidget {
  const Tilt3D({
    super.key,
    required this.child,
    this.onTap,
    this.maxAngle = 0.22,
  });
  final Widget child;
  final VoidCallback? onTap;
  final double maxAngle; // بالراديان

  @override
  State<Tilt3D> createState() => _Tilt3DState();
}

class _Tilt3DState extends State<Tilt3D> with SingleTickerProviderStateMixin {
  late final AnimationController _back =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 420),
      )..addListener(
        () => setState(() {
          final t = Curves.elasticOut.transform(_back.value);
          _rx = _fromX * (1 - t);
          _ry = _fromY * (1 - t);
          _scale = 1 - (1 - _fromScale) * (1 - t);
        }),
      );
  double _rx = 0, _ry = 0, _scale = 1;
  double _fromX = 0, _fromY = 0, _fromScale = 1;

  void _press(Offset local, Size size) {
    _back.stop();
    final dx = (local.dx / size.width - .5) * 2; // -1..1
    final dy = (local.dy / size.height - .5) * 2;
    setState(() {
      _ry = dx * widget.maxAngle;
      _rx = -dy * widget.maxAngle;
      _scale = 0.96;
    });
  }

  void _release() {
    _fromX = _rx;
    _fromY = _ry;
    _fromScale = _scale;
    _back.forward(from: 0);
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, cons) {
        final size = Size(
          cons.maxWidth.isFinite ? cons.maxWidth : 100,
          cons.maxHeight.isFinite ? cons.maxHeight : 100,
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _press(d.localPosition, context.size ?? size),
          onPanUpdate: (d) => _press(d.localPosition, context.size ?? size),
          onTapUp: (_) {
            _release();
            HapticFeedback.selectionClick();
            widget.onTap?.call();
          },
          onTapCancel: _release,
          onPanEnd: (_) => _release(),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0015) // منظور
              ..rotateX(_rx)
              ..rotateY(_ry)
              ..scaleByDouble(_scale, _scale, 1, 1),
            child: widget.child,
          ),
        );
      },
    );
  }
}

/// ظهور متتابع: انزلاق + تلاشٍ + ميل خفيف، مع تأخير حسب الترتيب
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.offset = 28,
  });
  final Widget child;
  final int index;
  final double offset;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: 60 * widget.index.clamp(0, 10)), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_c.value);
        return Opacity(
          opacity: t,
          child: Transform(
            alignment: Alignment.topCenter,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..translateByDouble(0, widget.offset * (1 - t), 0, 1)
              ..rotateX(0.35 * (1 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// أيقونة تطفو وتدور ببطء في الفراغ (للشاشات الفارغة)
class Float3D extends StatefulWidget {
  const Float3D({super.key, required this.child});
  final Widget child;

  @override
  State<Float3D> createState() => _Float3DState();
}

class _Float3DState extends State<Float3D> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final a = _c.value * 2 * math.pi;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.002)
            ..translateByDouble(0, math.sin(a) * 8, 0, 1)
            ..rotateY(math.sin(a) * 0.45)
            ..rotateX(math.cos(a) * 0.12),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// دوران ثلاثي الأبعاد مستمر حول المحور الرأسي (مثل العملة)
class Spin3D extends StatefulWidget {
  const Spin3D({super.key, required this.child, this.seconds = 5});
  final Widget child;
  final int seconds;

  @override
  State<Spin3D> createState() => _Spin3DState();
}

class _Spin3DState extends State<Spin3D> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(seconds: widget.seconds),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.002)
          ..rotateY(_c.value * 2 * math.pi),
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// تدرّج لوني يتحرك ببطء (لبطاقة العرض المميزة)
class AnimatedGradient extends StatefulWidget {
  const AnimatedGradient({
    super.key,
    required this.colors,
    required this.child,
    this.radius = 20,
  });
  final List<Color> colors;
  final Widget child;
  final double radius;

  @override
  State<AnimatedGradient> createState() => _AnimatedGradientState();
}

class _AnimatedGradientState extends State<AnimatedGradient>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = _c.value;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1 + t, -1),
              end: Alignment(1, 1 - t),
              colors: widget.colors,
            ),
            boxShadow: [
              BoxShadow(
                color: widget.colors.first.withValues(alpha: .35),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}
