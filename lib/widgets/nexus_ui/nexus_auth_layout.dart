import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'nexus_backdrop.dart';
import 'nexus_controls.dart';

/// Shared layout of every auth screen: animated glass backdrop, safe area,
/// scrollable content (keyboard friendly, max 440 px wide on tablets) and
/// the footer pinned to the bottom (hidden while the keyboard is open).
class NexusAuthLayout extends StatelessWidget {
  const NexusAuthLayout({
    super.key,
    required this.children,
    this.topPadding = 24,
    this.gap = 22,
    this.showFooter = true,
  });

  final List<Widget> children;
  final double topPadding;
  final double gap;
  final bool showFooter;

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: true,
      body: NexusBackdrop(
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    topPadding,
                    20,
                    showFooter ? 84 : 24,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < children.length; i++) ...[
                            if (i > 0) SizedBox(height: gap),
                            children[i],
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (showFooter)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 14,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: keyboardOpen ? 0 : 1,
                    child: IgnorePointer(
                      ignoring: keyboardOpen,
                      child: const NexusAuthFooter(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Route used between auth screens: iOS-style push (new page slides over,
/// previous one shifts left with a shadow) with edge-swipe back.
Route<T> nexusPushRoute<T>(WidgetBuilder builder) {
  return CupertinoPageRoute<T>(builder: builder);
}

/// Route used when auth finishes and the app opens (or returns to login):
/// a soft fade + scale instead of a slide.
Route<T> nexusEnterAppRoute<T>(WidgetBuilder builder) {
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 520),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: const Cubic(.2, .8, .2, 1),
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.04, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}
