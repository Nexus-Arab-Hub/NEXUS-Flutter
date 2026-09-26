import 'package:flutter/material.dart';
import 'screens/auth_gate.dart';
import 'services/notification_service.dart';

Future<void> main() async {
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