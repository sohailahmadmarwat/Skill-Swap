import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:skill_swap/services/call_controller.dart';

void main() {
  test('video starts sharp, whatever the codec', () {
    const sdp =
        'm=video 9 UDP/TLS/RTP/SAVPF 96 98 97\r\n'
        'a=rtpmap:96 VP8/90000\r\n'
        'a=rtpmap:98 VP9/90000\r\n'
        'a=fmtp:98 profile-id=0\r\n'
        'a=rtpmap:97 rtx/90000\r\n'
        'a=fmtp:97 apt=96\r\n';
    expect(
      startSharp(sdp),
      'm=video 9 UDP/TLS/RTP/SAVPF 96 98 97\r\n'
      'a=rtpmap:96 VP8/90000\r\n'
      'a=fmtp:96 x-google-start-bitrate=600\r\n'
      'a=rtpmap:98 VP9/90000\r\n'
      'a=fmtp:98 profile-id=0;x-google-start-bitrate=600\r\n'
      'a=rtpmap:97 rtx/90000\r\n'
      'a=fmtp:97 apt=96\r\n',
    );
    const voice = 'm=audio 9 X 111\r\na=rtpmap:111 opus/48000/2\r\n';
    expect(startSharp(voice), voice);
  });

  test('the camera picture follows the connection without flickering', () {
    CameraQuality step(num speed, CameraQuality now) =>
        CameraQuality.forSpeed(speed, now);
    expect(step(3e6, CameraQuality.good), CameraQuality.high);
    expect(step(8e5, CameraQuality.good), CameraQuality.good);
    expect(step(3e5, CameraQuality.good), CameraQuality.low);
    expect(step(1e5, CameraQuality.high), CameraQuality.poor);
    // Near a limit it stays where it is.
    expect(step(1.1e6, CameraQuality.high), CameraQuality.high);
    expect(step(1.1e6, CameraQuality.good), CameraQuality.good);
    expect(step(3e5, CameraQuality.poor), CameraQuality.poor);
    // A small camera is never enlarged.
    expect(CameraQuality.high.scaleFor(480), 1);
    expect(CameraQuality.good.scaleFor(720), closeTo(1.333, 0.001));
  });

  test('a shared screen gets fewer pictures, not blurred ones', () {
    ScreenQuality step(num speed, ScreenQuality now) =>
        ScreenQuality.forSpeed(speed, now);
    expect(step(5e6, ScreenQuality.full), ScreenQuality.full);
    expect(step(1e6, ScreenQuality.full), ScreenQuality.medium);
    expect(step(3e5, ScreenQuality.full), ScreenQuality.slow);
    // Near a limit it stays where it is.
    expect(step(1.7e6, ScreenQuality.full), ScreenQuality.full);
    expect(step(1.7e6, ScreenQuality.medium), ScreenQuality.medium);
    expect(step(7e5, ScreenQuality.medium), ScreenQuality.medium);
    expect(step(7e5, ScreenQuality.slow), ScreenQuality.slow);
  });

  test('text stays readable at every speed, and small screens are not cut', () {
    for (final quality in ScreenQuality.values) {
      expect(1080 / quality.scaleFor(1080), greaterThanOrEqualTo(720));
      expect(quality.scaleFor(600), 1);
    }
  });

  test(
    'Android WebRTC forces software codecs for every video format including H.264',
    () {
      expect(androidWebRtcOptions['forceSWCodec'], isTrue);
      expect(androidWebRtcOptions['forceSWCodecList'], isEmpty);
    },
  );

  test(
    'availableOutgoingBitrate prefers the active nominated candidate pair',
    () {
      final reports = [
        StatsReport('stale', 'candidate-pair', 1, {
          'state': 'failed',
          'nominated': false,
          'availableOutgoingBitrate': 5000000,
        }),
        StatsReport('active', 'candidate-pair', 2, {
          'state': 'succeeded',
          'nominated': true,
          'availableOutgoingBitrate': 420000,
        }),
      ];
      expect(availableOutgoingBitrate(reports), 420000);
      expect(
        availableOutgoingBitrate([
          StatsReport('fallback', 'candidate-pair', 3, {
            'availableOutgoingBitrate': 750000,
          }),
        ]),
        750000,
      );
      expect(availableOutgoingBitrate(const []), isNull);
    },
  );
}
