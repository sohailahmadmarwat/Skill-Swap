import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:skill_swap/main.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/user_session.dart';
import 'package:skill_swap/widgets/activity_listener.dart';
import 'package:skill_swap/widgets/app_bootstrap.dart';

const _student = Student(
  id: 'aisha',
  name: 'Aisha',
  department: 'CS',
  teaches: 'Dart',
  wants: 'Design',
  rating: 0,
  teachSkills: ['Dart'],
  learnSkills: ['Design'],
);

Future<List<String?>> _openAt(WidgetTester tester, String address) async {
  tester.platformDispatcher.defaultRouteNameTestValue = address;
  addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
  addTearDown(UserSession.clear);
  await tester.pumpWidget(SkillSwapApp(sessionRestorer: () async => _student));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  final names = <String?>[];
  appNavigatorKey.currentState!.popUntil((route) {
    names.add(route.settings.name);
    return true;
  });
  return names;
}

void main() {
  testWidgets('the loading screen leaves the web address alone', (
    tester,
  ) async {
    final started = Completer<void>();
    await tester.pumpWidget(
      AppBootstrap(
        initialize: () => started.future,
        child: const SizedBox.shrink(),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // A navigator here would report "/" and lose the requested screen.
    expect(find.byType(Navigator), findsNothing);
    started.complete();
    await tester.pump();
  });

  testWidgets('App opens without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(SkillSwapApp(sessionRestorer: () async => null));
  });

  testWidgets('a refresh reopens the same screen with Home behind it', (
    tester,
  ) async {
    expect(await _openAt(tester, '/swap-requests'), ['/swap-requests']);
    expect(appNavigatorKey.currentState!.canPop(), isTrue);
  });

  testWidgets('a screen that needs a swap falls back to Home', (tester) async {
    expect(await _openAt(tester, '/chat'), ['/home']);
    expect(appNavigatorKey.currentState!.canPop(), isFalse);
  });

  testWidgets('a privacy link stays open while signed in and has a way out', (
    tester,
  ) async {
    expect(await _openAt(tester, '/privacy'), ['/privacy']);
    expect(find.byType(BackButton), findsOneWidget);
  });
}
