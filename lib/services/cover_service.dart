import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../data/game.dart';
import '../data/library_db.dart';

/// Pastas do banco de miniaturas do Libretro (thumbnails.libretro.com).
/// Arcade fica de fora: os nomes lá são diferentes dos nomes dos arquivos.
const _folders = <String, String>{
  'nes': 'Nintendo - Nintendo Entertainment System',
  'snes': 'Nintendo - Super Nintendo Entertainment System',
  'gb': 'Nintendo - Game Boy',
  'gbc': 'Nintendo - Game Boy Color',
  'gba': 'Nintendo - Game Boy Advance',
  'nds': 'Nintendo - Nintendo DS',
  'n64': 'Nintendo - Nintendo 64',
  'md': 'Sega - Mega Drive - Genesis',
  'sms': 'Sega - Master System - Mark III',
  'ps1': 'Sony - PlayStation',
  'psp': 'Sony - PlayStation Portable',
};

class CoverService {
  final LibraryDb lib;
  CoverService(this.lib);

  static Future<Directory> _dir() async {
    final base = await databaseFactory.getDatabasesPath();
    final d = Directory(p.join(base, 'covers'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// O Libretro troca estes caracteres por "_" nos nomes dos arquivos.
  static String _safe(String n) => n.replaceAll(RegExp(r'[&*/:`<>?\\|"]'), '_');

  /// Busca a capa de todos os jogos que ainda não foram tentados.
  /// Chama [onProgress] de tempos em tempos para a tela se atualizar.
  Future<void> fetchAll({required void Function() onProgress}) async {
    final dir = await _dir();
    final pending = await lib.pendingCovers();
    var found = 0;
    for (final g in pending) {
      final ok = await _fetchOne(g, dir);
      if (ok) {
        found++;
        if (found % 8 == 0) onProgress();
      }
    }
    onProgress();
  }

  /// Retorna true se baixou uma capa nova.
  Future<bool> _fetchOne(Game g, Directory dir) async {
    final folder = _folders[g.system];
    if (folder == null) {
      await lib.setCover(g.id, '');
      return false;
    }
    final name = _safe(p.basenameWithoutExtension(g.path));
    final uri = Uri(
        scheme: 'https',
        host: 'thumbnails.libretro.com',
        pathSegments: [folder, 'Named_Boxarts', '$name.png']);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode == 404) {
        await res.drain();
        await lib.setCover(g.id, '');
        return false;
      }
      if (res.statusCode != 200) {
        await res.drain();
        return false;
      }
      final file = File(p.join(dir.path, '${g.id}.png'));
      await res.pipe(file.openWrite());
      await lib.setCover(g.id, file.path);
      return true;
    } catch (_) {
      return false; // sem internet: continua pendente e tenta de novo depois
    } finally {
      client.close();
    }
  }

  /// Usa uma imagem escolhida pelo usuário como capa.
  Future<void> setManual(Game g, String sourcePath) async {
    final dir = await _dir();
    final ext = p.extension(sourcePath).isEmpty ? '.png' : p.extension(sourcePath);
    final dest = File(p.join(dir.path, '${g.id}_${DateTime.now().millisecondsSinceEpoch}$ext'));
    await File(sourcePath).copy(dest.path);
    await lib.setCover(g.id, dest.path);
  }
}