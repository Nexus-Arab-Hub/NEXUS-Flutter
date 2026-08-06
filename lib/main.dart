import 'package:flutter/material.dart';
import 'screens/main_layout.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Nexus Academic System',
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFFFAF9FC),
        fontFamily: 'Inter',
      ),
      home: const MainLayout(), 
    );
  }
}