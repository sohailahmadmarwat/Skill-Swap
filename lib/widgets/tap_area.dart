import 'package:flutter/material.dart';

/// Gives a small control a 48 by 48 tap area without changing how it looks.
/// Place it inside the widget that handles the tap.
class TapArea extends StatelessWidget {
  const TapArea({super.key, required this.child});

  final Widget child;

  @override
  // At least 48 by 48, with the child in the middle
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    child: Center(widthFactor: 1, heightFactor: 1, child: child),
  );
}
