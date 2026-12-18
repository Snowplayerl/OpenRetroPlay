import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../data/game.dart';
import '../data/library_db.dart';

/// Repositórios de miniaturas do Libretro, um por console
/// (github.com/libretro-thumbnails). Arcade fica de fora: os nomes são diferentes.
const _repos = <String, String>{
  'nes': 'Nintendo_-_Nintendo_Entertainment_System',
  'snes': 'Nintendo_-_Super_Nintendo_Entertainment_System',
  'gb': 'Nintendo_-_Game_Boy',
  'gbc': 'Nintendo_-_Game_Boy_Color',
  'gba': 'Nintendo_-_Game_Boy_Advance',
  'nds': 'Nintendo_-_Nintendo_DS',
  'n64': 'Nintendo_-_Nintendo_64',
  'md': 'Sega_-_Mega_Drive_-_Genesis',
  'sms': 'Sega_-_Master_System_-_Mark_III',
  'ps1': 'Sony_-_PlayStation',
  'psp': 'Sony_-_PlayStation_Portable',
};

/// Resumo da busca, para mostrar na tela.
class CoverReport {
  int tried = 0, found = 0, missing = 0, failed = 0;
  String? firstError;

  String get text {
    final b = StringBuffer('Capas: $found baixadas, $missing não encontradas, $failed com erro.');
    if (firstError != null) b.write('\nPrimeiro erro: $firstError');
    return b.toString();
  }
}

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
  Future<CoverReport> fetchAll({required void Function() onProgress}) async {
    final report = CoverReport();
    final dir = await _dir();
    final pending = await lib.pendingCovers();
    for (final g in pending) {
      await _fetchOne(g, dir, report);
      if (report.found > 0 && report.found % 8 == 0) onProgress();
    }
    onProgress();
    return report;
  }

  Future<void> _fetchOne(Game g, Directory dir, CoverReport report) async {
    final repo = _repos[g.system];
    if (repo == null) {
      await lib.setCover(g.id, '');
      return;
    }
    report.tried++;
    final name = _safe(p.basenameWithoutExtension(g.path));
    final file = File(p.join(dir.path, '${g.id}.png'));

    final urls = <Uri>[
      Uri(
          scheme: 'https',
          host: 'raw.githubusercontent.com',
          pathSegments: ['libretro-thumbnails', repo, 'master', 'Named_Boxarts', '$name.png']),
      Uri(
          scheme: 'https',
          host: 'thumbnails.libretro.com',
          pathSegments: [repo.replaceAll('_', ' '), 'Named_Boxarts', '$name.png']),
    ];

    var allMissing = true;
    for (final u in urls) {
      try {
        final status = await _download(u, file);
        if (status == 200 && await file.length() > 0) {
          await lib.setCover(g.id, file.path);
          report.found++;
          return;
        }
        if (status != 404) {
          allMissing = false;
          report.firstError ??= 'resposta $status em ${u.host}';
        }
      } catch (e) {
        allMissing = false;
        report.firstError ??= '${u.host}: $e';
      }
    }
    if (allMissing) {
      await lib.setCover(g.id, ''); // não existe no banco: não tenta de novo sozinho
      report.missing++;
    } else {
      report.failed++; // erro de rede: continua pendente e tenta na próxima vez
    }
  }

  Future<int> _download(Uri uri, File dest) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        await res.drain();
        return res.statusCode;
      }
      await res.pipe(dest.openWrite());
      return 200;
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