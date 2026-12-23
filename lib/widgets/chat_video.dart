import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/chat_attachment.dart';
import '../theme/colors.dart';

/// Players for a video on this device and for one already sent.
VideoPlayerController localVideo(String path) => kIsWeb
    ? VideoPlayerController.networkUrl(Uri.parse(path))
    : VideoPlayerController.file(File(path));

VideoPlayerController remoteVideo(String url) =>
    VideoPlayerController.networkUrl(Uri.parse(url));

/// Some recordings do not say how long they are, and players then report a
/// meaningless number.
Duration? knownLength(Duration value) =>
    value > Duration.zero && value < const Duration(days: 1) ? value : null;

/// Plays one video with labelled controls. Nothing is loaded until it is shown.
class ChatVideoPlayer extends StatefulWidget {
  const ChatVideoPlayer({
    super.key,
    required this.open,
    this.autoPlay = false,
    this.onLength,
    this.failure,
  });

  final Future<VideoPlayerController> Function() open;
  final bool autoPlay;
  final ValueChanged<Duration?>? onLength;

  /// Extra help shown under the error, such as a download button.
  final Widget? failure;

  @override
  State<ChatVideoPlayer> createState() => _ChatVideoPlayerState();
}

class _ChatVideoPlayerState extends State<ChatVideoPlayer> {
  VideoPlayerController? _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    VideoPlayerController? controller;
    try {
      controller = await widget.open();
      await controller.initialize().timeout(const Duration(seconds: 30));
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      widget.onLength?.call(knownLength(controller.value.duration));
    } catch (error) {
      debugPrint('Video not loaded: $error');
      unawaited(controller?.dispose());
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!widget.autoPlay) return;
    try {
      await controller.play();
    } catch (error) {
      // Some browsers refuse to start on their own. Play still works.
      debugPrint('Video did not start by itself: $error');
    }
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_load());
  }

  Future<void> _toggle(VideoPlayerController controller) async {
    final value = controller.value;
    if (value.isPlaying) {
      await controller.pause();
      return;
    }
    if (value.isCompleted) await controller.seekTo(Duration.zero);
    await controller.play();
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      // Before the video is ready: a spinner, or an error
      return Center(
        child: _failed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    // Error text
                    'This video could not be played here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  // "Retry" button
                  TextButton.icon(
                    onPressed: _retry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                  ?widget.failure,
                ],
              )
            : CircularProgressIndicator(
                color: AppColors.textPrimary,
                semanticsLabel: 'Loading video',
              ),
      );
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final length = knownLength(value.duration);
        // The picture with the controls below
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              // Keeps the shape of the video
              child: AspectRatio(
                aspectRatio: value.aspectRatio,
                child: ExcludeSemantics(child: VideoPlayer(controller)),
              ),
            ),
            // Play button, slider and time
            Row(
              children: [
                // Play / Pause button
                IconButton(
                  key: const ValueKey('videoPlayButton'),
                  tooltip: value.isPlaying ? 'Pause video' : 'Play video',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => _toggle(controller),
                  icon: value.isBuffering && value.isPlaying
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          value.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: AppColors.textPrimary,
                          size: 30,
                        ),
                ),
                Expanded(
                  child: length == null
                      ? const SizedBox.shrink()
                      // Slider to jump to another moment
                      : Slider(
                          value: value.position.inMilliseconds
                              .clamp(0, length.inMilliseconds)
                              .toDouble(),
                          max: length.inMilliseconds.toDouble(),
                          activeColor: AppColors.accent,
                          semanticFormatterCallback: (position) => formatLength(
                            Duration(milliseconds: position.round()),
                          ),
                          onChanged: (position) => controller.seekTo(
                            Duration(milliseconds: position.round()),
                          ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  // Time played and total time
                  child: Text(
                    length == null
                        ? formatLength(value.position)
                        : '${formatLength(value.position)} / '
                              '${formatLength(length)}',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
