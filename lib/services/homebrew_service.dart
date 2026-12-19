import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../data/homebrew_catalog.dart';
import '../data/systems.dart';

/// Download de homebrew do catálogo para a pasta de ROMs
/// (subpasta do console). Confere o SHA-256 quando o catálogo traz
/// o hash, extrai .zip quando é o caso e nunca sobrescreve um
/// arquivo que a pessoa já tenha sem avisar (retorna erro claro).
class HomebrewService {
  /// Pasta de destino do jogo dentro da pasta de ROMs.
  static Directory targetDir(String romFolder, HomebrewGame g) {
    final sys = systemById(g.system);
    final name = (sys?.name ?? g.system).replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
    return Directory(p.join(romFolder, name));
  }

  /// Arquivos já baixados deste jogo (vazio = não baixado).
  static Future<List<File>> downloadedFiles(String romFolder, HomebrewGame g) async {
    final dir = targetDir(romFolder, g);
    if (!await dir.exists()) return [];
    final marker = File(p.join(dir.path, '.homebrew-${g.id}'));
    if (!await marker.exists()) return [];
    final names = (await marker.readAsString()).split('\n').where((x) => x.isNotEmpty);
    final out = <File>[];
    for (final n in names) {
      final f = File(p.join(dir.path, n));
      if (await f.exists()) out.add(f);
    }
    return out;
  }

  static Future<bool> isDownloaded(String romFolder, HomebrewGame g) async =>
      (await downloadedFiles(romFolder, g)).isNotEmpty;

  /// Baixa e instala na biblioteca. Retorna os arquivos finais.
  /// Lança String com mensagem clara em caso de erro.
  static Future<List<File>> download(
    String romFolder,
    HomebrewGame g, {
    required void Function(double? progress) onProgress,
  }) async {
    final dir = targetDir(romFolder, g);
    await dir.create(recursive: true);
    final part = File(p.join(dir.path, '${g.fileName}.part'));
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(g.downloadUrl));
      req.headers.set('User-Agent', 'OpenRetroPlay');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        await res.drain();
        throw 'O site do autor respondeu ${res.statusCode}. Tente de novo mais tarde.';
      }
      final total = res.contentLength;
      var received = 0;
      final sink = part.openWrite();
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(total > 0 ? received / total : null);
        }
      } finally {
        await sink.close();
      }
    } on SocketException {
      throw 'Sem internet para baixar o jogo.';
    } finally {
      client.close();
    }

    // Confere o hash, quando o catálogo o traz.
    if (g.sha256 != null) {
      final digest = await sha256.bind(part.openRead()).first;
      if (digest.toString().toLowerCase() != g.sha256!.toLowerCase()) {
        await part.delete();
        throw 'O arquivo baixado não confere com o original do autor '
            '(hash diferente). Apaguei o download por segurança.';
      }
    }

    final installed = <File>[];
    if (g.fileName.toLowerCase().endsWith('.zip')) {
      final bytes = await part.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final base = p.basename(entry.name);
        // Só arquivos de jogo reconhecidos entram na biblioteca.
        if (systemForFile(base) == null) continue;
        final dest = File(p.join(dir.path, base));
        if (await dest.exists()) {
          await part.delete();
          throw 'Já existe um arquivo chamado "$base" na pasta. '
              'Não sobrescrevi nada.';
        }
        await dest.writeAsBytes(entry.content as List<int>);
        installed.add(dest);
      }
      await part.delete();
      if (installed.isEmpty) {
        throw 'O .zip do autor não tinha nenhum arquivo de jogo reconhecido.';
      }
    } else {
      final dest = File(p.join(dir.path, g.fileName));
      if (await dest.exists()) {
        await part.delete();
        throw 'Já existe um arquivo chamado "${g.fileName}" na pasta. '
            'Não sobrescrevi nada.';
      }
      installed.add(await part.rename(dest.path));
    }

    // Marca o que foi baixado, para poder apagar pelo app depois.
    final marker = File(p.join(dir.path, '.homebrew-${g.id}'));
    await marker.writeAsString(installed.map((f) => p.basename(f.path)).join('\n'));
    return installed;
  }

  /// Move o download para uma lixeira temporária (desfazer).
  static Future<List<(String, String)>> trashDownload(
      String romFolder, HomebrewGame g) async {
    final moved = <(String, String)>[];
    final files = await downloadedFiles(romFolder, g);
    for (final f in files) {
      try {
        final trash = File('${f.path}.orp-lixeira');
        if (await trash.exists()) await trash.delete();
        await f.rename(trash.path);
        moved.add((f.path, trash.path));
      } catch (_) {}
    }
    return moved;
  }

  static Future<void> restoreTrashed(List<(String, String)> moved) async {
    for (final (original, trash) in moved) {
      try {
        await File(trash).rename(original);
      } catch (_) {}
    }
  }

  /// Apaga os arquivos baixados deste jogo (só os que o app baixou).
  static Future<void> deleteDownload(String romFolder, HomebrewGame g) async {
    final files = await downloadedFiles(romFolder, g);
    for (final f in files) {
      try {
        await f.delete();
      } catch (_) {}
    }
    final marker = File(p.join(targetDir(romFolder, g).path, '.homebrew-${g.id}'));
    try {
      await marker.delete();
    } catch (_) {}
  }
}
