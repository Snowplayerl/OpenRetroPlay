import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../data/game.dart';
import '../data/library_db.dart';
import '../data/systems.dart';
import '../services/cover_service.dart';
import '../services/launcher.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  LibraryDb? _db;
  CoverService? _covers;
  List<Game> _games = [];
  String _mode = 'all'; // all | fav | rec
  String? _system;
  String _query = '';
  bool _fetching = false;

  /// Jogo selecionado no layout estilo console (tela larga).
  /// Toque seleciona; toque no já selecionado joga; toque longo abre opções.
  int? _selectedId;

  @override
  void initState() {
    super.initState();
    LibraryDb.open().then((d) {
      _db = d;
      _covers = CoverService(d);
      _reload();
      _fetchCovers();
    });
  }

  Future<void> _reload() async {
    final g = await _db!.list(system: _system, query: _query, favs: _mode == 'fav', recent: _mode == 'rec');
    if (!mounted) return;
    setState(() {
      _games = g;
      // Mantém a seleção se o jogo continuar na lista; senão, seleciona o primeiro.
      if (g.isEmpty) {
        _selectedId = null;
      } else if (!g.any((x) => x.id == _selectedId)) {
        _selectedId = g.first.id;
      }
    });
  }

  Future<void> _fetchCovers() async {
    if (_fetching) return;
    setState(() => _fetching = true);
    try {
      final report = await _covers!.fetchAll(onProgress: _reload);
      if (mounted && report.tried > 0) _msg(report.text);
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  void _msg(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 8)));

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
    await _reload();
    _fetchCovers();
  }

  Future<void> _play(Game g) async {
    final err = await Launcher.launch(g);
    if (err != null) { _msg(err); return; }
    await _db!.markPlayed(g.id);
  }

  Future<void> _pickCover(Game g) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = r?.files.single.path;
    if (path == null) return;
    await _covers!.setManual(g, path);
    await _reload();
  }

  void _options(Game g) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(g.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: const Text('Opções do jogo'),
          ),
          ListTile(
            leading: Icon(g.favorite ? Icons.star_border : Icons.star),
            title: Text(g.favorite ? 'Remover dos favoritos' : 'Adicionar aos favoritos'),
            onTap: () async { Navigator.pop(ctx); await _db!.setFavorite(g.id, !g.favorite); _reload(); },
          ),
          ListTile(
            leading: const Icon(Icons.image),
            title: const Text('Escolher capa da galeria'),
            onTap: () { Navigator.pop(ctx); _pickCover(g); },
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('Buscar capa de novo'),
            onTap: () async { Navigator.pop(ctx); await _db!.setCover(g.id, null); await _reload(); _fetchCovers(); },
          ),
        ]),
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(label: Text(label), selected: on, onSelected: (_) { f(); _reload(); }),
      );

  /// Fileira de consoles/filtros do topo (usada nos dois layouts).
  Widget _consoleRow() => SizedBox(
        height: 52,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(8), children: [
          _chip('Todos', _mode == 'all' && _system == null, () { _mode = 'all'; _system = null; }),
          _chip('★ Favoritos', _mode == 'fav', () { _mode = 'fav'; _system = null; }),
          _chip('Recentes', _mode == 'rec', () { _mode = 'rec'; _system = null; }),
          for (final s in systems) _chip(s.name, _system == s.id, () { _mode = 'all'; _system = s.id; }),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('FLIPERAMA LIVRE'),
        actions: [IconButton(icon: const Icon(Icons.folder_open), tooltip: 'Adicionar pasta de ROMs', onPressed: _pickFolder)],
      ),
      // Tela larga (horizontal/TV Box): layout estilo console.
      // Em pé: grade atual, sem travar a orientação.
      body: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth > c.maxHeight && c.maxWidth >= 600;
        return wide ? _wideLayout() : _portraitLayout();
      }),
    );
  }

  Widget _portraitLayout() => Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(hintText: 'Buscar jogos…', prefixIcon: Icon(Icons.search)),
            onChanged: (v) { _query = v.trim(); _reload(); },
          ),
        ),
        _consoleRow(),
        if (_fetching) const LinearProgressIndicator(minHeight: 2),
        Expanded(child: _games.isEmpty ? _empty() : _grid()),
      ]);

  Widget _wideLayout() => Column(children: [
        Row(children: [
          Expanded(child: _consoleRow()),
          SizedBox(
            width: 240,
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: TextField(
                decoration: const InputDecoration(hintText: 'Buscar jogos…', prefixIcon: Icon(Icons.search), isDense: true),
                onChanged: (v) { _query = v.trim(); _reload(); },
              ),
            ),
          ),
        ]),
        if (_fetching) const LinearProgressIndicator(minHeight: 2),
        Expanded(child: _games.isEmpty ? _empty() : _coverRow()),
      ]);

  /// Capas grandes lado a lado; a selecionada fica maior e com borda.
  Widget _coverRow() => LayoutBuilder(builder: (context, c) {
        // Reserva espaço para o nome embaixo da capa.
        final coverH = (c.maxHeight - 64).clamp(120.0, 420.0).toDouble();
        final coverW = coverH * 0.72;
        return ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          itemCount: _games.length,
          itemBuilder: (_, i) => _wideCard(_games[i], coverW, coverH),
        );
      });

  Widget _wideCard(Game g, double w, double h) {
    final s = systems.firstWhere((x) => x.id == g.system);
    final selected = g.id == _selectedId;
    return Padding(
      padding: const EdgeInsets.only(right: 18),
      child: SizedBox(
        width: w,
        child: Column(children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              if (selected) {
                _play(g);
              } else {
                setState(() => _selectedId = g.id);
              }
            },
            onLongPress: () => _options(g),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: w,
              height: h,
              transform: Matrix4.identity()..scale(selected ? 1.0 : 0.9),
              transformAlignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: selected ? const Color(0xFF35E0C2) : Colors.transparent,
                  width: 3,
                ),
              ),
              child: Opacity(
                opacity: selected ? 1 : 0.65,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: _coverArt(g, s, showTitle: false),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            g.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: selected ? 17 : 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              color: selected ? Colors.white : Colors.white60,
            ),
          ),
        ]),
      ),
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

  Widget _placeholder(Game g, GameSystem s) {
    final initials = g.title.split(' ').where((w) => w.isNotEmpty).take(3).map((w) => w[0].toUpperCase()).join();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(s.color), const Color(0xFF0D0B16)]),
      ),
      child: Center(child: Text(initials, style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, color: Colors.white54))),
    );
  }

  /// Arte da capa (imagem ou placeholder) com nome do console e estrela.
  Widget _coverArt(Game g, GameSystem s, {required bool showTitle}) => Stack(fit: StackFit.expand, children: [
        if (g.hasCover)
          Image.file(File(g.cover!), fit: BoxFit.cover, errorBuilder: (_, __, ___) => _placeholder(g, s))
        else
          _placeholder(g, s),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xCC000000)], stops: [0.55, 1]),
          ),
        ),
        Positioned(top: 8, left: 8, child: Text(s.name, style: const TextStyle(fontSize: 11, shadows: [Shadow(blurRadius: 4)]))),
        if (g.favorite) const Positioned(top: 6, right: 8, child: Icon(Icons.star, color: Color(0xFFFFD23F), size: 20)),
        if (showTitle)
          Positioned(left: 8, right: 8, bottom: 8,
              child: Text(g.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
      ]);

  Widget _card(Game g) {
    final s = systems.firstWhere((x) => x.id == g.system);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _play(g),
      onLongPress: () => _options(g),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: _coverArt(g, s, showTitle: true),
      ),
    );
  }
}