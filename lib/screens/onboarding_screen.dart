import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ui/motion.dart';
import '../platform/env.dart';
import 'intro_video.dart';

class _Slide {
  const _Slide(this.icon, this.title, this.body, this.color);
  final IconData icon;
  final String title;
  final String body;
  final Color color;
}

final List<_Slide> _slides = isComputer
    ? const [
        _Slide(
          Icons.folder_copy,
          'كل ملفاتك في مكان واحد',
          'PDF ووورد وإكسل وباوربوينت في برنامج واحد. اسحب أي ملف وأفلته لفتحه، بلا إعلانات.',
          Color(0xFFC62828),
        ),
        _Slide(
          Icons.draw,
          'وقّع وعدّل بالماوس',
          'وقّع العقود، واملأ النماذج، وعدّل الكلام المكتوب في الملف نفسه.',
          Color(0xFF1565C0),
        ),
        _Slide(
          Icons.merge_type,
          'حوّل وادمج',
          'حوّل الصور وملفات أوفيس إلى PDF، وادمج الملفات ورتّب صفحاتها.',
          Color(0xFF2E7D32),
        ),
      ]
    : const [
  _Slide(
    Icons.folder_copy,
    'كل ملفاتك في مكان واحد',
    'PDF ووورد وإكسل وباوربوينت في تطبيق واحد، من جهازك أو من واتساب والبريد، بلا إعلانات.',
    Color(0xFFC62828),
  ),
  _Slide(
    Icons.draw,
    'وقّع وعدّل من موبايلك',
    'وقّع العقود، واملأ النماذج، وعدّل الكلام المكتوب في الملف نفسه.',
    Color(0xFF1565C0),
  ),
  _Slide(
    Icons.document_scanner,
    'امسح ضوئيًا وادمج',
    'صوّر أي ورقة فتصبح PDF، وادمج الملفات ورتّب صفحاتها.',
    Color(0xFF2E7D32),
  ),
];

/// شاشة الترحيب: 3 صفحات تتقلب كمكعب ثلاثي الأبعاد
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pc = PageController();
  double _page = 0;

  @override
  void initState() {
    super.initState();
    _pc.addListener(() => setState(() => _page = _pc.page ?? 0));
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = _page.round() == _slides.length - 1;
    final color = _slides[_page.round().clamp(0, _slides.length - 1)].color;
    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: .18),
              Theme.of(context).colorScheme.surface,
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: AlignmentDirectional.topEnd,
                child: TextButton(
                  onPressed: widget.onDone,
                  child: const Text('تخطي'),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pc,
                  itemCount: _slides.length,
                  itemBuilder: (context, i) {
                    // تأثير المكعب: كل صفحة تدور حول حافتها
                    final delta = (i - _page).clamp(-1.0, 1.0);
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    final angle = delta * (math.pi / 2.4) * (rtl ? -1 : 1);
                    return Transform(
                      alignment: delta > 0 == rtl
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0012)
                        ..rotateY(angle),
                      child: Opacity(
                        opacity: (1 - delta.abs() * 0.6).clamp(0.0, 1.0),
                        child: _SlideView(slide: _slides[i], showVideo: i == 0),
                      ),
                    );
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _slides.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: _page.round() == i ? 26 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _page.round() == i
                            ? color
                            : color.withValues(alpha: .3),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: color,
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: last
                      ? widget.onDone
                      : () => _pc.nextPage(
                          duration: const Duration(milliseconds: 600),
                          curve: Curves.easeInOutCubic,
                        ),
                  child: Text(
                    last ? 'ابدأ الآن' : 'التالي',
                    style: const TextStyle(fontSize: 18, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  const _SlideView({required this.slide, this.showVideo = false});
  final _Slide slide;
  final bool showVideo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Float3D(
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [slide.color.withValues(alpha: .9), slide.color],
                  center: const Alignment(-0.3, -0.4),
                ),
                boxShadow: [
                  BoxShadow(
                    color: slide.color.withValues(alpha: .45),
                    blurRadius: 40,
                    offset: const Offset(0, 22),
                  ),
                ],
              ),
              child: Icon(slide.icon, size: 84, color: Colors.white),
            ),
          ),
          const SizedBox(height: 48),
          Text(
            slide.title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Text(
            slide.body,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.7,
            ),
          ),
          if (showVideo) ...[
            const SizedBox(height: 24),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: slide.color,
                side: BorderSide(color: slide.color, width: 1.5),
                minimumSize: const Size(0, 50),
                padding: const EdgeInsets.symmetric(horizontal: 22),
              ),
              onPressed: () => openIntroVideo(context),
              icon: const Icon(Icons.play_circle_fill),
              label: const Text('شاهد الفيديو ($kIntroLength)'),
            ),
          ],
        ],
      ),
    );
  }
}
