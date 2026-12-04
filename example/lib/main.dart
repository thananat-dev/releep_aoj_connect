// Flutter 3.47+ deprecates material.dart in favor of package:material_ui,
// which older Flutter versions supported by this package do not have.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:releep_aoj_connect/releep_aoj_connect.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AOJ-20A Plugin Test',
      theme: ThemeData(
        primarySwatch: Colors.blue,
      ),
      home: const Aoj20aTestScreen(),
    );
  }
}
