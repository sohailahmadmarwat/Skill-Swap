import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/chat_attachment.dart';
import '../services/chat_media_service.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import 'chat_video.dart';
import 'network_photo.dart';

/// Where an attachment comes from.
enum _Source { gallery, camera, video, recordVideo, document }

void _showError(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

bool get hasCamera =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Asks for a photo, video or document and shows it for confirmation. Returns
/// null when cancelled. [camera] goes straight to taking a photo.
Future<OutgoingMedia?> pickChatMedia(
  BuildContext context, {
  bool camera = false,
}) async {
  // One choice in the bottom sheet: icon, title and small text
  Widget option(
    BuildContext sheet,
    _Source source,
    IconData icon,
    String title, [
    String? subtitle,
  ]) => ListTile(
    key: ValueKey('attach-${source.name}'),
    leading: Icon(icon, color: AppColors.primary),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    onTap: () => Navigator.pop(sheet, source),
  );

  final source = camera
      ? _Source.camera
      : await showModalBottomSheet<_Source>(
          context: context,
          backgroundColor: AppColors.surface,
          isScrollControlled: true,
          // Bottom sheet: photo, camera, video or document
          builder: (sheet) => SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  option(sheet, _Source.gallery, Icons.photo_outlined, 'Photo'),
                  if (hasCamera)
                    option(
                      sheet,
                      _Source.camera,
                      Icons.photo_camera_outlined,
                      'Take a photo',
                    ),
                  option(
                    sheet,
                    _Source.video,
                    Icons.video_library_outlined,
                    'Video',
                    'Up to 100 MB',
                  ),
                  if (hasCamera)
                    option(
                      sheet,
                      _Source.recordVideo,
                      Icons.videocam_outlined,
                      'Record a video',
                      'Up to 30 seconds',
                    ),
                  option(
                    sheet,
                    _Source.document,
                    Icons.description_outlined,
                    'Document',
                    'Word, PDF, PowerPoint, Excel or text, up to 10 MB',
                  ),
                  // "Cancel" row
                  ListTile(
                    leading: const Icon(Icons.close_rounded),
                    title: const Text('Cancel'),
                    onTap: () => Navigator.pop(sheet),
                  ),
                ],
              ),
            ),
          ),
        );
  if (source == null || !context.mounted) return null;

  OutgoingMedia? media;
  String? videoPath;
  try {
    switch (source) {
      case _Source.document:
        media = await _pickDocument();
      case _Source.video || _Source.recordVideo:
        final video = await _pickVideo(source);
        media = video?.$1;
        videoPath = video?.$2;
      case _Source.gallery || _Source.camera:
        media = await _pickImage(source);
    }
  } on FormatException catch (error) {
    if (context.mounted) _showError(context, error.message);
    return null;
  } catch (error) {
    debugPrint('Could not open the picker: $error');
    if (context.mounted) {
      _showError(
        context,
        'Could not open that. Allow photo or camera access in your device '
        'settings, then try again.',
      );
    }
    return null;
  }
  if (media == null || !context.mounted) return null;
  final problem = media.problem;
  if (problem != null) {
    _showError(context, problem);
    return null;
  }
  final chosen = media;
  Duration? length;
  final confirmed = await showDialog<bool>(
    context: context,
    // Preview before sending
    builder: (dialog) => AlertDialog(
      title: Text(switch (chosen.kind) {
        AttachmentKind.image => 'Send this photo?',
        AttachmentKind.video => 'Send this video?',
        _ => 'Send this document?',
      }),
      content: chosen.kind == AttachmentKind.video
          ? SizedBox(
              width: 320,
              height: 340,
              child: Column(
                children: [
                  // The video, playable before it is sent
                  Expanded(
                    child: ChatVideoPlayer(
                      open: () async => localVideo(videoPath!),
                      onLength: (value) => length = value,
                    ),
                  ),
                  Text(formatBytes(chosen.size)),
                ],
              ),
            )
          : chosen.kind == AttachmentKind.image
          ? ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              // The photo, made to fit
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  chosen.bytes,
                  semanticLabel: 'Photo to send',
                  errorBuilder: (_, _, _) =>
                      const Text('This photo cannot be previewed.'),
                ),
              ),
            )
          // Name and size of a document
          : Text('${chosen.name}\n${formatBytes(chosen.size)}'),
      actions: [
        // "Cancel" button
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Cancel'),
        ),
        // "Send" button
        ElevatedButton(
          key: const ValueKey('confirmSendAttachment'),
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Send'),
        ),
      ],
    ),
  );
  if (confirmed != true) return null;
  return length == null ? chosen : chosen.withDuration(length);
}

Future<OutgoingMedia?> _pickImage(_Source source) async {
  final file = await ImagePicker().pickImage(
    source: source == _Source.camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 2048,
    maxHeight: 2048,
    imageQuality: 85,
  );
  if (file == null) return null;
  final type = ChatAttachment.imageTypes[ChatAttachment.extensionOf(file.name)];
  final mimeType = file.mimeType;
  final contentType = ChatAttachment.imageTypes.containsValue(mimeType)
      ? mimeType!
      : type;
  if (contentType == null) {
    throw const FormatException(
      'That picture type is not supported. Choose a JPG, PNG, WebP or GIF.',
    );
  }
  return OutgoingMedia(
    kind: AttachmentKind.image,
    name: file.name,
    contentType: contentType,
    bytes: await file.readAsBytes(),
  );
}

Future<(OutgoingMedia, String)?> _pickVideo(_Source source) async {
  final file = await ImagePicker().pickVideo(
    source: source == _Source.recordVideo
        ? ImageSource.camera
        : ImageSource.gallery,
    maxDuration: source == _Source.recordVideo
        ? ChatAttachment.maxVideoRecording
        : null,
  );
  if (file == null) return null;
  final mimeType = file.mimeType;
  final contentType = ChatAttachment.videoTypes.containsValue(mimeType)
      ? mimeType!
      : ChatAttachment.videoTypes[ChatAttachment.extensionOf(file.name)];
  if (contentType == null) {
    throw const FormatException(
      'That video type is not supported. Choose an MP4, MOV, WebM or 3GP.',
    );
  }
  final size = await file.length();
  // A browser has no file path to send from. Check the size before reading.
  final readNow = kIsWeb && size <= ChatAttachment.maxVideoBytes;
  return (
    readNow
        ? OutgoingMedia(
            kind: AttachmentKind.video,
            name: file.name,
            contentType: contentType,
            bytes: await file.readAsBytes(),
          )
        : OutgoingMedia.fromFile(
            kind: AttachmentKind.video,
            name: file.name,
            contentType: contentType,
            filePath: file.path,
            size: size,
          ),
    file.path,
  );
}

Future<OutgoingMedia?> _pickDocument() async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ChatAttachment.documentTypes.keys.toList(),
    withData: true,
  );
  final file = result?.files.single;
  if (file == null) return null;
  final contentType =
      ChatAttachment.documentTypes[ChatAttachment.extensionOf(file.name)];
  final bytes = file.bytes;
  if (contentType == null || bytes == null) {
    throw const FormatException(
      'That file type cannot be sent. Use Word, PDF, PowerPoint, Excel or '
      'text.',
    );
  }
  return OutgoingMedia(
    kind: AttachmentKind.file,
    name: file.name,
    contentType: contentType,
    bytes: bytes,
  );
}

/// Shows a received or sent attachment inside a message bubble.
class AttachmentView extends StatelessWidget {
  const AttachmentView({
    super.key,
    required this.attachment,
    required this.media,
  });

  final ChatAttachment attachment;
  final ChatMediaService media;

  @override
  Widget build(BuildContext context) => switch (attachment.kind) {
    AttachmentKind.image => _ImageAttachment(attachment, media),
    AttachmentKind.video => _VideoAttachment(attachment, media),
    AttachmentKind.voice => _VoiceAttachment(attachment, media),
    AttachmentKind.file => _FileAttachment(attachment, media),
  };
}

/// A photo in the chat. Tapping it opens it full size.
class _ImageAttachment extends StatelessWidget {
  const _ImageAttachment(this.attachment, this.media);

  final ChatAttachment attachment;
  final ChatMediaService media;

  void _open(BuildContext context) {
    showDialog<void>(
      context: context,
      useSafeArea: false,
      // The full-size page
      builder: (dialog) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          // Close button
          leading: IconButton(
            tooltip: 'Close photo',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(dialog),
          ),
          title: const Text('Photo'),
        ),
        body: _FullPhoto(attachment, media),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = media.photoUrl(attachment);
    // The small photo inside the bubble
    return SizedBox(
      width: 230,
      height: 190,
      child: Semantics(
        button: true,
        label: 'Photo. Open full size',
        onTap: () => _open(context),
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () => _open(context),
          // Rounded corners
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: url == null
                ? _PhotoBytes(attachment, media)
                : NetworkPhoto(
                    url,
                    width: 230,
                    height: 190,
                    loading: const Center(child: CircularProgressIndicator()),
                    // Opening it tries again and explains the problem.
                    fallback: Center(
                      // Text when the photo could not be loaded
                      child: Text(
                        'Photo not loaded. Tap to try again.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textPrimary),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The full photo; pinch to zoom.
class _FullPhoto extends StatelessWidget {
  const _FullPhoto(this.attachment, this.media);

  final ChatAttachment attachment;
  final ChatMediaService media;

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    maxScale: 5,
    child: Center(child: _PhotoBytes(attachment, media, fit: BoxFit.contain)),
  );
}

/// The photo exactly as it was sent.
class _PhotoBytes extends StatefulWidget {
  const _PhotoBytes(this.attachment, this.media, {this.fit = BoxFit.cover});

  final ChatAttachment attachment;
  final ChatMediaService media;
  final BoxFit fit;

  @override
  State<_PhotoBytes> createState() => _PhotoBytesState();
}

class _PhotoBytesState extends State<_PhotoBytes> {
  late Future<Uint8List?> _bytes = widget.media.imageBytes(widget.attachment);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snapshot) {
      final bytes = snapshot.data;
      if (bytes != null) {
        // The photo
        return Image.memory(bytes, fit: widget.fit, semanticLabel: 'Photo');
      }
      if (snapshot.hasError) {
        // "Retry" button
        return TextButton.icon(
          onPressed: () => setState(() {
            _bytes = widget.media.imageBytes(widget.attachment);
          }),
          icon: const Icon(Icons.refresh),
          label: const Text('Photo not loaded. Retry'),
        );
      }
      // Loading circle
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Loading photo'),
      );
    },
  );
}

/// A video is only downloaded when someone chooses to watch it.
class _VideoAttachment extends StatelessWidget {
  const _VideoAttachment(this.attachment, this.media);

  final ChatAttachment attachment;
  final ChatMediaService media;

  void _open(BuildContext context) {
    unawaited(_VoiceAttachmentState._playing?._player?.pause());
    showDialog<void>(
      context: context,
      useSafeArea: false,
      // The page that plays the video
      builder: (dialog) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          // Close button
          leading: IconButton(
            tooltip: 'Close video',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(dialog),
          ),
          title: const Text('Video'),
        ),
        body: SafeArea(
          child: Center(
            // The player
            child: ChatVideoPlayer(
              autoPlay: true,
              open: () async =>
                  remoteVideo(await media.downloadUrl(attachment)),
              failure: Builder(
                // Fallback when this device cannot play it
                builder: (context) => TextButton.icon(
                  onPressed: () => openAttachment(context, attachment, media),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: const Text('Open in another app'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final length = attachment.duration;
    final details = [
      if (length != null) formatLength(length),
      attachment.sizeLabel,
    ].join(' · ');
    return Semantics(
      button: true,
      label: 'Video, $details. Tap to play',
      excludeSemantics: true,
      onTap: () => _open(context),
      child: Material(
        color: Colors.black45,
        borderRadius: BorderRadius.circular(12),
        // Dark box with a play icon and the length
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _open(context),
          child: SizedBox(
            width: 230,
            height: 130,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Play icon
                Icon(
                  Icons.play_circle_outline_rounded,
                  color: AppColors.textPrimary,
                  size: 52,
                ),
                const SizedBox(height: 6),
                // "Video" with length and size
                Text(
                  'Video · $details',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A voice message: play button, progress line and time.
class _VoiceAttachment extends StatefulWidget {
  const _VoiceAttachment(this.attachment, this.media);

  final ChatAttachment attachment;
  final ChatMediaService media;

  @override
  State<_VoiceAttachment> createState() => _VoiceAttachmentState();
}

class _VoiceAttachmentState extends State<_VoiceAttachment> {
  /// Starting one voice message pauses the one that was playing.
  static _VoiceAttachmentState? _playing;

  AudioPlayer? _player;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Duration _position = Duration.zero;
  bool _isPlaying = false;
  bool _loading = false;

  /// What the player found. Covers messages saved without a length.
  Duration _playerLength = Duration.zero;

  Duration get _length {
    final saved = widget.attachment.duration ?? Duration.zero;
    final length = saved > Duration.zero ? saved : _playerLength;
    // Less than a second still reads as one, never as 0:00.
    return length > Duration.zero && length < const Duration(seconds: 1)
        ? const Duration(seconds: 1)
        : length;
  }

  Future<void> _toggle() async {
    if (_loading) return;
    final existing = _player;
    if (_isPlaying) {
      await existing?.pause();
      return;
    }
    if (_playing != this) await _playing?._player?.pause();
    _playing = this;
    if (existing != null && _position > Duration.zero) {
      await existing.resume();
      return;
    }
    setState(() => _loading = true);
    try {
      final url = await widget.media.downloadUrl(widget.attachment);
      if (!mounted) return;
      final player = existing ?? _createPlayer();
      await player.play(
        UrlSource(url, mimeType: widget.attachment.contentType),
      );
    } catch (error) {
      if (mounted) {
        _showError(
          context,
          friendlyError(error, action: 'play this voice message'),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  AudioPlayer _createPlayer() {
    final player = AudioPlayer();
    _player = player;
    _subscriptions
      ..add(
        player.onPlayerStateChanged.listen((state) {
          if (mounted) {
            setState(() => _isPlaying = state == PlayerState.playing);
          }
        }),
      )
      ..add(
        player.onDurationChanged.listen((value) {
          if (mounted) setState(() => _playerLength = value);
        }),
      )
      ..add(
        player.onPositionChanged.listen((value) {
          if (mounted) setState(() => _position = value);
        }),
      )
      ..add(
        player.onPlayerComplete.listen((_) {
          if (mounted) setState(() => _position = Duration.zero);
        }),
      );
    return player;
  }

  @override
  void dispose() {
    if (_playing == this) _playing = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _length.inMilliseconds;
    final showPosition = _isPlaying || _position > Duration.zero;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Play / Pause button
        IconButton(
          tooltip: _isPlaying ? 'Pause voice message' : 'Play voice message',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: _toggle,
          icon: _loading
              // Spinner while loading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.textPrimary,
                  ),
                )
              : Icon(
                  _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: AppColors.textPrimary,
                  size: 30,
                ),
        ),
        Flexible(
          child: SizedBox(
            width: 120,
            // Progress line
            child: LinearProgressIndicator(
              value: total == 0
                  ? 0
                  : (_position.inMilliseconds / total).clamp(0, 1).toDouble(),
              color: AppColors.textPrimary,
              backgroundColor: AppColors.border,
            ),
          ),
        ),
        const SizedBox(width: 10),
        // Time played, or the full length
        Text(
          showPosition
              ? formatLength(_position)
              : _length > Duration.zero
              ? formatLength(_length)
              : 'Voice',
          semanticsLabel: 'Voice message, ${formatLength(_length)}',
          style: TextStyle(color: AppColors.textPrimary, fontSize: 12.5),
        ),
      ],
    );
  }
}

/// Opens or saves a file with another app.
Future<void> openAttachment(
  BuildContext context,
  ChatAttachment attachment,
  ChatMediaService media,
) async {
  try {
    final url = Uri.parse(await media.downloadUrl(attachment));
    final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      _showError(context, 'No app on this device can open the file.');
    }
  } catch (error) {
    if (context.mounted) {
      _showError(context, friendlyError(error, action: 'open this file'));
    }
  }
}

/// A document: icon, name and size. Tapping it downloads the file.
class _FileAttachment extends StatelessWidget {
  const _FileAttachment(this.attachment, this.media);

  final ChatAttachment attachment;
  final ChatMediaService media;

  Future<void> _open(BuildContext context) =>
      openAttachment(context, attachment, media);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label:
        'Document ${attachment.name}, ${attachment.sizeLabel}. Tap to download',
    excludeSemantics: true,
    onTap: () => _open(context),
    child: InkWell(
      onTap: () => _open(context),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        // Icon, then name and size
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // File icon
            Icon(
              Icons.description_outlined,
              color: AppColors.textPrimary,
              size: 30,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // File name
                  Text(
                    attachment.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  // File size
                  Text(
                    '${attachment.sizeLabel} · Tap to download',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
