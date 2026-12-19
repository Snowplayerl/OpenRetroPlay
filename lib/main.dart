import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'services/app_settings.dart';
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
  await appSettings.load();
  runApp(const OpenRetroPlayApp());
}

class OpenRetroPlayApp extends StatelessWidget {
  const OpenRetroPlayApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: appSettings,
        builder: (_, __) {
          // Reafirma a cada build: sem destaque tradicional de foco
          // (a borda verde ao redor da tela com o controle conectado).
          FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.alwaysTouch;
          final accent = Color(appSettings.accent);
          final dark = appSettings.dark;
          return MaterialApp(
            title: 'OpenRetroPlay',
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(appSettings.textScale),
                highContrast: appSettings.highContrast,
              ),
              child: child ?? const SizedBox.shrink(),
            ),
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
              scaffoldBackgroundColor: appSettings.highContrast
                  ? (dark ? Colors.black : Colors.white)
                  : dark
                      ? const Color(0xFF0D0B16)
                      : const Color(0xFFF4F2FA),
              colorScheme: ColorScheme.fromSeed(
                seedColor: accent,
                brightness: dark ? Brightness.dark : Brightness.light,
                primary: accent,
                secondary: const Color(0xFF35E0C2),
              ),
              // Preenchimento suave no item focado pelo controle
              // (configurações etc.). Na biblioteca, capas e
              // bolinhas têm destaque próprio e anulam isto.
              focusColor: accent.withValues(alpha: 0.22),
              hoverColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,
              inputDecorationTheme: const InputDecorationTheme(
                focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.white38)),
              ),
            ),
            home: const LibraryPage(),
          );
        },
      );
}
