import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/swap_request.dart';

void main() {
  test('old requests without skill keys still load for display', () {
    final request = SwapRequest.fromFirestore('request-id', {
      'senderUid': 'sender',
      'receiverUid': 'receiver',
      'offeredSkill': 'Python',
      'requestedSkill': 'Dart',
      'status': 'pending',
      'createdAt': DateTime.utc(2026, 1, 1),
      'updatedAt': DateTime.utc(2026, 1, 1),
    });

    expect(request.offeredSkill, 'Python');
    expect(request.requestedSkill, 'Dart');
  });

  test('bad stored request skill labels display a safe shortened value', () {
    final request = SwapRequest.fromFirestore('request-id', {
      'senderUid': 'sender',
      'receiverUid': 'receiver',
      'offeredSkill': ' ',
      'requestedSkill': List.filled(70, 'z').join(),
      'status': 'pending',
      'createdAt': DateTime.utc(2026, 1, 1),
      'updatedAt': DateTime.utc(2026, 1, 1),
    });

    expect(request.offeredSkill, 'Skill unavailable');
    expect(request.requestedSkill, List.filled(60, 'z').join());
  });
}
