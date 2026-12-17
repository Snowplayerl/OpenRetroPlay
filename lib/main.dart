import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'ui/library_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  runApp(const FliperamaApp());
}

class FliperamaApp extends StatelessWidget {
  const FliperamaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Fliperama Livre',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF0D0B16),
          colorScheme: const ColorScheme.dark(primary: Color(0xFFFF3D7F), secondary: Color(0xFF35E0C2)),
          focusColor: const Color(0x4435E0C2),
        ),
        home: const LibraryPage(),
      );
}