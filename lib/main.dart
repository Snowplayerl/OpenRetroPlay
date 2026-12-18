import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'ui/library_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Sem o destaque tradicional de foco (borda ao redor da tela/item
  // quando o controle conecta): o destaque visual é o do próprio app
  // (borda da capa selecionada e dos chips).
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTouch;
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  runApp(const OpenRetroPlayApp());
}

class OpenRetroPlayApp extends StatelessWidget {
  const OpenRetroPlayApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'OpenRetroPlay',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF0D0B16),
          colorScheme: const ColorScheme.dark(primary: Color(0xFFFF3D7F), secondary: Color(0xFF35E0C2)),
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
        ),
        home: const LibraryPage(),
      );
}
