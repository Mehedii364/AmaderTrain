import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../providers/app_state.dart';

/// Demo video (v2.18.3 test): streams the approved A-to-Z final
/// video (720p) from the Amader Train website. Nothing downloads
/// until the user taps play. The narration is AI-generated and
/// positions shown are আনুমানিক (timetable estimates) — stated
/// under the player.
class DemoVideoScreen extends StatefulWidget {
  const DemoVideoScreen({super.key});

  static const String videoUrl =
      'https://mehedii364.github.io/AmaderTrain/assets/Amader-Train-Final-Video-720p.mp4';

  @override
  State<DemoVideoScreen> createState() => _DemoVideoScreenState();
}

class _DemoVideoScreenState extends State<DemoVideoScreen> {
  VideoPlayerController? _controller;
  bool _starting = false;
  bool _failed = false;

  Future<void> _start() async {
    if (_starting) return;
    setState(() {
      _starting = true;
      _failed = false;
    });
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(DemoVideoScreen.videoUrl),
    );
    try {
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _starting = false;
      });
      await controller.play();
    } catch (_) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _starting = false;
        _failed = true;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: Text(strings.get('demo_video'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: controller == null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        // Local poster only: nothing is fetched
                        // over the network until play is tapped.
                        Image.asset(
                          'assets/images/demo_poster.jpg',
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              const ColoredBox(
                            color: Color(0xFF0B3B2E),
                            child: Icon(
                              Icons.movie_outlined,
                              color: Colors.white54,
                              size: 56,
                            ),
                          ),
                        ),
                        Center(
                          child: _starting
                              ? const CircularProgressIndicator()
                              : IconButton(
                                  iconSize: 72,
                                  color: Colors.white,
                                  onPressed: _start,
                                  icon: const Icon(
                                    Icons.play_circle_fill,
                                  ),
                                ),
                        ),
                      ],
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        VideoPlayer(controller),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: ValueListenableBuilder<VideoPlayerValue>(
                            valueListenable: controller,
                            builder: (context, value, _) {
                              return Row(
                                children: [
                                  IconButton(
                                    color: Colors.white,
                                    onPressed: () {
                                      if (value.isPlaying) {
                                        controller.pause();
                                      } else {
                                        controller.play();
                                      }
                                    },
                                    icon: Icon(
                                      value.isPlaying
                                          ? Icons.pause
                                          : Icons.play_arrow,
                                    ),
                                  ),
                                  Text(
                                    '${_fmt(value.position)} / ${_fmt(value.duration)}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: VideoProgressIndicator(
                                      controller,
                                      allowScrubbing: true,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (_failed) ...[
            const SizedBox(height: 12),
            Text(strings.get('demo_video_failed')),
          ],
          const SizedBox(height: 16),
          Text(
            strings.get('demo_video_note'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
