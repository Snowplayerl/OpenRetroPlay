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
            version: 2,
            onCreate: (d, v) async {
              await d.execute('CREATE TABLE games(id INTEGER PRIMARY KEY, title TEXT, path TEXT UNIQUE, '
                  'system TEXT, favorite INTEGER DEFAULT 0, last_played INTEGER, cover TEXT)');
            },
            onUpgrade: (d, oldV, newV) async {
              if (oldV < 2) await d.execute('ALTER TABLE games ADD COLUMN cover TEXT');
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
      batch.insert('games', {'title': cleanTitle(e.path), 'path': e.path, 'system': s.id},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      n++;
    }
    await batch.commit(noResult: true);
    return n;
  }

  Future<List<Game>> list({String? system, String query = '', bool favs = false, bool recent = false}) async {
    final w = <String>[];
    final a = <Object?>[];
    if (system != null) { w.add('system=?'); a.add(system); }
    if (query.isNotEmpty) { w.add('title LIKE ?'); a.add('%$query%'); }
    if (favs) w.add('favorite=1');
    if (recent) w.add('last_played IS NOT NULL');
    final rows = await db.query('games',
        where: w.isEmpty ? null : w.join(' AND '),
        whereArgs: a,
        orderBy: recent ? 'last_played DESC' : 'title COLLATE NOCASE');
    return rows.map(Game.fromMap).toList();
  }

  /// Jogos que ainda não tiveram a capa buscada.
  Future<List<Game>> pendingCovers() async {
    final rows = await db.query('games', where: 'cover IS NULL');
    return rows.map(Game.fromMap).toList();
  }

  /// Grava o resultado: caminho da imagem, '' (não achou) ou null (tentar de novo depois).
  Future<void> setCover(int id, String? cover) =>
      db.update('games', {'cover': cover}, where: 'id=?', whereArgs: [id]);

  Future<void> setFavorite(int id, bool v) =>
      db.update('games', {'favorite': v ? 1 : 0}, where: 'id=?', whereArgs: [id]);
  Future<void> markPlayed(int id) => db.update('games', {'last_played': DateTime.now().millisecondsSinceEpoch},
      where: 'id=?', whereArgs: [id]);
}