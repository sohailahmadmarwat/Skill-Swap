import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// Gives every screen the same width. A phone is filled; on a tablet or
/// computer the screen stays in a centred column instead of each one
/// stretching differently. Calls are not framed, so video can use all space.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.child});

  static const double maxWidth = 640;

  /// Space between the content and both edges of every screen.
  static const double margin = 16;

  /// Puts every named screen in the frame.
  static Map<String, WidgetBuilder> all(Map<String, WidgetBuilder> routes) => {
    for (final MapEntry(:key, :value) in routes.entries)
      key: (context) => PageFrame(child: Builder(builder: value)),
  };

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = math.min(media.size.width, maxWidth);
    final sideGutter = (media.size.width - width) / 2;
    EdgeInsets trimHorizontal(EdgeInsets insets) => insets.copyWith(
      left: math.max(0, insets.left - sideGutter),
      right: math.max(0, insets.right - sideGutter),
    );
    // Background on both sides of the page
    return ColoredBox(
      color: AppColors.background,
      child: Center(
        // The page itself, never wider than [maxWidth]
        child: SizedBox(
          width: width,
          child: MediaQuery(
            data: media.copyWith(
              size: Size(width, media.size.height),
              padding: trimHorizontal(media.padding),
              viewPadding: trimHorizontal(media.viewPadding),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
