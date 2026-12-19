import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../data/game.dart';
import '../data/library_db.dart';
import '../data/systems.dart';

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
  'gg': 'Sega_-_Game_Gear',
  'segacd': 'Sega_-_Mega-CD_-_Sega_CD',
  'sega32x': 'Sega_-_32X',
  'saturn': 'Sega_-_Saturn',
  'dreamcast': 'Sega_-_Dreamcast',
  'pce': 'NEC_-_PC_Engine_-_TurboGrafx_16',
  'atari2600': 'Atari_-_2600',
  'atari7800': 'Atari_-_7800',
  'lynx': 'Atari_-_Lynx',
  'ws': 'Bandai_-_WonderSwan',
  'ngp': 'SNK_-_Neo_Geo_Pocket',
  'vb': 'Nintendo_-_Virtual_Boy',
  'coleco': 'Coleco_-_ColecoVision',
  'vectrex': 'GCE_-_Vectrex',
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
  /// Erro temporário de rede (ex.: DNS na primeira abertura) é
  /// retentado na mesma sessão, com espera crescente, em vez de
  /// só tentar de novo ao reiniciar o app.
  Future<CoverReport> fetchAll({required void Function() onProgress}) async {
    final report = CoverReport();
    final dir = await _dir();
    var pending = await lib.pendingCovers();
    report.tried = pending.length;
    const waits = [Duration.zero, Duration(seconds: 3), Duration(seconds: 8)];
    for (var attempt = 0; attempt < waits.length && pending.isNotEmpty; attempt++) {
      if (waits[attempt] > Duration.zero) await Future.delayed(waits[attempt]);
      final retry = <Game>[];
      for (final g in pending) {
        final outcome = await _fetchOne(g, dir, report);
        if (outcome == 'found') {
          report.found++;
          if (report.found % 8 == 0) onProgress();
        } else if (outcome == 'missing') {
          report.missing++;
        } else if (outcome == 'failed') {
          retry.add(g);
        }
      }
      pending = retry;
      onProgress();
    }
    report.failed = pending.length;
    if (report.failed == 0) report.firstError = null;
    onProgress();
    return report;
  }

  Future<String> _fetchOne(Game g, Directory dir, CoverReport report) async {
    final repo = _repos[g.system] ?? _repos[systemForExtension(g.path)?.id];
    if (repo == null) {
      await lib.setCover(g.id, '');
      return 'skip';
    }
    // Apelido de capa (ROM traduzida etc.) manda na busca; sem
    // ele, o nome do arquivo, como sempre.
    final name = _safe((g.coverName != null && g.coverName!.isNotEmpty)
        ? g.coverName!
        : p.basenameWithoutExtension(g.path));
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
          return 'found';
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
      return 'missing';
    }
    // Erro de rede: continua pendente (cover null) e é retentado
    // na mesma sessão pelo fetchAll; nunca vira "não encontrada".
    return 'failed';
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
    await lib.setCover(g.id, dest.path, manual: true);
  }

  /// Usa a capa de outro jogo (ex.: capa do Emerald numa hack ROM).
  /// Copia o arquivo, para um não depender do outro.
  Future<void> useCoverFrom(Game target, Game source) async {
    if (!source.hasCover) return;
    await setManual(target, source.cover!);
  }
}