import 'package:flutter/cupertino.dart';

/// Keeps Cupertino's gesture-driven slide, scrim and outgoing parallax,
/// with a shorter duration for opening conversations.
class ChatRoute<T> extends CupertinoPageRoute<T> {
  ChatRoute({required super.builder, super.settings});

  @override
  Duration get transitionDuration => const Duration(milliseconds: 250);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 250);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return super.buildTransitions(
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}
