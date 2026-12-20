import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../platform/env.dart';
import '../platform/fs.dart';
import '../services/update_service.dart';

/// الفيديو التعريفي المدمج في التطبيق (720×1280، نحو 3.4 ميجا)
const kIntroAsset = 'assets/video/intro.mp4';
const kIntroPoster = 'assets/video/intro_poster.jpg';
const kIntroLength = '١:١٥';

const _shareText =
    'جرّب «قارئ الملفات»: اقرأ PDF ووورد وإكسل وباوربوينت، ووقّع وحوّل ملفاتك، مجانًا وبلا إعلانات.\n$kStoreUrl';

/// ينسخ الفيديو من داخل التطبيق إلى ملف مؤقت (للمشاركة أو للمشغّل الخارجي)
Future<String> _introFile() async {
  final path = '${await Fs.tempDir()}/qaree_intro.mp4';
  if (!Fs.exists(path)) {
    final data = await rootBundle.load(kIntroAsset);
    await Fs.write(path, data.buffer.asUint8List());
  }
  return path;
}

/// يفتح الفيديو التعريفي: داخل التطبيق، أو بمشغّل الويندوز لأن
/// مشغّل فيديو Flutter لا يعمل على الويندوز
Future<void> openIntroVideo(BuildContext context) async {
  if (isDesktop) {
    await launchUrl(Uri.file(await _introFile()));
    return;
  }
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const IntroVideoScreen(),
    ),
  );
}

/// يرسل الفيديو نفسه مع رابط التحميل (أندرويد)، أو الرابط وحده (الكمبيوتر)
Future<void> shareIntroVideo() async {
  if (isAndroid) {
    final path = await _introFile();
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'video/mp4')],
        fileNameOverrides: const ['قارئ الملفات.mp4'],
        text: _shareText,
      ),
    );
    return;
  }
  await SharePlus.instance.share(
    ShareParams(text: '$_shareText\nللكمبيوتر: $kWebAppUrl'),
  );
}

/// مشغّل ملء الشاشة مع كتم الصوت وزر المشاركة
class IntroVideoScreen extends StatefulWidget {
  const IntroVideoScreen({super.key});

  @override
  State<IntroVideoScreen> createState() => _IntroVideoScreenState();
}

class _IntroVideoScreenState extends State<IntroVideoScreen> {
  late final VideoPlayerController _c = VideoPlayerController.asset(kIntroAsset);
  bool _failed = false;
  // المتصفح يمنع التشغيل التلقائي بالصوت، فنبدأ صامتين هناك
  bool _muted = isWeb;

  @override
  void initState() {
    super.initState();
    _c.addListener(_tick);
    _c.initialize().then((_) async {
      await _c.setVolume(_muted ? 0 : 1);
      await _c.play();
      if (mounted) setState(() {});
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c.removeListener(_tick);
    _c.dispose();
    super.dispose();
  }

  bool get _ended =>
      _c.value.isInitialized &&
      _c.value.position >= _c.value.duration - const Duration(milliseconds: 200);

  void _toggle() {
    if (!_c.value.isInitialized) return;
    if (_ended) {
      _c.seekTo(Duration.zero);
      _c.play();
    } else if (_c.value.isPlaying) {
      _c.pause();
    } else {
      _c.play();
    }
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _c.setVolume(_muted ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    final paused = v.isInitialized && (!v.isPlaying || _ended);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: _toggle,
                child: Center(
                  child: _failed
                      ? const Text(
                          'تعذّر تشغيل الفيديو على هذا الجهاز',
                          style: TextStyle(color: Colors.white),
                        )
                      : v.isInitialized
                      ? AspectRatio(
                          aspectRatio: v.aspectRatio,
                          child: VideoPlayer(_c),
                        )
                      : const CircularProgressIndicator(color: Colors.white),
                ),
              ),
            ),
            if (paused)
              Center(
                child: IgnorePointer(
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _ended ? Icons.replay : Icons.play_arrow,
                      size: 48,
                      color: const Color(0xFFC62828),
                    ),
                  ),
                ),
              ),
            PositionedDirectional(
              top: 8,
              start: 8,
              end: 8,
              child: Row(
                children: [
                  _RoundButton(
                    icon: Icons.close,
                    tooltip: 'إغلاق',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  _RoundButton(
                    icon: _muted ? Icons.volume_off : Icons.volume_up,
                    tooltip: _muted ? 'تشغيل الصوت' : 'كتم الصوت',
                    onTap: _toggleMute,
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (v.isInitialized)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: VideoProgressIndicator(
                        _c,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        colors: const VideoProgressColors(
                          playedColor: Colors.white,
                          bufferedColor: Colors.white38,
                          backgroundColor: Colors.white24,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(54),
                      textStyle: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    onPressed: shareIntroVideo,
                    icon: const Icon(Icons.share),
                    label: Text(
                      isAndroid ? 'أرسل الفيديو لأصدقائك' : 'شارك البرنامج مع أصدقائك',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black45,
    shape: const CircleBorder(),
    child: IconButton(
      icon: Icon(icon, color: Colors.white),
      tooltip: tooltip,
      onPressed: onTap,
    ),
  );
}

/// بطاقة «تعرّف على البرنامج في دقيقة» بصورة مصغّرة وزر تشغيل
class IntroVideoCard extends StatelessWidget {
  const IntroVideoCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openIntroVideo(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 720 / 467,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(kIntroPoster, fit: BoxFit.cover),
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .93),
                        shape: BoxShape.circle,
                        boxShadow: const [
                          BoxShadow(color: Colors.black38, blurRadius: 16, offset: Offset(0, 6)),
                        ],
                      ),
                      child: const Icon(Icons.play_arrow, size: 40, color: Color(0xFFC62828)),
                    ),
                  ),
                  PositionedDirectional(
                    end: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        kIntroLength,
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const ListTile(
              title: Text(
                'تعرّف على البرنامج في دقيقة',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text('كل المميزات بالصورة والحركة'),
            ),
          ],
        ),
      ),
    );
  }
}
