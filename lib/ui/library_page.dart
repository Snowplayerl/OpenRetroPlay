import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:io';
import '../data/game.dart';
import '../data/library_db.dart';
import '../data/systems.dart';
import '../services/launcher.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  LibraryDb? _db;
  List<Game> _games = [];
  String _mode = 'all'; // all | fav | rec
  String? _system;
  String _query = '';

  @override
  void initState() {
    super.initState();
    LibraryDb.open().then((d) { _db = d; _reload(); });
  }

  Future<void> _reload() async {
    final g = await _db!.list(system: _system, query: _query, favs: _mode == 'fav', recent: _mode == 'rec');
    if (mounted) setState(() => _games = g);
  }

  void _msg(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pickFolder() async {
    if (Platform.isAndroid) await Permission.manageExternalStorage.request();
    final dir = await FilePicker.platform.getDirectoryPath();
    if (dir == null) return;
    try {
      final n = await _db!.scanFolder(dir);
      _msg('$n arquivos de jogos reconhecidos.');
    } catch (e) {
      _msg('Erro ao ler a pasta: $e');
    }
    _reload();
  }

  Future<void> _play(Game g) async {
    final err = await Launcher.launch(g);
    if (err != null) { _msg(err); return; }
    await _db!.markPlayed(g.id);
  }

  Widget _chip(String label, bool on, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(label: Text(label), selected: on, onSelected: (_) { f(); _reload(); }),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('FLIPERAMA LIVRE'),
        actions: [IconButton(icon: const Icon(Icons.folder_open), tooltip: 'Adicionar pasta de ROMs', onPressed: _pickFolder)],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(hintText: 'Buscar jogos…', prefixIcon: Icon(Icons.search)),
            onChanged: (v) { _query = v.trim(); _reload(); },
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(8), children: [
            _chip('Todos', _mode == 'all' && _system == null, () { _mode = 'all'; _system = null; }),
            _chip('★ Favoritos', _mode == 'fav', () { _mode = 'fav'; _system = null; }),
            _chip('Recentes', _mode == 'rec', () { _mode = 'rec'; _system = null; }),
            for (final s in systems) _chip(s.name, _system == s.id, () { _mode = 'all'; _system = s.id; }),
          ]),
        ),
        Expanded(child: _games.isEmpty ? _empty() : _grid()),
      ]),
    );
  }

  Widget _empty() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Nenhum jogo por aqui.'),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _pickFolder, icon: const Icon(Icons.folder_open), label: const Text('Escolher pasta de ROMs')),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: Launcher.openRetroarchDownload, icon: const Icon(Icons.download), label: const Text('Baixar RetroArch')),
        ]),
      );

  Widget _grid() => GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 170, childAspectRatio: 0.72, crossAxisSpacing: 14, mainAxisSpacing: 14),
        itemCount: _games.length,
        itemBuilder: (_, i) => _card(_games[i]),
      );

  Widget _card(Game g) {
    final s = systems.firstWhere((x) => x.id == g.system);
    final initials = g.title.split(' ').where((w) => w.isNotEmpty).take(3).map((w) => w[0].toUpperCase()).join();
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _play(g),
      onLongPress: () async { await _db!.setFavorite(g.id, !g.favorite); _reload(); },
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(s.color), const Color(0xFF0D0B16)]),
        ),
        child: Stack(children: [
          Center(child: Text(initials, style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, color: Colors.white54))),
          Positioned(top: 8, left: 8, child: Text(s.name, style: const TextStyle(fontSize: 11))),
          if (g.favorite) const Positioned(top: 6, right: 8, child: Icon(Icons.star, color: Color(0xFFFFD23F), size: 20)),
          Positioned(left: 8, right: 8, bottom: 8,
              child: Text(g.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }
}