import 'package:flutter/material.dart';
import 'screens/home_screen.dart';

void main() {
  runApp(const PentionApp());
}

class PentionApp extends StatelessWidget {
  const PentionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PENTION-M Mobile',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}