import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/main.dart';
import 'package:skill_swap/widgets/page_frame.dart';

void main() {
  for (final (window, expected) in [(360.0, 360.0), (1400.0, 640.0)]) {
    testWidgets('every screen is $expected wide in a $window window', (
      tester,
    ) async {
      tester.view.physicalSize = Size(window, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SkillSwapApp(sessionRestorer: () async => null));
      await tester.pump(const Duration(seconds: 1));

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      for (final route in app.routes!.entries) {
        final context = tester.element(find.byType(Navigator).first);
        expect(route.value(context), isA<PageFrame>(), reason: route.key);
      }
      expect(
        tester.getSize(find.byType(Scaffold).last).width,
        expected,
        reason: '/',
      );
      for (final name in ['/privacy', '/terms']) {
        _push(tester, name);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(
          tester.getSize(find.byType(Scaffold).last).width,
          expected,
          reason: name,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets(
    'landscape side gutters absorb outer horizontal safe-area insets',
    (tester) async {
      late MediaQueryData inner;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(844, 390),
            padding: EdgeInsets.symmetric(horizontal: 44),
            viewPadding: EdgeInsets.symmetric(horizontal: 44),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: PageFrame(
              child: Builder(
                builder: (context) {
                  inner = MediaQuery.of(context);
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );
      expect(inner.size.width, PageFrame.maxWidth);
      expect(inner.padding.horizontal, 0);
      expect(inner.viewPadding.horizontal, 0);
    },
  );
}

void _push(WidgetTester tester, String name) =>
    tester.state<NavigatorState>(find.byType(Navigator).first).pushNamed(name);
