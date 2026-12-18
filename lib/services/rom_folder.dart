import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../data/systems.dart';

/// Pasta de ROMs do app.
///
/// Na primeira abertura o app cria `OpenRetroPlay/ROMs` na memória
/// interna, com uma subpasta por console, e essa vira a pasta padrão
/// de varredura. A pessoa pode trocar a pasta manualmente quando
/// quiser. O app nunca apaga nem move ROMs da pessoa: só cria pastas
/// (se não existirem) e lê os arquivos.
class RomFolder {
  /// Pasta padrão na memória interna do Android.
  static const defaultPath = '/storage/emulated/0/OpenRetroPlay/ROMs';

  final String path;

  /// true se a configuração inicial já foi feita (não pergunta de novo).
  final bool setupDone;

  const RomFolder(this.path, {this.setupDone = false});

  static Future<File> _settingsFile() async {
    final dir = await databaseFactory.getDatabasesPath();
    return File(p.join(dir, 'openretroplay_settings.json'));
  }

  /// Lê a configuração salva. Null = primeira abertura.
  static Future<RomFolder?> load() async {
    try {
      final f = await _settingsFile();
      if (!await f.exists()) return null;
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final path = m['romFolder'] as String?;
      if (path == null || path.isEmpty) return null;
      return RomFolder(path, setupDone: m['setupDone'] == true);
    } catch (_) {
      return null;
    }
  }

  Future<void> save() async {
    final f = await _settingsFile();
    await f.writeAsString(jsonEncode({
      'romFolder': path,
      'setupDone': setupDone,
    }));
  }

  /// Cria a pasta e uma subpasta por console (só o que faltar).
  /// Não apaga, não move e não renomeia nada que já exista.
  Future<void> ensureConsoleFolders() async {
    await Directory(path).create(recursive: true);
    for (final s in systems) {
      final name = s.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
      await Directory(p.join(path, name)).create(recursive: true);
    }
  }
}
