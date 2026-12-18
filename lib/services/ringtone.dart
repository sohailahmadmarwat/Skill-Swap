import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'device_bridge.dart';

/// Rings while a call comes in and the app is open. Android plays the phone's
/// own ringtone and vibrates, following its silent mode. Elsewhere the app
/// plays a plain ringing tone.
abstract final class Ringtone {
  static AudioPlayer? _player;

  static Future<void> start() async {
    try {
      if (DeviceBridge.isAndroid) return await DeviceBridge.startRinging();
      if (_player != null) return;
      final player = _player = AudioPlayer();
      await player.setReleaseMode(ReleaseMode.loop);
      await player.play(BytesSource(_tone(), mimeType: 'audio/wav'));
    } catch (error) {
      // A browser may refuse sound before the first click on the page.
      debugPrint('No ringtone: $error');
    }
  }

  static Future<void> stop() async {
    try {
      if (DeviceBridge.isAndroid) return await DeviceBridge.stopRinging();
      final player = _player;
      _player = null;
      await player?.dispose();
    } catch (error) {
      debugPrint('Ringtone not stopped: $error');
    }
  }

  /// One second of 440 + 480 Hz and two of silence, as a WAV file.
  static Uint8List _tone() {
    const rate = 8000;
    const samples = rate * 3;
    final data = ByteData(44 + samples);
    void text(int at, String value) {
      for (var i = 0; i < value.length; i++) {
        data.setUint8(at + i, value.codeUnitAt(i));
      }
    }

    text(0, 'RIFF');
    data.setUint32(4, 36 + samples, Endian.little);
    text(8, 'WAVEfmt ');
    data
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little) // PCM
      ..setUint16(22, 1, Endian.little) // Mono
      ..setUint32(24, rate, Endian.little)
      ..setUint32(28, rate, Endian.little)
      ..setUint16(32, 1, Endian.little)
      ..setUint16(34, 8, Endian.little);
    text(36, 'data');
    data.setUint32(40, samples, Endian.little);
    for (var i = 0; i < samples; i++) {
      final t = 2 * math.pi * i / rate;
      final value = i < rate ? math.sin(440 * t) + math.sin(480 * t) : 0;
      data.setUint8(44 + i, 128 + (value * 30).round());
    }
    return data.buffer.asUint8List();
  }
}
