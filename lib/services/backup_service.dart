import 'dart:convert';
import 'dart:io';
import 'package:sqflite/sqflite.dart';
import '../data/library_db.dart';
import 'app_settings.dart';
import 'cover_service.dart';

/// Backup da biblioteca num arquivo JSON: favoritos, tempo jogado e
/// capas manuais (imagem embutida em base64). As ROMs NÃO vão no
/// backup — só os dados do app. Importar casa pelo caminho do jogo;
/// se o caminho mudou, tenta pelo título + console.
class BackupService {
  final LibraryDb lib;
  BackupService(this.lib);

  Future<String> exportJson() async {
    final games = await lib.all();
    final items = <Map<String, Object?>>[];
    for (final g in games) {
      String? coverB64;
      if (g.coverManual && g.hasCover) {
        try {
          coverB64 = base64Encode(await File(g.cover!).readAsBytes());
        } catch (_) {}
      }
      if (!g.favorite && coverB64 == null && g.playSeconds == 0) continue;
      items.add({
        'path': g.path,
        'title': g.title,
        'system': g.system,
        'favorite': g.favorite,
        'playSeconds': g.playSeconds,
        if (coverB64 != null) 'coverBase64': coverB64,
      });
    }
    return jsonEncode({
      'app': 'OpenRetroPlay',
      'backupVersion': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': appSettings.snapshot(),
      'games': items,
    });
  }

  /// Backup automático antes de atualizar o app.
  Future<String?> autoBackupBeforeUpdate() async {
    try {
      final base = await databaseFactory.getDatabasesPath();
      final dir = Directory('$base/backups');
      await dir.create(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final file = File('${dir.path}/auto-antes-de-atualizar-$stamp.json');
      await file.writeAsString(await exportJson());
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// Retorna quantos jogos foram restaurados.
  Future<int> importJson(String text) async {
    final m = jsonDecode(text) as Map<String, dynamic>;
    if (m['app'] != 'OpenRetroPlay') {
      throw 'Este arquivo não é um backup do OpenRetroPlay.';
    }
    final items = (m['games'] as List).cast<Map<String, dynamic>>();
    final games = await lib.all();
    final covers = CoverService(lib);
    var restored = 0;
    for (final item in items) {
      var game = games.where((g) => g.path == item['path']).firstOrNull;
      game ??= games
          .where((g) => g.title == item['title'] && g.system == item['system'])
          .firstOrNull;
      if (game == null) continue;
      if (item['favorite'] == true) await lib.setFavorite(game.id, true);
      final secs = (item['playSeconds'] as num?)?.toInt() ?? 0;
      if (secs > game.playSeconds) {
        await lib.addPlaySeconds(game.id, secs - game.playSeconds);
      }
      final b64 = item['coverBase64'] as String?;
      if (b64 != null) {
        final tmp = File(
            '${Directory.systemTemp.path}/orp_cover_${game.id}.png');
        await tmp.writeAsBytes(base64Decode(b64));
        await covers.setManual(game, tmp.path);
      }
      restored++;
    }
    return restored;
  }
}
