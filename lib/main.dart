import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';

import 'core/theme/app_fonts.dart';
import 'core/theme/app_typography.dart';
import 'l10n/l10n.dart';
import 'screens/auth_gate.dart';
import 'services/auth_refresh_bridge.dart';
import 'services/auth_session.dart';
import 'services/notification_service.dart';
import 'services/push_notification_service.dart';

Future<void> main() async {
  // Diagnostics (sync, socket, HTTP status lines) are for debug and profile
  // builds. In release they cost CPU on hot paths (every frame, page and
  // request) and end up in the device log, so they are dropped there.
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  WidgetsFlutterBinding.ensureInitialized();
  // Source Serif 4: from the device cache, or
  // downloaded once. Text re-lays out by itself when they arrive.
  unawaited(AppFonts.load());
  // The push handler's background isolate refreshes an expired session
  // through this isolate while the app runs (single-use refresh tokens).
  AuthRefreshBridge.serve(AuthSession.instance);
  await NotificationService.instance.init();
  // FCM: shows notifications while the app is in the background, closed or
  // the phone is locked (the WebSocket only covers the running app).
  await PushNotificationService.instance.init();
  ActiveConversationTracker.instance.init();
  await AppLocaleController.load();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Arabic or English, right-to-left for Arabic: follows the phone unless
    // the user picked a language in Profile.
    return ValueListenableBuilder<Locale?>(
      valueListenable: AppLocaleController.locale,
      builder: (context, locale, _) => MaterialApp(
        navigatorKey: appNavigatorKey,
        debugShowCheckedModeBanner: false,
        onGenerateTitle: (context) => context.l10n.appTitle,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          scaffoldBackgroundColor: const Color(0xFFFAF9FC),
          // Source Serif 4 everywhere (see AppTypography / AppFonts).
          // (No `fontFamily:` here: the text theme already sets it.)
          textTheme: AppTypography.textTheme(ThemeData.light().textTheme),
        ),
        home: const AuthGate(),
      ),
    );
  }
}