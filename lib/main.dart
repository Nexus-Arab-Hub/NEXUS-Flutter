import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'widgets/nexus_ui/nexus_ui.dart';

import 'core/theme/app_fonts.dart';
import 'l10n/l10n.dart';
import 'screens/auth_gate.dart';
import 'services/auth_refresh_bridge.dart';
import 'services/auth_session.dart';
import 'services/notification_service.dart';
import 'services/push_notification_service.dart';
import 'utils/attachment_picker.dart';
import 'services/media_auto_download.dart';

Future<void> main() async {
  // Diagnostics (sync, socket, HTTP status lines) are for debug and profile
  // builds. In release they cost CPU on hot paths (every frame, page and
  // request) and end up in the device log, so they are dropped there.
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  WidgetsFlutterBinding.ensureInitialized();
  // "Gallery" opens the phone's photo picker, not the Files screen.
  useSystemPhotoPicker();
  // IBM Plex Sans Arabic: from the device cache, or
  // downloaded once. Text re-lays out by itself when they arrive.
  unawaited(AppFonts.load());
  // The push handler's background isolate refreshes an expired session
  // through this isolate while the app runs (single-use refresh tokens).
  AuthRefreshBridge.serve(AuthSession.instance);
  // The native splash stays up until runApp: none of this may hold it
  // there, so each step gets a short limit and goes on if it is slow (it
  // keeps finishing in the background).
  await _atMost(NotificationService.instance.init(), 'notifications');
  // FCM: shows notifications while the app is in the background, closed or
  // the phone is locked (the WebSocket only covers the running app).
  await _atMost(PushNotificationService.instance.init(), 'push');
  ActiveConversationTracker.instance.init();
  // Chat media auto-download choices and the current connection.
  unawaited(MediaAutoDownload.start());
  await _atMost(AppLocaleController.load(), 'language');
  // Before the first frame, or the splash shows the phone's theme and then
  // flips to the one chosen in Profile.
  await _atMost(NexusThemeController.instance.restored, 'theme');
  runApp(const MyApp());
}

Future<void> _atMost(Future<void> step, String name) async {
  try {
    await step.timeout(const Duration(seconds: 2));
  } on TimeoutException {
    debugPrint('STARTUP: $name is slow, continuing without waiting');
  } catch (e) {
    debugPrint('STARTUP: $name failed: $e');
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Arabic or English, right-to-left for Arabic: follows the phone unless
    // the user picked a language in Profile.
    return ValueListenableBuilder<Locale?>(
      valueListenable: AppLocaleController.locale,
      builder: (context, locale, _) => ValueListenableBuilder<bool>(
        // Material widgets (dialogs, menus, snackbars, sheets, pickers)
        // follow the Nexus palette and its light / dark choice.
        valueListenable: NexusThemeController.instance,
        builder: (context, dark, _) => MaterialApp(
          navigatorKey: appNavigatorKey,
          debugShowCheckedModeBanner: false,
          onGenerateTitle: (context) => context.l10n.appTitle,
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: NexusMaterialTheme.of(NexusPalette.light),
          darkTheme: NexusMaterialTheme.of(NexusPalette.night),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: const AuthGate(),
          // No hero flights between pages: the app has no shared-element
          // animations, and the hero pass crashed a Back while the page
          // below was being rebuilt ("inactive element"), which then left
          // the navigator locked (red "_debugLocked" screen on the next
          // navigation).
          builder: (context, child) =>
              HeroControllerScope.none(child: child ?? const SizedBox()),
        ),
      ),
    );
  }
}
