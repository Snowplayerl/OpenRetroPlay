import 'dart:convert';
import 'dart:io';
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:url_launcher/url_launcher.dart';

/// Página oficial de downloads (fallback honesto se algo falhar).
const retroarchDownloadUrl = 'https://www.retroarch.com/?page=platforms';

/// Versão estável conhecida, caso não dê para ler a atual do site
/// oficial. Verificada ao vivo em 2026-12-18 (HTTP 200 no buildbot).
const _fallbackStableVersion = '1.22.2';

const retroarchPackages = ['com.retroarch.aarch64', 'com.retroarch'];

/// Detecção, abertura e instalação do RetroArch (app separado).
///
/// O APK baixado é o OFICIAL, direto do buildbot do Libretro
/// (buildbot.libretro.com), arquitetura aarch64 (64 bits). Nenhuma
/// outra fonte é usada; se o download oficial falhar, o app oferece
/// abrir a página oficial no navegador.
class RetroArchService {
  static const _channel = MethodChannel('openretroplay/native');

  /// Pacote instalado ('com.retroarch.aarch64' ou 'com.retroarch'),
  /// ou null se o RetroArch não estiver instalado.
  static Future<String?> installedPackage() async {
    if (!Platform.isAndroid) return null;
    for (final pkg in retroarchPackages) {
      try {
        final ok = await _channel.invokeMethod<bool>('isInstalled', {'package': pkg});
        if (ok == true) return pkg;
      } catch (_) {
        // Canal nativo indisponível: tenta resolver a intent.
        try {
          final ok = await AndroidIntent(
            action: 'android.intent.action.MAIN',
            package: pkg,
            componentName:
                'com.retroarch.browser.retroactivity.RetroActivityFuture',
          ).canResolveActivity();
          if (ok == true) return pkg;
        } catch (_) {}
      }
    }
    return null;
  }

  /// Versão instalada do RetroArch, se der pra ler.
  static Future<String?> installedVersion() async {
    final pkg = await installedPackage();
    if (pkg == null) return null;
    try {
      final v = await _channel.invokeMethod<String>(
          'packageVersion', {'package': pkg});
      return v;
    } catch (_) {
      return null;
    }
  }

  /// Versão estável oficial atual (site do RetroArch).
  static Future<String> latestStableVersion() async {
    final url = await officialApkUrl();
    final m = RegExp(r'/stable/([0-9.]+)/').firstMatch(url);
    return m?.group(1) ?? _fallbackStableVersion;
  }

  static bool isOlder(String installed, String latest) {
    List<int> parse(String v) => v
        .split(RegExp(r'[^0-9]+'))
        .where((e) => e.isNotEmpty)
        .map(int.parse)
        .toList();
    final a = parse(installed), b = parse(latest);
    for (var i = 0; i < b.length; i++) {
      final x = i < a.length ? a[i] : 0;
      if (x != b[i]) return x < b[i];
    }
    return false;
  }

  /// Abre o RetroArch instalado. Retorna null ou mensagem de erro.
  static Future<String?> open() async {
    final pkg = await installedPackage();
    if (pkg == null) return 'O RetroArch não está instalado.';
    try {
      await _channel.invokeMethod('openApp', {'package': pkg});
      return null;
    } catch (_) {
      try {
        await AndroidIntent(
          action: 'android.intent.action.MAIN',
          package: pkg,
          componentName:
              'com.retroarch.browser.retroactivity.RetroActivityFuture',
        ).launch();
        return null;
      } catch (e) {
        return 'Não consegui abrir o RetroArch: $e';
      }
    }
  }

  /// O Android já permite este app instalar outros apps?
  static Future<bool> canInstall() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('canRequestInstalls') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Abre a tela do Android "instalar apps desconhecidos" deste app.
  static Future<void> openInstallPermissionSettings() async {
    try {
      await _channel.invokeMethod('openInstallSettings');
    } catch (_) {}
  }

  /// URL oficial do APK estável aarch64. Tenta ler a versão estável
  /// atual na página oficial; se não der, usa a conhecida.
  static Future<String> officialApkUrl() async {
    var version = _fallbackStableVersion;
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        final req = await client.getUrl(Uri.parse('https://www.retroarch.com/'));
        final res = await req.close().timeout(const Duration(seconds: 15));
        final body = await res.transform(utf8.decoder).join();
        final m = RegExp(r'stable version is:\s*([0-9]+\.[0-9]+\.[0-9]+)')
            .firstMatch(body);
        if (m != null) version = m.group(1)!;
      } finally {
        client.close();
      }
    } catch (_) {}
    return 'https://buildbot.libretro.com/stable/$version/android/RetroArch_aarch64.apk';
  }

  /// Baixa o APK oficial com progresso (0..1, ou null se o servidor
  /// não informar o tamanho). Lança exceção com mensagem clara em
  /// caso de erro. [isCancelled] permite cancelar pelo diálogo.
  static Future<File> downloadApk({
    required void Function(double? progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    final url = await officialApkUrl();
    final base = await databaseFactory.getDatabasesPath();
    final dir = Directory(p.join(base, 'downloads'));
    await dir.create(recursive: true);
    final part = File(p.join(dir.path, 'RetroArch_aarch64.apk.part'));
    final dest = File(p.join(dir.path, 'RetroArch_aarch64.apk'));

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        await res.drain();
        throw 'O site oficial respondeu ${res.statusCode}. Tente de novo mais tarde ou baixe pela página oficial.';
      }
      final total = res.contentLength;
      var received = 0;
      final sink = part.openWrite();
      try {
        await for (final chunk in res) {
          if (isCancelled()) {
            await sink.close();
            if (await part.exists()) await part.delete();
            throw 'Download cancelado.';
          }
          sink.add(chunk);
          received += chunk.length;
          onProgress(total > 0 ? received / total : null);
        }
      } finally {
        await sink.close();
      }
      // Confere se parece um APK de verdade (zip: começa com "PK")
      // e tem tamanho plausível, antes de abrir o instalador.
      final raf = await part.open();
      final head = await raf.read(2);
      await raf.close();
      if (received < 10 * 1024 * 1024 || head.length < 2 || head[0] != 0x50 || head[1] != 0x4B) {
        if (await part.exists()) await part.delete();
        throw 'O arquivo baixado veio incompleto. Tente de novo.';
      }
      if (await dest.exists()) await dest.delete();
      return part.rename(dest.path);
    } finally {
      client.close(force: isCancelled());
    }
  }

  /// Abre o instalador do Android com o APK baixado.
  /// Retorna null ou mensagem de erro.
  static Future<String?> installApk(File apk) async {
    try {
      await _channel.invokeMethod('installApk', {'path': apk.path});
      return null;
    } catch (e) {
      return 'Não consegui abrir o instalador do Android: $e';
    }
  }

  /// O aparelho é uma TV Box (Android TV)?
  static Future<bool> isTv() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isTv') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Tela cheia sem as barras do Android (modo console).
  static Future<void> setImmersive(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setImmersive', {'enabled': enabled});
    } catch (_) {}
  }

  static Future<void> openOfficialPage() =>
      launchUrl(Uri.parse(retroarchDownloadUrl), mode: LaunchMode.externalApplication);
}
