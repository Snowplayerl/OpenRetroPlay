import 'dart:io';
import 'package:android_intent_plus/android_intent.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import '../data/game.dart';
import '../data/systems.dart';

const retroarchDownloadUrl = 'https://www.retroarch.com/?page=platforms';

/// Abre o RetroArch (app separado) com o núcleo e a ROM do jogo.
/// Retorna null se o comando foi enviado, ou uma mensagem de erro.
class Launcher {
  static Directory get windowsBase =>
      Directory(p.join(Platform.environment['APPDATA'] ?? '.', 'FliperamaLivre', 'retroarch'));

  static Future<String?> launch(Game g) async {
    final s = systemForGame(g.system, g.path);
    if (s.core.isEmpty) {
      return 'Não sei qual núcleo usar para este jogo da pasta '
          '"${s.name}". Coloque ele numa pasta de console conhecido '
          '(ex.: SNES, Game Boy Advance) ou renomeie a pasta para o '
          'nome do console.';
    }
    if (Platform.isAndroid) {
      for (final pkg in ['com.retroarch.aarch64', 'com.retroarch']) {
        try {
          await AndroidIntent(
            action: 'android.intent.action.MAIN',
            package: pkg,
            componentName: 'com.retroarch.browser.retroactivity.RetroActivityFuture',
            arguments: {
              'ROM': g.path,
              'LIBRETRO': '/data/data/$pkg/cores/${s.core}_libretro_android.so',
              'CONFIGFILE': '/storage/emulated/0/Android/data/$pkg/files/retroarch.cfg',
              'QUITFOCUS': '',
            },
          ).launch();
          return null;
        } catch (_) {}
      }
      return 'Não consegui abrir o RetroArch. Ele está instalado? Verifique também se o núcleo "${s.core}" foi baixado nele.';
    }
    if (Platform.isWindows) {
      final exe = File(p.join(windowsBase.path, 'retroarch.exe'));
      final core = File(p.join(windowsBase.path, 'cores', '${s.core}_libretro.dll'));
      if (!exe.existsSync()) return 'RetroArch não encontrado em ${windowsBase.path}';
      if (!core.existsSync()) return 'Núcleo "${s.core}" não encontrado em ${core.parent.path}';
      await Process.start(exe.path, ['-L', core.path, g.path], mode: ProcessStartMode.detached);
      return null;
    }
    return 'Plataforma sem suporte.';
  }

  static Future<void> openRetroarchDownload() =>
      launchUrl(Uri.parse(retroarchDownloadUrl), mode: LaunchMode.externalApplication);
}