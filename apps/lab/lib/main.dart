import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'schermate/chat.dart';
import 'tema.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  runApp(const AehtraApp());
}

class AehtraApp extends StatelessWidget {
  const AehtraApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Aehtra',
        debugShowCheckedModeBanner: false,
        theme: temaAehtra,
        home: const ChatPage(),
      );
}
