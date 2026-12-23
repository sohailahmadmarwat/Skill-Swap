import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/colors.dart';
import 'page_frame.dart';

/// Runs [initialize] before showing [child]. If it fails, the user sees a
/// message and a retry button instead of a blank screen.
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({
    super.key,
    required this.initialize,
    required this.child,
  });

  final Future<void> Function() initialize;
  final Widget child;

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  late Future<void> _future = widget.initialize();

  void _retry() {
    setState(() {
      _future = widget.initialize();
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _future,
    builder: (context, snapshot) {
      final done = snapshot.connectionState == ConnectionState.done;
      if (done && !snapshot.hasError) return widget.child;
      // A small app of its own, because the real one is not ready yet
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        // Not `home`: that adds a navigator, which would reset the web address
        // before the app has read which screen to open.
        builder: (context, _) => PageFrame(
          child: Scaffold(
            backgroundColor: AppColors.background,
            body: Center(
              child: !done
                  // Loading circle
                  ? CircularProgressIndicator(
                      color: AppColors.accent,
                      semanticsLabel: 'Starting SkillSwap',
                    )
                  : Padding(
                      padding: const EdgeInsets.all(PageFrame.margin),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // What went wrong
                          const Text(
                            'SkillSwap could not start. Check your internet '
                            'connection, then try again.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          // "Try again" button
                          ElevatedButton(
                            onPressed: _retry,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      );
    },
  );
}
