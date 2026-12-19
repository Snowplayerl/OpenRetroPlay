import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/homebrew_catalog.dart';
import '../data/library_db.dart';
import '../data/systems.dart';
import '../services/external_catalog_service.dart';
import '../services/device_service.dart';
import '../services/diagnostics_service.dart';
import '../services/homebrew_service.dart';
import '../services/app_settings.dart';

/// Biblioteca homebrew online: só jogos gratuitos com permissão do
/// autor, baixados direto da fonte dele para a pasta de ROMs.
class HomebrewPage extends StatefulWidget {
  final LibraryDb db;
  final String romFolder;
  const HomebrewPage({super.key, required this.db, required this.romFolder});

  @override
  State<HomebrewPage> createState() => _HomebrewPageState();
}

class _HomebrewPageState extends State<HomebrewPage> {
  final _downloaded = <String, bool>{};
  final _busy = <String, double?>{};
  final _queue = <HomebrewGame>[];
  bool _downloading = false;

  /// Catálogo externo (catalogo.json + ZIP nos Releases do projeto).
  ExternalCatalog? _external;
  String? _externalError;
  bool _externalLoading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
    _loadExternal();
  }

  Future<void> _refresh() async {
    for (final g in homebrewCatalog) {
      _downloaded[g.id] = await HomebrewService.isDownloaded(widget.romFolder, g);
    }
    final ext = _external;
    if (ext != null) {
      for (final g in ext.games) {
        _downloaded[g.id] =
            await HomebrewService.isDownloaded(widget.romFolder, g);
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadExternal() async {
    setState(() {
      _externalLoading = true;
      _externalError = null;
    });
    try {
      final catalog = await ExternalCatalogService.fetch();
      if (!mounted) return;
      setState(() {
        _external = catalog;
        _externalLoading = false;
      });
      _refresh();
    } catch (e) {
      // Sem catálogo publicado/sem internet: avisa na seção, sem
      // quebrar o resto da tela.
      if (!mounted) return;
      setState(() {
        _external = null;
        _externalError = '$e';
        _externalLoading = false;
      });
    }
  }

  void _msg(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 8)));

  /// Fila de downloads: um por vez, na ordem clicada.
  Future<void> _download(HomebrewGame g) async {
    if (_busy.containsKey(g.id) || _queue.any((x) => x.id == g.id)) return;
    if (_downloading) {
      _queue.add(g);
      _msg('"${g.title}" entrou na fila (${_queue.length} aguardando).');
      return;
    }
    _downloading = true;
    try {
      await _downloadNow(g);
      while (_queue.isNotEmpty && mounted) {
        await _downloadNow(_queue.removeAt(0));
      }
    } finally {
      _downloading = false;
    }
  }

  Future<void> _downloadNow(HomebrewGame g) async {
    // Aviso de espaço antes de baixar arquivo grande.
    final free = await DeviceService.freeSpace();
    if (!mounted) return;
    if (free != null &&
        g.sizeBytes > 0 &&
        (free < g.sizeBytes * 2 || free < 200 * 1024 * 1024)) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Pouco espaço livre'),
          content: Text(
            '"${g.title}" tem ${formatBytes(g.sizeBytes)} e só há '
            '${formatBytes(free)} livres no aparelho. Baixar mesmo assim?',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Baixar mesmo assim')),
          ],
        ),
      );
      if (go != true) return;
    }
    if (!await DeviceService.isOnline()) {
      _msg('Sem internet: o download precisa de conexão. '
          'Sua biblioteca local continua funcionando.');
      return;
    }
    setState(() => _busy[g.id] = null);
    try {
      final ext = _external;
      if (ext != null && ext.games.any((x) => x.id == g.id)) {
        // Jogo do catálogo externo: sai de dentro do ZIP da release.
        await ExternalCatalogService.downloadGame(widget.romFolder, ext, g,
            onProgress: (v) {
          if (mounted) setState(() => _busy[g.id] = v);
        });
      } else {
        await HomebrewService.download(widget.romFolder, g,
            onProgress: (v) {
          if (mounted) setState(() => _busy[g.id] = v);
        });
      }
      await widget.db.scanFolder(widget.romFolder);
      // Apelido de capa do catálogo: grava no jogo baixado para a
      // busca automática usar o nome oficial, sem renomear nada.
      if (g.coverName != null && g.coverName!.isNotEmpty) {
        final all = await widget.db.all();
        for (final game in all) {
          if (game.system == g.system &&
              game.path.split('/').last == g.fileName) {
            await widget.db.setCoverName(game.id, g.coverName);
          }
        }
      }
      appSettings.logInstall('Homebrew baixado: ${g.title}');
      _msg('"${g.title}" baixado! Ele já está na biblioteca principal.');
    } catch (e) {
      ErrorLog.record('Baixar ${g.title}', e);
      _msg('$e');
    } finally {
      if (mounted) setState(() => _busy.remove(g.id));
      _refresh();
    }
  }

  Future<void> _delete(HomebrewGame g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Apagar "${g.title}"?'),
        content: const Text('O arquivo baixado será apagado da pasta de ROMs. '
            'Você pode baixar de novo quando quiser.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true) return;
    final moved = await HomebrewService.trashDownload(widget.romFolder, g);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"${g.title}" apagado.'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () async {
            await HomebrewService.restoreTrashed(moved);
            _refresh();
          },
        ),
      ),
    );
    // Sem desfazer em 6s, apaga de vez (arquivo + marca).
    Future.delayed(const Duration(seconds: 7), () async {
      for (final (_, trash) in moved) {
        try {
          await File(trash).delete();
        } catch (_) {}
      }
      await HomebrewService.deleteDownload(widget.romFolder, g);
    });
    _refresh();
  }

  String _sizeLabel(HomebrewGame g) {
    if (g.sizeBytes <= 0) return '';
    final kb = g.sizeBytes / 1024;
    return kb < 1024 ? ' • ${kb.round()} KB' : ' • ${(kb / 1024).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Jogos homebrew grátis')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Catálogo do projeto',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Jogos do catalogo.json publicado nos Releases do '
            'OpenRetroPlay, baixados do ZIP da release direto para '
            'a sua biblioteca.',
            style: TextStyle(height: 1.4, color: Colors.white70),
          ),
          const SizedBox(height: 12),
          ..._externalSection(),
          const SizedBox(height: 20),
          const Text(
            'Homebrew curado',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Jogos feitos por fãs e autores independentes, grátis e '
            'com permissão de distribuição. O download vem direto '
            'da fonte do autor, sem cadastro.',
            style: TextStyle(height: 1.4, color: Colors.white70),
          ),
          const SizedBox(height: 16),
          for (final g in homebrewCatalog) _card(g),
        ],
      ),
    );
  }

  List<Widget> _externalSection() {
    if (_externalLoading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Row(children: [
            SizedBox(
                width: 20, height: 20, child: CircularProgressIndicator()),
            SizedBox(width: 12),
            Expanded(child: Text('Procurando o catalogo.json nos Releases…')),
          ]),
        ),
      ];
    }
    final ext = _external;
    if (ext == null) {
      return [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_externalError ?? 'Catálogo não encontrado.',
                      style: const TextStyle(height: 1.4)),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _loadExternal,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Procurar de novo'),
                  ),
                ]),
          ),
        ),
      ];
    }
    if (ext.games.isEmpty) {
      return [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'O catalogo.json foi encontrado, mas nenhum jogo dele '
              'pôde entrar (confira nome, console válido e autor '
              'de cada jogo).',
              style: const TextStyle(height: 1.4),
            ),
          ),
        ),
      ];
    }
    return [
      if (ext.skipped > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            '${ext.skipped} jogo(s) do catalogo.json foram ignorados '
            'por faltar nome, console válido ou autor.',
            style: const TextStyle(color: Colors.white60),
          ),
        ),
      for (final g in ext.games) _card(g),
    ];
  }

  Widget _card(HomebrewGame g) {
    final sys = systemById(g.system);
    final downloaded = _downloaded[g.id] == true;
    final busy = _busy.containsKey(g.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(
              backgroundColor: Color(sys?.color ?? 0xFF555555),
              child: Text((sys?.name ?? '?').substring(0, 1),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(g.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                Text('${sys?.name ?? g.system} • por ${g.author}${_sizeLabel(g)}',
                    style: const TextStyle(color: Colors.white60)),
              ]),
            ),
          ]),
          if (g.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(g.description, style: const TextStyle(height: 1.35)),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            if (g.pageUrl.isNotEmpty)
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(g.pageUrl),
                    mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Página do autor'),
              ),
            if (g.license.isNotEmpty && g.licenseUrl.isNotEmpty)
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(g.licenseUrl),
                    mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.verified, size: 16),
                label: Text('Licença: ${g.license}'),
              )
            else if (g.license.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('Licença: ${g.license}',
                    style: const TextStyle(color: Colors.white60)),
              ),
          ]),
          const SizedBox(height: 8),
          if (busy)
            LinearProgressIndicator(value: _busy[g.id])
          else if (downloaded)
            Row(children: [
              const Icon(Icons.check_circle, color: Color(0xFF35E0C2)),
              const SizedBox(width: 8),
              const Expanded(child: Text('Na sua biblioteca')),
              OutlinedButton.icon(
                onPressed: () => _delete(g),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Apagar'),
              ),
            ])
          else
            FilledButton.icon(
              onPressed: () => _download(g),
              icon: const Icon(Icons.download),
              label: const Text('Baixar grátis'),
            ),
        ]),
      ),
    );
  }
}