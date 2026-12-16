import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/chat_attachment.dart';
import 'package:skill_swap/models/message.dart';
import 'package:skill_swap/screens/call_screen.dart';
import 'package:skill_swap/services/call_controller.dart';
import 'package:skill_swap/services/chat_media_service.dart';
import 'package:skill_swap/services/push_notifications.dart';
import 'package:skill_swap/widgets/activity_listener.dart';
import 'package:skill_swap/widgets/chat_attachments.dart';
import 'package:skill_swap/widgets/chat_video.dart';
import 'package:skill_swap/widgets/user_avatar.dart';

class _FakeCall extends CallController {
  _FakeCall(this._phase);

  CallPhase _phase;
  final List<String> actions = [];

  void move(CallPhase phase) {
    _phase = phase;
    notifyListeners();
  }

  @override
  bool get video => false;
  @override
  CallPhase get phase => _phase;
  @override
  String get endMessage => 'Call ended.';
  @override
  DateTime? get connectedAt => DateTime.now();
  @override
  bool muted = false;
  @override
  bool get cameraOff => false;
  @override
  bool get speakerOn => false;
  @override
  bool get canSwitchSpeaker => false;
  @override
  bool canShareScreen = false;
  @override
  bool sharingScreen = false;
  @override
  bool peerSharingScreen = false;
  @override
  Future<String?> toggleScreenShare() async {
    sharingScreen = !sharingScreen;
    notifyListeners();
    return null;
  }

  @override
  Widget? buildLocalVideo() => null;
  @override
  Widget? buildRemoteVideo() => null;
  @override
  Future<void> start() async => actions.add('start');
  @override
  Future<void> decline() async {
    actions.add('decline');
    move(CallPhase.ended);
  }

  @override
  Future<void> hangUp() async {
    actions.add('hangUp');
    move(CallPhase.ended);
  }

  @override
  void toggleMute() {
    muted = !muted;
    notifyListeners();
  }

  @override
  void toggleCamera() {}
  @override
  void toggleSpeaker() {}
}

void main() {
  OutgoingMedia media(int size) => OutgoingMedia(
    kind: AttachmentKind.file,
    name: 'a.docx',
    contentType: 'x',
    bytes: Uint8List(size),
  );

  test('empty and oversized files are refused with advice', () {
    expect(media(0).problem, contains('empty'));
    expect(media(ChatAttachment.maxBytes + 1).problem, contains('10.0 MB'));
    expect(media(10).problem, isNull);
  });

  test('a video may be larger than a document, up to its own limit', () {
    OutgoingMedia video(int size) => OutgoingMedia.fromFile(
      kind: AttachmentKind.video,
      name: 'clip.mp4',
      contentType: 'video/mp4',
      filePath: '/clip.mp4',
      size: size,
    );
    expect(video(ChatAttachment.maxBytes + 1).problem, isNull);
    expect(
      video(ChatAttachment.maxVideoBytes + 1).problem,
      allOf(contains('100.0 MB'), contains('shorter video')),
    );
    final timed = video(10).withDuration(const Duration(seconds: 8));
    expect(timed.size, 10);
    expect(timed.filePath, '/clip.mp4');
    expect(timed.duration, const Duration(seconds: 8));
  });

  test('a video without a usable length shows none', () {
    expect(knownLength(Duration.zero), isNull);
    expect(knownLength(const Duration(days: 4000)), isNull);
    expect(knownLength(const Duration(seconds: 8)), isNotNull);
  });

  testWidgets('a video message says what it is before loading anything', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AttachmentView(
            attachment: const ChatAttachment(
              kind: AttachmentKind.video,
              path: 'chat_media/r/u/m',
              name: 'clip.mp4',
              contentType: 'video/mp4',
              size: 3 * 1024 * 1024,
              duration: Duration(seconds: 8),
            ),
            media: ChatMediaService(),
          ),
        ),
      ),
    );
    expect(find.text('Video · 0:08 · 3.0 MB'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Video, 0:08 · 3.0 MB. Tap to play'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('a screen reader can open documents and tappable avatars', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AttachmentView(
                attachment: const ChatAttachment(
                  kind: AttachmentKind.file,
                  path: 'chat_media/r/u/m',
                  name: 'Plan.docx',
                  contentType: 'x',
                  size: 1024,
                ),
                media: ChatMediaService(),
              ),
              UserAvatar(name: 'Aisha', onTap: () {}),
            ],
          ),
        ),
      ),
    );
    for (final label in [
      RegExp('^Document Plan'),
      RegExp('picture of Aisha'),
    ]) {
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(label))
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
    }
    semantics.dispose();
  });

  test('file names are made safe but keep their extension', () {
    expect(
      ChatMediaService.safeFileName(r'..\my/notes:1.docx'),
      '.._my_notes_1.docx',
    );
    final long = ChatMediaService.safeFileName('${'x' * 300}.docx');
    expect(long.length, lessThanOrEqualTo(120));
    expect(long, endsWith('.docx'));
    expect(ChatMediaService.safeFileName('خلاصہ.pdf'), 'خلاصہ.pdf');
  });

  test('an attachment message round-trips and has a preview', () {
    final message = ConversationMessage(
      id: 'm',
      senderUid: 'u',
      text: '',
      createdAt: DateTime.utc(2026),
      attachment: const ChatAttachment(
        kind: AttachmentKind.voice,
        path: 'chat_media/r/u/m',
        name: 'Voice message.m4a',
        contentType: 'audio/mp4',
        size: 2000,
        duration: Duration(seconds: 65),
      ),
    );
    final restored = ConversationMessage.fromFirestore(
      'm',
      message.toFirestore(),
    );
    expect(restored.preview, 'Voice message');
    expect(formatLength(restored.attachment!.duration!), '1:05');
  });

  test('a message with neither text nor attachment is invalid', () {
    expect(
      () => ConversationMessage.fromFirestore('m', {
        'senderUid': 'u',
        'text': '',
        'createdAt': DateTime.utc(2026),
      }),
      throwsFormatException,
    );
  });

  test('notifications open the matching screen', () {
    expect(routeForNotification({'type': 'message', 'requestId': 'r'}), (
      name: '/chat',
      argument: 'r',
    ));
    expect(routeForNotification({'type': 'request'})?.name, '/swap-requests');
    expect(routeForNotification({'type': 'message'}), isNull);
    expect(routeForNotification({'type': 'call'}), isNull);
  });

  test('only items that arrive later are announced', () {
    final tracker = NewItemTracker();
    expect(tracker.newIn(['old']), isEmpty);
    expect(tracker.newIn(['old', 'new']), {'new'});
    expect(tracker.newIn(['new']), isEmpty);
  });

  Future<void> openCall(WidgetTester tester, _FakeCall call) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => CallScreen(controller: call, peerName: 'Aisha'),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('an incoming call is not answered until Answer is tapped', (
    tester,
  ) async {
    final call = _FakeCall(CallPhase.incoming);
    await openCall(tester, call);
    expect(find.text('Incoming voice call'), findsOneWidget);
    expect(call.actions, isEmpty);
    await tester.tap(find.byKey(const ValueKey('answerCallButton')));
    expect(call.actions, ['start']);
  });

  testWidgets('going back during a call asks before ending it', (tester) async {
    final call = _FakeCall(CallPhase.connected);
    await openCall(tester, call);
    await tester.tap(find.byKey(const ValueKey('muteButton')));
    await tester.pump();
    expect(find.text('Unmute'), findsOneWidget);

    unawaited(tester.binding.handlePopRoute());
    await tester.pumpAndSettle();
    expect(find.text('End this call?'), findsOneWidget);
    await tester.tap(find.text('Stay in call'));
    await tester.pumpAndSettle();
    expect(call.actions, ['start']);

    await tester.tap(find.byKey(const ValueKey('endCallButton')));
    await tester.pumpAndSettle();
    expect(find.text('Call ended.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('closeCallButton')));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('sharing the screen is always visible and easy to stop', (
    tester,
  ) async {
    final call = _FakeCall(CallPhase.connected);
    await openCall(tester, call);
    expect(find.text('Share screen'), findsNothing);

    call.canShareScreen = true;
    call.move(CallPhase.connected);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('shareScreenButton')));
    await tester.pump();
    expect(find.textContaining('You are sharing your screen'), findsOneWidget);

    expect(find.text('Stop sharing'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shareScreenButton')));
    await tester.pump();
    expect(find.byKey(const ValueKey('sharingText')), findsNothing);

    call.peerSharingScreen = true;
    call.move(CallPhase.connected);
    await tester.pump();
    expect(
      find.textContaining('Aisha is sharing their screen'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('endCallButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('closeCallButton')));
    await tester.pumpAndSettle();
  });
}
