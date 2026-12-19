import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'retroarch_service.dart';

/// Versão atual do app (manter igual ao pubspec.yaml).
const appVersion = '0.2.0';

class UpdateInfo {
  final String version;
  final String apkUrl;
  final String releaseUrl;
  const UpdateInfo(this.version, this.apkUrl, this.releaseUrl);
}

/// Atualização pelo GitHub do próprio projeto. Só considera
/// Releases publicadas em Snowplayerl/OpenRetroPlay com um APK
/// anexado. Sem release, avisa honestamente (os artefatos do
/// GitHub Actions exigem login e não servem para baixar direto).
class UpdateService {
  static const _api =
      'https://api.github.com/repos/Snowplayerl/OpenRetroPlay/releases/latest';

  /// null = já está na versão mais nova (ou não há release).
  /// Lança exceção com mensagem clara em erro de rede.
  static Future<UpdateInfo?> check() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse(_api));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'OpenRetroPlay');
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode == 404) return null; // nenhuma release ainda
      if (res.statusCode != 200) {
        await res.drain();
        throw 'O GitHub respondeu ${res.statusCode}. Tente de novo mais tarde.';
      }
      final body = await res.transform(utf8.decoder).join();
      final m = jsonDecode(body) as Map<String, dynamic>;
      final tag = (m['tag_name'] as String? ?? '').replaceFirst('v', '');
      if (tag.isEmpty || !_isNewer(tag, appVersion)) return null;
      final assets = (m['assets'] as List? ?? []).cast<Map<String, dynamic>>();
      for (final a in assets) {
        final name = a['name'] as String? ?? '';
        if (name.toLowerCase().endsWith('.apk')) {
          return UpdateInfo(
            tag,
            a['browser_download_url'] as String,
            m['html_url'] as String? ?? '',
          );
        }
      }
      return null; // release sem APK: nada para instalar direto
    } on SocketException {
      throw 'Sem internet para conferir a atualização.';
    } finally {
      client.close();
    }
  }

  static bool _isNewer(String a, String b) {
    final pa = a.split('.').map((x) => int.tryParse(x) ?? 0).toList();
    final pb = b.split('.').map((x) => int.tryParse(x) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  /// Baixa o APK da release e abre o instalador do Android.
  static Future<String?> downloadAndInstall(UpdateInfo info) async {
    if (!await RetroArchService.canInstall()) {
      await RetroArchService.openInstallPermissionSettings();
      return 'Libere "instalar apps desconhecidos" para o OpenRetroPlay e tente de novo.';
    }
    final base = await databaseFactory.getDatabasesPath();
    final dir = Directory(p.join(base, 'downloads'));
    await dir.create(recursive: true);
    final dest = File(p.join(dir.path, 'OpenRetroPlay-${info.version}.apk'));
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(info.apkUrl));
      req.headers.set('User-Agent', 'OpenRetroPlay');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        await res.drain();
        return 'O download respondeu ${res.statusCode}. Tente de novo mais tarde.';
      }
      await res.pipe(dest.openWrite());
    } finally {
      client.close();
    }
    return RetroArchService.installApk(dest);
  }
}
