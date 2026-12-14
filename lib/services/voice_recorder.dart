import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../models/chat_attachment.dart';
import 'chat_media_service.dart';

/// Thrown when the user has not allowed the microphone.
class MicrophoneDenied implements Exception {
  const MicrophoneDenied();
}

/// Records one voice message at a time. Widget tests provide a fake.
abstract class VoiceRecorder {
  Future<void> start();
  Future<OutgoingMedia> stop(Duration length);
  Future<void> cancel();
  Future<void> dispose();
}

class DeviceVoiceRecorder implements VoiceRecorder {
  final AudioRecorder _recorder = AudioRecorder();
  bool _wav = false;

  @override
  Future<void> start() async {
    if (!await _recorder.hasPermission()) throw const MicrophoneDenied();
    // AAC plays on every phone and browser. Browsers that cannot record it
    // use WAV, which also plays everywhere but is larger.
    _wav = !await _recorder.isEncoderSupported(AudioEncoder.aacLc);
    final extension = _wav ? 'wav' : 'm4a';
    final path = kIsWeb
        ? ''
        : '${(await getTemporaryDirectory()).path}/voice_'
              '${DateTime.now().millisecondsSinceEpoch}.$extension';
    await _recorder.start(
      RecordConfig(
        encoder: _wav ? AudioEncoder.wav : AudioEncoder.aacLc,
        sampleRate: _wav ? 16000 : 44100,
        bitRate: 64000,
        numChannels: 1,
      ),
      path: path,
    );
  }

  @override
  Future<OutgoingMedia> stop(Duration length) async {
    final path = await _recorder.stop();
    if (path == null) throw StateError('Nothing was recorded.');
    return OutgoingMedia(
      kind: AttachmentKind.voice,
      name: 'Voice message.${_wav ? 'wav' : 'm4a'}',
      contentType: _wav ? 'audio/wav' : 'audio/mp4',
      bytes: await XFile(path).readAsBytes(),
      duration: length,
    );
  }

  @override
  Future<void> cancel() => _recorder.cancel();

  @override
  Future<void> dispose() => _recorder.dispose();
}
