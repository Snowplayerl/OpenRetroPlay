import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/homebrew_catalog.dart';
import '../data/library_db.dart';
import '../data/systems.dart';
import '../services/homebrew_service.dart';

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

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    for (final g in homebrewCatalog) {
      _downloaded[g.id] = await HomebrewService.isDownloaded(widget.romFolder, g);
    }
    if (mounted) setState(() {});
  }

  void _msg(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 8)));

  Future<void> _download(HomebrewGame g) async {
    setState(() => _busy[g.id] = null);
    try {
      await HomebrewService.download(widget.romFolder, g,
          onProgress: (v) {
        if (mounted) setState(() => _busy[g.id] = v);
      });
      await widget.db.scanFolder(widget.romFolder);
      _msg('"${g.title}" baixado! Ele já está na biblioteca principal.');
    } catch (e) {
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
    await HomebrewService.deleteDownload(widget.romFolder, g);
    _msg('"${g.title}" apagado. Ele sai da biblioteca na próxima varredura.');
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
      body: homebrewCatalog.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'O catálogo ainda está sendo montado, só com jogos '
                  'gratuitos e permissão comprovada dos autores. '
                  'Volte numa próxima atualização do app!',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Jogos feitos por fãs e autores independentes, grátis e '
                  'com permissão de distribuição. O download vem direto '
                  'da fonte do autor, sem cadastro.',
                  style: TextStyle(height: 1.4),
                ),
                const SizedBox(height: 16),
                for (final g in homebrewCatalog) _card(g),
              ],
            ),
    );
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
            TextButton.icon(
              onPressed: () => launchUrl(Uri.parse(g.pageUrl),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Página do autor'),
            ),
            TextButton.icon(
              onPressed: () => launchUrl(Uri.parse(g.licenseUrl),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.verified, size: 16),
              label: Text('Licença: ${g.license}'),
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
