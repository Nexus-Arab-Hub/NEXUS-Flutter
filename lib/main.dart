import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'screens/auth_gate.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  // Diagnostics (sync, socket, HTTP status lines) are for debug and profile
  // builds. In release they cost CPU on hot paths (every frame, page and
  // request) and end up in the device log, so they are dropped there.
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.init();
  ActiveConversationTracker.instance.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'Nexus Academic System',
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFFFAF9FC),
        fontFamily: 'Inter',
      ),
      home: const AuthGate(), 
    );
  }
}