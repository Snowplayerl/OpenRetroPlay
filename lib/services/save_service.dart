import 'dart:io';
import 'package:path/path.dart' as p;
import '../data/game.dart';

/// Saves encontrados na pasta de ROMs (.srm, .sav, .state etc.).
class SaveFile {
  final String path;
  final Game? game; // jogo com o mesmo nome, se houver
  final bool besideRom; // já está na mesma pasta da ROM
  final DateTime? modified; // data do último save
  const SaveFile(this.path, this.game, this.besideRom, [this.modified]);
  String get name => p.basename(path);
}

const _saveExtensions = {'srm', 'sav', 'state', 'ss0', 'ss1', 'ss2', 'dsv', 'rtc'};

class SaveService {
  /// Procura arquivos de save na pasta e casa com os jogos pelo nome.
  static Future<List<SaveFile>> find(String romFolder, List<Game> games) async {
    final byBase = <String, Game>{};
    for (final g in games) {
      byBase[p.basenameWithoutExtension(g.path).toLowerCase()] = g;
    }
    final out = <SaveFile>[];
    try {
      await for (final e
          in Directory(romFolder).list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final ext = p.extension(e.path).replaceFirst('.', '').toLowerCase();
        if (!_saveExtensions.contains(ext)) continue;
        final base = p.basenameWithoutExtension(e.path).toLowerCase();
        final game = byBase[base];
        final beside = game != null &&
            p.dirname(e.path) == p.dirname(game.path);
        DateTime? modified;
        try {
          modified = await e.lastModified();
        } catch (_) {}
        out.add(SaveFile(e.path, game, beside, modified));
      }
    } catch (_) {}
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  /// Copia cada save com jogo conhecido para junto da ROM (o
  /// RetroArch espera o save ao lado do jogo ou na pasta dele).
  /// Não apaga o original. Retorna quantos foram copiados.
  static Future<int> organize(List<SaveFile> saves) async {
    var n = 0;
    for (final s in saves) {
      if (s.game == null || s.besideRom) continue;
      final dest = p.join(p.dirname(s.game!.path), s.name);
      if (await File(dest).exists()) continue;
      try {
        await File(s.path).copy(dest);
        n++;
      } catch (_) {}
    }
    return n;
  }
}
