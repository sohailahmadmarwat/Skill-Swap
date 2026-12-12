import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:skill_swap/main.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/screens/home_screen.dart';
import 'package:skill_swap/screens/login_screen.dart';
import 'package:skill_swap/widgets/student_card.dart';

void main() {
  testWidgets('App opens on Splash and navigates to Login', (tester) async {
    await tester.pumpWidget(const SkillSwapApp());

    expect(find.text('Get Started'), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Login Form validates required fields and opens HomeScreen', (
    tester,
  ) async {
    await tester.pumpWidget(const SkillSwapApp());
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Log In'));
    await tester.tap(find.text('Log In'));
    await tester.pump();
    expect(find.text('Email or username is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'yahya@skillswap.edu',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'secret123');
    await tester.ensureVisible(find.text('Log In'));
    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(dummyStudents.length, greaterThanOrEqualTo(5));
  });

  testWidgets('HomeScreen list, detail navigation, add form return, and delete', (
    tester,
  ) async {
    await tester.pumpWidget(const SkillSwapApp());
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'yahya@skillswap.edu',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'secret123');
    await tester.ensureVisible(find.text('Log In'));
    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();

    // Scroll down past the dashboard header to tap first student card
    await tester.scrollUntilVisible(
      find.byType(StudentCard),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final firstCard = find.byType(StudentCard).first;
    await tester.ensureVisible(firstCard);
    await tester.tap(firstCard);
    await tester.pumpAndSettle();
    expect(find.text('ayesha.khan@skillswap.edu'), findsOneWidget);

    // Back navigation works
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);

    // Open Add Swapper screen and verify Form validation
    await tester.tap(find.text('Add Swapper'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to SkillSwap'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('Full name is required'), findsOneWidget);
    expect(find.text('Student email is required'), findsOneWidget);

    // Fill valid fields and return new Student via Navigator.pop(context, value)
    await tester.enterText(find.byType(TextFormField).at(0), 'Bilal Hassan');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'bilal@university.edu',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'SE - 3rd Year');
    await tester.enterText(find.byType(TextFormField).at(3), 'Dart');
    await tester.enterText(find.byType(TextFormField).at(4), 'Figma');
    await tester.enterText(find.byType(TextFormField).at(5), '4.7');
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to SkillSwap'));
    await tester.pumpAndSettle();

    expect(find.text('Bilal Hassan added to SkillSwap!'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Bilal Hassan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Bilal Hassan'), findsOneWidget);

    // Delete item and verify SnackBar feedback
    final deleteIcon = find.byIcon(Icons.delete_outline_rounded).first;
    await tester.ensureVisible(deleteIcon);
    await tester.tap(deleteIcon);
    await tester.pumpAndSettle();
    expect(find.text('Removed Bilal Hassan from the list'), findsOneWidget);
  });
}
