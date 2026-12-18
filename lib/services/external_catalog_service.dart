import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../data/homebrew_catalog.dart';
import '../data/systems.dart';
import 'homebrew_service.dart';

/// Catálogo externo publicado nos Releases do próprio projeto
/// (Snowplayerl/OpenRetroPlay): um arquivo `catalogo.json` e um ZIP
/// com os arquivos dos jogos, na mesma release.
///
/// Formato esperado do catalogo.json:
/// {
///   "zip": "jogos.zip",              // nome do ZIP na release (opcional:
///                                    // sem ele, usa o 1º .zip da release)
///   "jogos": [
///     {
///       "nome": "Nome do Jogo",      // obrigatório
///       "console": "gba",            // obrigatório: id de systems.dart
///       "arquivo": "Nome do Jogo.gba", // arquivo dentro do ZIP
///                                    // (opcional se o nome do arquivo,
///                                    // sem extensão, for igual ao "nome")
///       "autor": "Nome do autor",    // obrigatório
///       "licenca": "MIT",            // obrigatório
///       "licencaUrl": "https://...", // opcional, link da permissão
///       "paginaUrl": "https://...",  // opcional, página do autor
///       "descricao": "...",          // opcional
///       "capa": "Pokemon - Emerald Version (USA, Europe)",
///                                    // opcional: nome oficial para
///                                    // buscar a capa no Libretro,
///                                    // quando o arquivo local tem
///                                    // outro nome (ex.: pt-BR)
///       "tamanho": 123456,           // opcional, bytes
///       "sha256": "abc..."           // opcional, hash do arquivo do jogo
///     }
///   ]
/// }
///
/// Entrada sem nome/console/autor/licença (ou com console
/// desconhecido) é ignorada e contada em [ExternalCatalog.skipped]:
/// o catálogo só lista jogo com autor e licença declarados.
class ExternalCatalog {
  final List<HomebrewGame> games;
  final String zipUrl;
  final String zipName;
  final int zipSize;
  final int skipped;
  const ExternalCatalog({
    required this.games,
    required this.zipUrl,
    required this.zipName,
    required this.zipSize,
    required this.skipped,
  });
}

class ExternalCatalogService {
  static const _api =
      'https://api.github.com/repos/Snowplayerl/OpenRetroPlay/releases?per_page=10';

  /// Busca a release mais recente que tenha um asset `catalogo.json`
  /// e um ZIP, baixa o catálogo e devolve os jogos dele.
  /// Lança String com mensagem clara (sem catálogo, sem internet...).
  static Future<ExternalCatalog> fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final releases = await _getJson(client, _api);
      if (releases is! List) {
        throw 'Resposta inesperada do GitHub ao procurar o catálogo.';
      }
      for (final r in releases) {
        if (r is! Map) continue;
        final assets = (r['assets'] as List? ?? []).whereType<Map>().toList();
        Map? catalogAsset;
        final zips = <Map>[];
        for (final a in assets) {
          final name = (a['name'] as String? ?? '').toLowerCase();
          if (name == 'catalogo.json') catalogAsset = a;
          if (name.endsWith('.zip')) zips.add(a);
        }
        if (catalogAsset == null) continue;
        final catalogUrl = catalogAsset['browser_download_url'] as String?;
        if (catalogUrl == null) continue;
        final text = await _getText(client, catalogUrl);
        // O campo "zip" do catálogo escolhe o ZIP pelo nome; sem
        // ele, vale o primeiro .zip da mesma release.
        final wanted = _wantedZipName(text)?.toLowerCase();
        Map? zipAsset;
        for (final z in zips) {
          if (wanted == null ||
              (z['name'] as String? ?? '').toLowerCase() == wanted) {
            zipAsset = z;
            break;
          }
        }
        if (zipAsset == null) {
          throw 'Achei o catalogo.json na release, mas não o ZIP '
              '${wanted ?? 'dos jogos'} junto dele. Publique os dois '
              'na mesma release.';
        }
        return parseCatalog(
          text,
          zipUrl: zipAsset['browser_download_url'] as String? ?? '',
          zipName: zipAsset['name'] as String? ?? 'jogos.zip',
          zipSize: (zipAsset['size'] as num?)?.toInt() ?? 0,
        );
      }
      throw 'Ainda não há catalogo.json publicado nos Releases do '
          'projeto. Quando ele for publicado (junto do ZIP dos '
          'jogos), os jogos aparecem aqui.';
    } on SocketException {
      throw 'Sem internet para ler o catálogo dos Releases.';
    } finally {
      client.close();
    }
  }

  static Future<dynamic> _getJson(HttpClient client, String url) async {
    final text = await _getText(client, url);
    try {
      return jsonDecode(text);
    } catch (_) {
      throw 'O GitHub respondeu algo que não consegui ler. Tente de novo.';
    }
  }

  static Future<String> _getText(HttpClient client, String url) async {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('Accept', 'application/vnd.github+json');
    req.headers.set('User-Agent', 'OpenRetroPlay');
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      await res.drain();
      throw 'O GitHub respondeu ${res.statusCode} ao ler o catálogo. '
          'Tente de novo mais tarde.';
    }
    return res.transform(utf8.decoder).join();
  }

  static String? _wantedZipName(String catalogText) {
    try {
      final m = jsonDecode(catalogText);
      if (m is Map) return (m['zip'] ?? m['arquivoZip']) as String?;
    } catch (_) {}
    return null;
  }

  /// Interpreta o texto do catalogo.json. Separado do download
  /// para poder ser testado sem rede.
  static ExternalCatalog parseCatalog(
    String text, {
    required String zipUrl,
    required String zipName,
    int zipSize = 0,
  }) {
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      throw 'O catalogo.json publicado não é um JSON válido.';
    }
    final List<dynamic> entries;
    if (decoded is List) {
      entries = decoded;
    } else if (decoded is Map) {
      final list = decoded['jogos'] ?? decoded['games'] ?? decoded['itens'];
      if (list is! List) {
        throw 'O catalogo.json precisa de uma lista "jogos".';
      }
      entries = list;
    } else {
      throw 'O catalogo.json precisa ser um objeto com a lista "jogos".';
    }

    String field(Map m, List<String> names) {
      for (final n in names) {
        final v = m[n];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
      return '';
    }

    final games = <HomebrewGame>[];
    var skipped = 0;
    for (final e in entries) {
      if (e is! Map) {
        skipped++;
        continue;
      }
      final title = field(e, ['nome', 'name', 'titulo', 'title']);
      final system = field(e, ['console', 'sistema', 'system']).toLowerCase();
      final author = field(e, ['autor', 'author']);
      final license = field(e, ['licenca', 'licença', 'license']);
      // Sem nome, console conhecido, autor ou licença, não entra.
      if (title.isEmpty ||
          systemById(system) == null ||
          author.isEmpty ||
          license.isEmpty) {
        skipped++;
        continue;
      }
      // Arquivo dentro do ZIP; sem o campo, procura um arquivo com
      // o mesmo nome do jogo (sem extensão) na hora de baixar.
      var file = field(e, ['arquivo', 'file', 'arquivoNoZip']);
      if (file.isEmpty) file = title;
      final size = e['tamanho'] ?? e['size'] ?? e['sizeBytes'];
      final slug = title
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
      games.add(HomebrewGame(
        id: 'catalogo-$system-$slug',
        title: title,
        system: system,
        author: author,
        license: license,
        licenseUrl: field(e, ['licencaUrl', 'licenseUrl', 'permissaoUrl']),
        pageUrl: field(e, ['paginaUrl', 'pageUrl', 'pagina', 'url']),
        // O download vem do ZIP da release, não de um link direto.
        downloadUrl: zipUrl,
        fileName: p.basename(file),
        sizeBytes: size is num ? size.toInt() : 0,
        sha256: field(e, ['sha256', 'hash']).isEmpty
            ? null
            : field(e, ['sha256', 'hash']),
        description: field(e, ['descricao', 'descrição', 'description']),
        coverName: field(e, ['capa', 'cover', 'nomeCapa', 'capaNome']).isEmpty
            ? null
            : field(e, ['capa', 'cover', 'nomeCapa', 'capaNome']),
      ));
    }
    return ExternalCatalog(
      games: games,
      zipUrl: zipUrl,
      zipName: zipName,
      zipSize: zipSize,
      skipped: skipped,
    );
  }

  /// Baixa o ZIP da release (com cache local), extrai só o arquivo
  /// deste jogo para a subpasta do console e marca o download,
  /// igual ao catálogo embutido. Nunca sobrescreve arquivo existente.
  static Future<List<File>> downloadGame(
    String romFolder,
    ExternalCatalog catalog,
    HomebrewGame g, {
    required void Function(double? progress) onProgress,
  }) async {
    final zipFile = await _downloadZip(catalog, onProgress);
    final bytes = await zipFile.readAsBytes();
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw 'O ZIP publicado na release não abriu. Confira o arquivo '
          '${catalog.zipName} e publique de novo.';
    }
    final entry = _findEntry(archive, g);
    if (entry == null) {
      throw 'Não achei "${g.fileName}" dentro de ${catalog.zipName}. '
          'Confira se o campo "arquivo" do catalogo.json bate com o '
          'nome do arquivo no ZIP.';
    }
    final data = entry.content as List<int>;
    if (g.sha256 != null &&
        sha256.convert(data).toString().toLowerCase() !=
            g.sha256!.toLowerCase()) {
      throw 'O arquivo de "${g.title}" no ZIP não confere com o '
          'hash do catalogo.json. Não instalei nada.';
    }
    final dir = HomebrewService.targetDir(romFolder, g);
    await dir.create(recursive: true);
    final destName = p.basename(entry.name);
    final dest = File(p.join(dir.path, destName));
    if (await dest.exists()) {
      throw 'Já existe um arquivo chamado "$destName" na pasta. '
          'Não sobrescrevi nada.';
    }
    await dest.writeAsBytes(data);
    final marker = File(p.join(dir.path, '.homebrew-${g.id}'));
    await marker.writeAsString(destName);
    return [dest];
  }

  /// Acha a entrada do jogo no ZIP: caminho exato do campo
  /// "arquivo", senão nome do arquivo igual, senão nome sem
  /// extensão igual ao nome do jogo (sem diferenciar maiúsculas).
  static ArchiveFile? _findEntry(Archive archive, HomebrewGame g) {
    final wanted = g.fileName.toLowerCase();
    final wantedBase = p.basenameWithoutExtension(g.fileName).toLowerCase();
    ArchiveFile? byBase;
    for (final entry in archive) {
      if (!entry.isFile) continue;
      final name = entry.name.replaceAll('\\', '/');
      if (name.toLowerCase() == wanted ||
          p.basename(name).toLowerCase() == wanted) {
        return entry;
      }
      if (p.basenameWithoutExtension(name).toLowerCase() == wantedBase) {
        byBase ??= entry;
      }
    }
    return byBase;
  }

  /// ZIP da release em cache local: se já baixou e o tamanho bate
  /// com o da release, reaproveita em vez de baixar de novo.
  static Future<File> _downloadZip(
    ExternalCatalog catalog,
    void Function(double? progress) onProgress,
  ) async {
    final cacheDir = Directory(p.join(Directory.systemTemp.path, 'openretroplay'));
    await cacheDir.create(recursive: true);
    final key = sha256.convert(utf8.encode(catalog.zipUrl)).toString().substring(0, 12);
    final dest = File(p.join(cacheDir.path, '$key-${catalog.zipName}'));
    if (await dest.exists() &&
        (catalog.zipSize <= 0 || await dest.length() == catalog.zipSize)) {
      onProgress(1);
      return dest;
    }
    final part = File('${dest.path}.part');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(catalog.zipUrl));
      req.headers.set('User-Agent', 'OpenRetroPlay');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        await res.drain();
        throw 'O GitHub respondeu ${res.statusCode} ao baixar '
            '${catalog.zipName}. Tente de novo mais tarde.';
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
      throw 'Sem internet para baixar ${catalog.zipName}.';
    } finally {
      client.close();
    }
    if (await dest.exists()) await dest.delete();
    return part.rename(dest.path);
  }
}
