import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';

void main() {
  runApp(const AiEyeApp());
}

class AiEyeApp extends StatefulWidget {
  const AiEyeApp({super.key});

  @override
  State<AiEyeApp> createState() => _AiEyeAppState();
}

class _AiEyeAppState extends State<AiEyeApp> {
  bool _loggedIn = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI EYE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E3A5F),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E3A5F),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: _loggedIn
          ? const HomeScreen()
          : LoginScreen(
              onLoginSuccess: () => setState(() => _loggedIn = true),
            ),
    );
  }
}
