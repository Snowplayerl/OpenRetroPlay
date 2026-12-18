import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'game.dart';
import 'systems.dart';

class LibraryDb {
  final Database db;
  LibraryDb(this.db);

  static Future<LibraryDb> open() async {
    final dir = await databaseFactory.getDatabasesPath();
    final db = await databaseFactory.openDatabase(p.join(dir, 'fliperama.db'),
        options: OpenDatabaseOptions(
            version: 4,
            onCreate: (d, v) async {
              await d.execute('CREATE TABLE games(id INTEGER PRIMARY KEY, title TEXT, path TEXT UNIQUE, '
                  'system TEXT, favorite INTEGER DEFAULT 0, last_played INTEGER, cover TEXT, '
                  'cover_manual INTEGER DEFAULT 0, play_seconds INTEGER DEFAULT 0, '
                  'file_size INTEGER DEFAULT 0, cover_name TEXT)');
            },
            onUpgrade: (d, oldV, newV) async {
              if (oldV < 2) await d.execute('ALTER TABLE games ADD COLUMN cover TEXT');
              if (oldV < 3) {
                await d.execute('ALTER TABLE games ADD COLUMN cover_manual INTEGER DEFAULT 0');
                await d.execute('ALTER TABLE games ADD COLUMN play_seconds INTEGER DEFAULT 0');
                await d.execute('ALTER TABLE games ADD COLUMN file_size INTEGER DEFAULT 0');
              }
              if (oldV < 4) {
                await d.execute('ALTER TABLE games ADD COLUMN cover_name TEXT');
              }
            }));
    return LibraryDb(db);
  }

  /// Varre uma pasta e cadastra ROMs reconhecidas pela extensão. Retorna quantas encontrou.
  Future<int> scanFolder(String dir) async {
    var n = 0;
    final batch = db.batch();
    await for (final e in Directory(dir).list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final s = systemForFile(e.path);
      if (s == null) continue;
      var size = 0;
      try {
        size = await e.length();
      } catch (_) {}
      batch.insert(
          'games',
          {'title': cleanTitle(e.path), 'path': e.path, 'system': s.id, 'file_size': size},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      // Atualiza o tamanho de quem já existia sem tamanho (duplicados).
      batch.update('games', {'file_size': size},
          where: 'path=? AND (file_size IS NULL OR file_size=0)', whereArgs: [e.path]);
      n++;
    }
    await batch.commit(noResult: true);
    return n;
  }

  Future<List<Game>> list({String? system, String query = '', bool favs = false, bool recent = false, bool noCover = false}) async {
    final w = <String>[];
    final a = <Object?>[];
    if (system != null) { w.add('system=?'); a.add(system); }
    if (query.isNotEmpty) { w.add('title LIKE ?'); a.add('%$query%'); }
    if (favs) w.add('favorite=1');
    if (recent) w.add('last_played IS NOT NULL');
    if (noCover) w.add("(cover IS NULL OR cover='')");
    final rows = await db.query('games',
        where: w.isEmpty ? null : w.join(' AND '),
        whereArgs: a,
        orderBy: recent ? 'last_played DESC' : 'title COLLATE NOCASE');
    return rows.map(Game.fromMap).toList();
  }

  Future<List<Game>> all() async {
    final rows = await db.query('games', orderBy: 'title COLLATE NOCASE');
    return rows.map(Game.fromMap).toList();
  }

  /// Jogos que ainda não tiveram a capa buscada.
  Future<List<Game>> pendingCovers() async {
    final rows = await db.query('games', where: 'cover IS NULL');
    return rows.map(Game.fromMap).toList();
  }

  /// Grava o resultado: caminho da imagem, '' (não achou) ou null (tentar de novo depois).
  Future<void> setCover(int id, String? cover, {bool manual = false}) => db.update(
      'games', {'cover': cover, 'cover_manual': manual ? 1 : 0},
      where: 'id=?', whereArgs: [id]);

  /// Apelido de busca da capa (nome oficial no Libretro) para
  /// ROM com nome local diferente, ex.: traduzida pt-BR. Limpa a
  /// capa atual para buscar de novo com o apelido (capa manual
  /// escolhida na galeria não é apagada por isto: quem chama
  /// decide; aqui só grava o apelido e marca para rebuscar).
  Future<void> setCoverName(int id, String? name) => db.update(
      'games',
      {
        'cover_name': (name == null || name.trim().isEmpty) ? null : name.trim(),
        'cover': null,
        'cover_manual': 0,
      },
      where: 'id=?',
      whereArgs: [id]);

  Future<void> setFavorite(int id, bool v) =>
      db.update('games', {'favorite': v ? 1 : 0}, where: 'id=?', whereArgs: [id]);

  Future<void> markPlayed(int id) => db.update('games', {'last_played': DateTime.now().millisecondsSinceEpoch},
      where: 'id=?', whereArgs: [id]);

  /// Soma segundos jogados (estimativa: abrir o RetroArch até voltar).
  Future<void> addPlaySeconds(int id, int seconds) async {
    if (seconds <= 0) return;
    await db.rawUpdate(
        'UPDATE games SET play_seconds = COALESCE(play_seconds,0) + ? WHERE id=?',
        [seconds, id]);
  }

  /// Remove da biblioteca (NÃO apaga o arquivo da ROM).
  Future<void> removeFromLibrary(int id) =>
      db.delete('games', where: 'id=?', whereArgs: [id]);

  /// Recoloca um jogo removido da biblioteca (desfazer exclusão).
  Future<void> restoreGame(Game g) => db.insert(
        'games',
        {
          'id': g.id,
          'title': g.title,
          'path': g.path,
          'system': g.system,
          'favorite': g.favorite ? 1 : 0,
          'last_played': g.lastPlayed,
          'cover': g.cover,
          'cover_manual': g.coverManual ? 1 : 0,
          'play_seconds': g.playSeconds,
          'file_size': g.fileSize,
          'cover_name': g.coverName,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// Grupos de possíveis duplicados: mesmo console, mesmo título
  /// limpo e mesmo tamanho de arquivo, em caminhos diferentes.
  Future<List<List<Game>>> duplicates() async {
    final games = await all();
    final groups = <String, List<Game>>{};
    for (final g in games) {
      if (g.fileSize <= 0) continue;
      final key = '${g.system}|${g.title.toLowerCase()}|${g.fileSize}';
      groups.putIfAbsent(key, () => []).add(g);
    }
    return groups.values.where((l) => l.length > 1).toList();
  }
}
