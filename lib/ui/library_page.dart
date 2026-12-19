import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../data/game.dart';
import '../data/library_db.dart';
import '../data/systems.dart';
import '../services/cover_service.dart';
import '../services/launcher.dart';
import '../services/retroarch_service.dart';
import '../services/rom_folder.dart';
import '../services/app_settings.dart';
import '../services/device_service.dart';
import '../services/diagnostics_service.dart';
import 'cores_page.dart';
import 'gamepad_keyboard.dart';
import 'homebrew_page.dart';
import 'settings_page.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  LibraryDb? _db;
  CoverService? _covers;
  List<Game> _games = [];
  String _mode = 'all'; // all | fav | rec
  String? _system;
  String _query = '';
  bool _fetching = false;
  RomFolder? _romFolder;
  bool? _retroarchInstalled;
  bool _online = true;
  bool _permissionDenied = false;
  List<(int, String)> _collections = [];
  List<GameSystem> _folderSystems = [];
  int? _collectionId;
  bool? _gamepadConnected;
  String? _retroarchOutdated;
  Timer? _gamepadTimer;

  /// Recentes para a fileira "Continuar jogando".
  List<Game> _recents = [];

  /// TV Box liga o modo console sozinho na primeira abertura;
  /// desliga nas configurações, sem religar sozinho.
  bool _tvAutoDone = false;

  /// Jogo aberto no RetroArch e quando (tempo jogado estimado).
  Game? _playingGame;
  DateTime? _playingSince;

  /// Jogo selecionado no layout estilo console (tela larga).
  /// Toque seleciona; toque no já selecionado joga; toque longo abre opções.
  int? _selectedId;

  // Etapa (b): foco = seleção. Nós de foco dos jogos e dos filtros/consoles.
  final _gameFocus = <int, FocusNode>{};
  final _chipFocus = <FocusNode>[];
  final _coverScroll = ScrollController();
  final _chipScroll = ScrollController();
  int? _focusedChip;
  bool _isWide = false;

  /// Navegação por controle: quem manda é este estado, NÃO o foco
  /// real do Flutter. Antes a navegação dependia de
  /// FocusNode.hasFocus e travava ao subir para os consoles (o
  /// foco se perdia entre as fileiras e descer não voltava).
  /// true = seleção nos consoles; false = seleção nos jogos.
  bool _consoleRow = false;
  bool _searchRow = false;
  bool? _lastWide;
  int _gridCols = 2;
  final _searchFocus = FocusNode(debugLabel: 'search');
  final _searchController = TextEditingController();
  late final AnimationController _coverZoom;
  DateTime? _lastRepeat;
  bool _initialFocusDone = false;
  double _coverExtent = 0;

  FocusNode _focusForGame(int id) =>
      _gameFocus.putIfAbsent(id, () => FocusNode(debugLabel: 'game-$id'));

  FocusNode _focusForChip(int i) {
    while (_chipFocus.length <= i) {
      _chipFocus.add(FocusNode(debugLabel: 'chip-${_chipFocus.length}'));
    }
    return _chipFocus[i];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    appSettings.removeListener(_onSettingsChanged);
    for (final n in _gameFocus.values) {
      n.dispose();
    }
    for (final n in _chipFocus) {
      n.dispose();
    }
    _coverScroll.dispose();
    _chipScroll.dispose();
    _searchFocus.dispose();
    _searchController.dispose();
    _coverZoom.dispose();
    DeviceService.stopAmbient();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _gamepadTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appSettings.addListener(_onSettingsChanged);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    _coverZoom = AnimationController(
        vsync: this, duration: const Duration(seconds: 5))
      ..repeat(reverse: true);
    _syncAmbient();
    _checkOnline();
    _checkPermission();
    _detectTv();
    _checkRetroArch();
    _gamepadTimer = Timer.periodic(
        const Duration(seconds: 3), (_) => _checkGamepad());
    LibraryDb.open().then((d) async {
      _db = d;
      _covers = CoverService(d);
      await _reload();
      await _initRomFolder();
      _fetchCovers();
      await _maybeWelcome();
      _maybeResume();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Voltou das configurações/instalador/RetroArch: confere de novo.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      DeviceService.stopAmbient();
    }
    if (state == AppLifecycleState.resumed) {
      _syncAmbient();
      // Soma o tempo jogado (estimativa: abrir até voltar).
      if (_playingGame != null && _playingSince != null && _db != null) {
        final secs = DateTime.now().difference(_playingSince!).inSeconds;
        if (secs >= 20 && secs <= 12 * 3600) {
          _db!.addPlaySeconds(_playingGame!.id, secs);
        }
        _playingGame = null;
        _playingSince = null;
      }
      _checkRetroArch();
      _checkOnline();
      _checkPermission();
      _applyImmersive();
    }
  }

  Future<void> _checkOnline() async {
    final on = await DeviceService.isOnline();
    if (mounted) setState(() => _online = on);
  }

  Future<void> _checkPermission() async {
    if (!Platform.isAndroid) return;
    final status = await Permission.manageExternalStorage.status;
    if (mounted) setState(() => _permissionDenied = !status.isGranted);
  }

  Future<void> _checkRetroArch() async {
    final pkg = await RetroArchService.installedPackage();
    if (mounted) setState(() => _retroarchInstalled = pkg != null);
    if (pkg == null) return;
    final installed = await RetroArchService.installedVersion();
    if (installed == null) return;
    final latest = await RetroArchService.latestStableVersion();
    if (!mounted) return;
    setState(() => _retroarchOutdated =
        RetroArchService.isOlder(installed, latest)
            ? 'RetroArch desatualizado: v$installed instalada, '
                'v$latest é a estável oficial.'
            : null);
  }

  /// Controle desconectado: avisa e devolve o foco pro toque
  /// (sai das fileiras de console/busca, sem prender a tela).
  Future<void> _checkGamepad() async {
    final now = await DeviceService.hasGamepad();
    if (!mounted || now == null) return;
    final was = _gamepadConnected;
    _gamepadConnected = now;
    if (was == true && !now) {
      setState(() { _consoleRow = false; _searchRow = false; });
      FocusManager.instance.primaryFocus?.unfocus();
      _msg('Controle desconectado. Toque na tela para continuar; '
          'ao reconectar, a navegação por controle volta.');
    }
  }

  /// Boas-vindas curtas em 3 passos, só na primeira abertura.
  Future<void> _maybeWelcome() async {
    if (appSettings.welcomeDone || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Bem-vindo ao OpenRetroPlay'),
        content: const Text(
          '3 passos rápidos:\n\n'
          '1. Permissão: permita o acesso aos arquivos para o app '
          'ler seus jogos.\n'
          '2. Pasta: coloque os jogos em OpenRetroPlay/ROMs, na '
          'subpasta de cada console.\n'
          '3. RetroArch: instale o RetroArch pelo botão do app; '
          'é ele quem roda os jogos.',
          style: TextStyle(height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () { Navigator.pop(ctx); _createDefaultFolder(); },
            child: const Text('Permissão e pasta'),
          ),
          TextButton(
            onPressed: () { Navigator.pop(ctx); _installRetroArch(); },
            child: const Text('Instalar RetroArch'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Começar'),
          ),
        ],
      ),
    );
    appSettings.welcomeDone = true;
    appSettings.save();
  }

  /// Pop-up ao abrir: continuar de onde parou ou começar do
  /// início (guardando o ponto). Navegável por controle/toque.
  Future<void> _maybeResume() async {
    final r = appSettings.resumePoint;
    if (!appSettings.welcomeDone || r == null || !mounted) return;
    final sel = r['selectedId'];
    if (sel == null && (r['mode'] == null || r['mode'] == 'all') && r['system'] == null) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Continuar de onde parou?'),
        content: const Text('Você estava navegando na biblioteca. '
            'Quer voltar ao mesmo console/jogo ou começar do início?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'start'),
            child: const Text('Guardar e começar do início'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, 'resume'),
            child: const Text('Continuar de onde parei'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'resume') {
      _mode = r['mode'] as String? ?? 'all';
      _system = r['system'] as String?;
      _collectionId = r['collectionId'] as int?;
      _query = r['query'] as String? ?? '';
      _searchController.text = _query;
      await _reload();
      if (sel is int && _games.any((g) => g.id == sel)) {
        setState(() => _selectedId = sel);
        _scrollGameTo(_games.indexWhere((g) => g.id == sel));
        _syncFocus();
      }
    } else if (choice == 'start') {
      // Guarda o ponto (não apaga) e começa do início.
      _mode = 'all'; _system = null; _collectionId = null; _query = '';
      _searchController.clear();
      await _reload();
    }
  }

  /// Renomear na biblioteca, sem renomear o arquivo.
  Future<void> _renameGame(Game g) async {
    final ctrl = TextEditingController(text: g.displayTitle);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renomear na biblioteca'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
              labelText: 'Nome do jogo',
              helperText: 'Só muda no app; o arquivo continua igual. '
                  'Apague tudo para voltar ao nome original.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (name == null || _db == null) return;
    await _db!.setCustomTitle(g.id, name);
    _reload();
  }

  /// Coleções personalizadas do jogo (além de favoritos).
  Future<void> _editCollections(Game g) async {
    if (_db == null) return;
    var cols = await _db!.collections();
    var inside = await _db!.collectionIdsOf(g.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Coleções de ${g.displayTitle}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (cols.isEmpty)
                const Text('Nenhuma coleção ainda. Crie a primeira abaixo.'),
              for (final (id, name) in cols)
                CheckboxListTile(
                  title: Text(name),
                  value: inside.contains(id),
                  onChanged: (v) async {
                    await _db!.setInCollection(g.id, id, v == true);
                    inside = await _db!.collectionIdsOf(g.id);
                    setLocal(() {});
                  },
                ),
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Nova coleção'),
                onPressed: () async {
                  final ctrl = TextEditingController();
                  final name = await showDialog<String>(
                    context: ctx,
                    builder: (c2) => AlertDialog(
                      title: const Text('Nova coleção'),
                      content: TextField(controller: ctrl, autofocus: true,
                          decoration: const InputDecoration(labelText: 'Nome')),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c2), child: const Text('Cancelar')),
                        FilledButton(onPressed: () => Navigator.pop(c2, ctrl.text), child: const Text('Criar')),
                      ],
                    ),
                  );
                  if (name == null || name.trim().isEmpty) return;
                  final id = await _db!.createCollection(name);
                  if (id > 0) await _db!.setInCollection(g.id, id, true);
                  cols = await _db!.collections();
                  inside = await _db!.collectionIdsOf(g.id);
                  setLocal(() {});
                },
              ),
            ]),
          ),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Pronto')),
          ],
        ),
      ),
    );
    _reload();
  }

  Future<void> _detectTv() async {
    final tv = await RetroArchService.isTv();
    if (!mounted) return;
    // TV Box: entra no modo console sozinho uma vez. Depois quem
    // manda é o botão de sair/entrar (e o B/Esc), sem religar.
    if (tv && !_tvAutoDone && !appSettings.consoleMode) {
      _tvAutoDone = true;
      _setConsoleMode(true);
      return;
    }
    _applyImmersive();
  }

  bool get _consoleMode => appSettings.consoleMode;

  /// Entra/sai do modo console: tela cheia deitado, layout estilo
  /// console. Fora dele, orientação livre e barras normais.
  void _setConsoleMode(bool on) {
    appSettings.consoleMode = on;
    appSettings.save(); // avisa a tela (listener) e guarda a escolha
    _applyImmersive();
    if (mounted) setState(() {});
  }

  void _syncAmbient() {
    if (appSettings.ambientMusic && _playingGame == null) {
      DeviceService.startAmbient();
    } else {
      DeviceService.stopAmbient();
    }
  }

  void _onSettingsChanged() {
    _syncAmbient();
    _applyImmersive();
    if (mounted) setState(() {});
    if (_db != null) _reload();
  }

  /// Modo console: tela cheia sem barras e deitado. Fora dele,
  /// nada travado.
  void _applyImmersive() {
    RetroArchService.setImmersive(_consoleMode);
    DeviceService.setKeepScreenOn(_consoleMode && appSettings.screenLockConsole);
    SystemChrome.setPreferredOrientations(_consoleMode
        ? const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]
        : DeviceOrientation.values);
  }

  void _openSettings() {
    if (_db == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          db: _db!,
          romFolder: _romFolder?.path ?? RomFolder.defaultPath,
          onPickFolder: () { Navigator.pop(context); _pickFolder(); },
          onOpenCoresGuide: () { Navigator.pop(context); _openCoresGuide(); },
        ),
      ),
    ).then((_) => _reload());
  }

  void _openHomebrew() {
    if (_db == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => HomebrewPage(
          db: _db!,
          romFolder: _romFolder?.path ?? RomFolder.defaultPath,
        ),
      ),
    ).then((_) { _reload(); _fetchCovers(); });
  }

  Future<void> _openGamepadSearch() async {
    final text = await showGamepadKeyboard(context, _query);
    if (text == null) return;
    _query = text;
    _reload();
  }

  void _cycleLayout() {
    const order = ['large', 'compact', 'list'];
    final i = order.indexOf(appSettings.layout);
    appSettings.layout = order[(i + 1) % order.length];
    appSettings.save();
    _msg(switch (appSettings.layout) {
      'compact' => 'Layout: grade compacta',
      'list' => 'Layout: lista',
      _ => 'Layout: capas grandes',
    });
  }

  /// Surpreenda-me: sorteia um jogo da biblioteca local, destaca
  /// ele e oferece jogar (ou sortear outro).
  Future<void> _randomGame() async {
    if (_db == null) return;
    final all = await _db!.all();
    if (!mounted) return;
    if (all.isEmpty) {
      _msg('Nenhum jogo na biblioteca ainda.');
      return;
    }
    final g = all[math.Random().nextInt(all.length)];
    _mode = 'all';
    _system = null;
    _query = '';
    _searchController.clear();
    await _reload();
    if (!mounted) return;
    final index = _games.indexWhere((x) => x.id == g.id);
    setState(() {
      _selectedId = g.id;
      _consoleRow = false;
      _searchRow = false;
    });
    if (index >= 0) _scrollGameTo(index);
    _syncFocus();
    final sys = systemForGame(g.system, g.path);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('🎲 Surpreenda-me'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 150,
            height: 208,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _coverArt(g, sys, showTitle: true),
            ),
          ),
          const SizedBox(height: 12),
          Text(g.displayTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text(sys.name, style: const TextStyle(color: Colors.white60)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Fechar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'again'),
              child: const Text('Sortear outro')),
          FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, 'play'),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Jogar')),
        ],
      ),
    );
    if (action == 'play') _play(g);
    if (action == 'again') _randomGame();
  }

  void _openSortMenu() {
    const options = <(String, String)>[
      ('name', 'Nome (A–Z)'),
      ('system', 'Console'),
      ('recent', 'Jogados recentemente'),
      ('playtime', 'Mais jogados'),
    ];
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('Ordenar jogos')),
          for (final (value, label) in options)
            ListTile(
              leading: Icon(appSettings.sort == value
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              title: Text(label),
              onTap: () {
                appSettings.sort = value;
                appSettings.save();
                Navigator.pop(ctx);
              },
            ),
        ]),
      ),
    );
  }

  void _openCoresGuide() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CoresPage(
          retroarchInstalled: _retroarchInstalled,
          onInstall: () {
            Navigator.pop(context);
            _installRetroArch();
          },
        ),
      ),
    );
  }

  /// Instala o RetroArch direto pelo app: permissão de instalar,
  /// download do APK oficial com progresso e instalador do Android.
  Future<void> _installRetroArch({bool force = false}) async {
    if (_retroarchInstalled == true && !force) {
      _msg('O RetroArch já está instalado.');
      return;
    }
    if (!await RetroArchService.canInstall()) {
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Permitir instalação'),
          content: const Text(
            'O OpenRetroPlay vai baixar o RetroArch do site oficial '
            '(retroarch.com) e abrir o instalador do Android.\n\n'
            'Para isso, o Android pede uma permissão: na próxima '
            'tela, ative "Permitir desta fonte" para o OpenRetroPlay '
            'e volte aqui. Depois toque em Instalar de novo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Abrir configurações'),
            ),
          ],
        ),
      );
      if (go == true) await RetroArchService.openInstallPermissionSettings();
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _RetroArchInstallDialog(),
    );
    appSettings.logInstall(force ? 'RetroArch atualizado pelo app' : 'RetroArch instalado pelo app');
    _checkRetroArch();
  }

  Widget _offlineBanner() {
    if (_online) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1B2A3A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF4EA8DE)),
      ),
      child: Row(children: [
        const Icon(Icons.cloud_off, color: Color(0xFF4EA8DE)),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'Sem internet: jogar, favoritos e a biblioteca local '
            'funcionam normal. Capas novas, homebrew, catálogo e '
            'atualização precisam de internet.',
            style: TextStyle(fontSize: 14),
          ),
        ),
        TextButton(onPressed: _checkOnline, child: const Text('Tentar de novo')),
      ]),
    );
  }

  Widget _permissionBanner() {
    if (!_permissionDenied) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF3A2A12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF5A623)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.folder_off, color: Color(0xFFF5A623)),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Permissão de arquivos negada',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        const Text(
          'Sem acesso aos arquivos, o app não lê a pasta de ROMs nem '
          'salva downloads. Toque em "Tentar de novo" e permita o '
          'acesso a todos os arquivos para o OpenRetroPlay.',
          style: TextStyle(fontSize: 14),
        ),
        const SizedBox(height: 8),
        Row(children: [
          FilledButton.icon(
            onPressed: () async {
              await _createDefaultFolder();
              _checkPermission();
            },
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Tentar de novo'),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () async {
              await openAppSettings();
              _checkPermission();
            },
            child: const Text('Abrir configurações'),
          ),
        ]),
      ]),
    );
  }

  /// Aviso claro quando o RetroArch falta, com botão de instalar.
  Widget _retroarchBanner() {
    if (_retroarchInstalled != false) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF3A2A12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF5A623)),
      ),
      child: Row(children: [
        const Icon(Icons.warning_amber, color: Color(0xFFF5A623)),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'O RetroArch não está instalado. Ele é quem roda os jogos.',
            style: TextStyle(fontSize: 14),
          ),
        ),
        TextButton(onPressed: _openCoresGuide, child: const Text('Guia')),
        FilledButton.icon(
          onPressed: _installRetroArch,
          icon: const Icon(Icons.download, size: 18),
          label: const Text('Instalar'),
        ),
      ]),
    );
  }

  Widget _retroarchOutdatedBanner() {
    if (_retroarchOutdated == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1B2A3A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF4EA8DE)),
      ),
      child: Row(children: [
        const Icon(Icons.system_update, color: Color(0xFF4EA8DE)),
        const SizedBox(width: 10),
        Expanded(child: Text(_retroarchOutdated!, style: const TextStyle(fontSize: 14))),
        FilledButton(
          onPressed: () => _installRetroArch(force: true),
          child: const Text('Atualizar'),
        ),
      ]),
    );
  }

  Future<void> _reload() async {
    final g = await _db!.list(system: _system, query: _query, favs: _mode == 'fav', recent: _mode == 'rec', noCover: _mode == 'nocover', collectionId: _mode == 'col' ? _collectionId : null);
    _collections = await _db!.collections();
    _folderSystems = await _db!.folderSystems();
    switch (appSettings.sort) {
      case 'system':
        g.sort((a, b) {
          final c = a.system.compareTo(b.system);
          return c != 0 ? c : a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase());
        });
      case 'recent':
        g.sort((a, b) => (b.lastPlayed ?? 0).compareTo(a.lastPlayed ?? 0));
      case 'playtime':
        g.sort((a, b) => b.playSeconds.compareTo(a.playSeconds));
    }
    final recents = await _db!.list(recent: true);
    if (!mounted) return;
    setState(() {
      _games = g;
      _recents = recents.take(12).toList();
      // Mantém a seleção se o jogo continuar na lista; senão, seleciona o primeiro.
      if (g.isEmpty) {
        _selectedId = null;
      } else if (!g.any((x) => x.id == _selectedId)) {
        _selectedId = g.first.id;
      }
    });
    // Guarda o ponto pra retomar onde parou.
    appSettings.resumePoint = {
      'mode': _mode, 'system': _system, 'collectionId': _collectionId,
      'query': _query, 'selectedId': _selectedId,
    };
    appSettings.save();
    // Foco inicial visível na tela larga: primeiro jogo já destacado.
    if (_isWide && !_initialFocusDone && _games.isNotEmpty) {
      _initialFocusDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusForGame(_games.first.id).requestFocus();
      });
    }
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

  /// Primeira abertura: cria OpenRetroPlay/ROMs com subpasta por
  /// console (com explicação e permissão). Depois: varre a pasta
  /// salva para pegar jogos novos. Nunca apaga/move ROMs.
  Future<void> _initRomFolder() async {
    final saved = await RomFolder.load();
    if (saved != null) {
      _romFolder = saved;
      await _scanRomFolder(silent: true);
      return;
    }
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Sua pasta de jogos'),
        content: const Text(
          'O OpenRetroPlay vai criar a pasta OpenRetroPlay/ROMs na '
          'memória do aparelho, com uma subpasta para cada console. '
          'É só colocar seus jogos lá dentro.\n\n'
          'Para isso, o Android vai pedir permissão de acesso aos '
          'arquivos na próxima tela. É só permitir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'later'),
            child: const Text('Agora não'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'manual'),
            child: const Text('Escolher outra pasta'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'create'),
            child: const Text('Criar a pasta'),
          ),
        ],
      ),
    );
    if (choice == 'create') {
      await _createDefaultFolder();
    } else if (choice == 'manual') {
      await _pickFolder();
      if (_romFolder == null) {
        _romFolder = const RomFolder(RomFolder.defaultPath, setupDone: true);
        await _romFolder!.save();
      }
    } else {
      // Não fica perguntando toda vez; dá para criar depois pelo
      // botão de atualizar a biblioteca.
      _romFolder = const RomFolder(RomFolder.defaultPath, setupDone: true);
      await _romFolder!.save();
    }
  }

  /// Pede a permissão de arquivos e cria a pasta padrão.
  Future<void> _createDefaultFolder() async {
    if (Platform.isAndroid) {
      final status = await Permission.manageExternalStorage.request();
      if (!status.isGranted) {
        if (!mounted) return;
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Permissão necessária'),
            content: const Text(
              'Sem a permissão de acesso aos arquivos, o app não '
              'consegue criar a pasta OpenRetroPlay/ROMs nem ler os '
              'jogos dela.\n\n'
              'Toque em "Abrir configurações", permita o acesso a '
              'todos os arquivos para o OpenRetroPlay e volte aqui.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Abrir configurações'),
              ),
            ],
          ),
        );
        if (go == true) await openAppSettings();
        _romFolder = const RomFolder(RomFolder.defaultPath, setupDone: true);
        await _romFolder!.save();
        return;
      }
    }
    _romFolder = const RomFolder(RomFolder.defaultPath, setupDone: true);
    try {
      await _romFolder!.ensureConsoleFolders();
      await _romFolder!.save();
      _msg('Pasta criada: OpenRetroPlay/ROMs (uma subpasta por console).');
    } catch (e) {
      _msg('Não consegui criar a pasta: $e');
      return;
    }
    await _scanRomFolder();
  }

  /// Varre a pasta salva (padrão de scan/downloads).
  Future<void> _scanRomFolder({bool silent = false}) async {
    final folder = _romFolder;
    if (folder == null) return;
    if (!await Directory(folder.path).exists()) {
      if (folder.path == RomFolder.defaultPath && !silent) {
        await _createDefaultFolder();
      }
      return;
    }
    try {
      final n = await _db!.scanFolder(folder.path);
      if (!silent) _msg('$n arquivos de jogos reconhecidos em ${folder.path}.');
    } catch (e) {
      ErrorLog.record('Ler pasta de ROMs', e);
      if (!silent) _msg('Erro ao ler a pasta: $e');
    }
    await _reload();
  }

  Future<void> _pickFolder() async {
    if (Platform.isAndroid) await Permission.manageExternalStorage.request();
    final dir = await FilePicker.platform.getDirectoryPath();
    if (dir == null) return;
    _romFolder = RomFolder(dir, setupDone: true);
    await _romFolder!.save();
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
    // ROM corrompida/incompleta: avisa em vez de tela preta.
    final problem = await validateRom(g);
    if (problem != null) {
      ErrorLog.record('Jogar ${g.title}', problem);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Arquivo do jogo com problema'),
          content: Text(problem, style: const TextStyle(height: 1.4)),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Entendi')),
          ],
        ),
      );
      return;
    }
    // Núcleo do console: o Android não deixa o app detectar se o
    // núcleo está instalado dentro do RetroArch (pasta privada).
    // Então, na primeira vez de cada console, avisa o nome exato
    // do núcleo pra baixar e guarda a confirmação.
    final sys = systemForGame(g.system, g.path);
    if (sys.core.isEmpty) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Não sei como rodar este jogo'),
          content: Text(
            'Este jogo está na pasta "${sys.name}" e a extensão do '
            'arquivo não diz de qual console ele é, então não sei '
            'qual núcleo do RetroArch usar.\n\n'
            'Para jogar, coloque o arquivo numa pasta de console '
            'conhecido (ex.: SNES, Game Boy Advance) ou renomeie '
            'a pasta para o nome do console e atualize a biblioteca.',
            style: const TextStyle(height: 1.4),
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Entendi')),
          ],
        ),
      );
      return;
    }
    if (!appSettings.confirmedCores.contains(sys.id)) {
      if (!mounted) return;
      final go = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Núcleo de ${sys.name}'),
          content: Text(
            'Para rodar jogos de ${sys.name}, o RetroArch precisa '
            'do núcleo "${sys.core}" '
            '(${sys.core}_libretro_android.so).\n\n'
            'Se ainda não baixou: abra o RetroArch > Load Core '
            '(Carregar núcleo) > Download a Core (Baixar um núcleo) '
            '> procure por "${sys.core}".\n\n'
            'O app não consegue detectar se o núcleo já está '
            'instalado (o Android bloqueia), por isso este aviso '
            'aparece uma vez por console.',
            style: const TextStyle(height: 1.4),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Agora não')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, 'guide'),
                child: const Text('Guia de núcleos')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, 'play'),
                child: const Text('Já baixei, jogar')),
          ],
        ),
      );
      if (go == 'guide') {
        _openCoresGuide();
        return;
      }
      if (go != 'play') return;
      appSettings.confirmedCores.add(sys.id);
      appSettings.save();
    }
    if (_retroarchInstalled == false) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Falta o RetroArch'),
          content: const Text(
            'Os jogos rodam no RetroArch, que ainda não está '
            'instalado. Quer instalar agora pelo app?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Agora não'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Instalar'),
            ),
          ],
        ),
      );
      if (go == true) _installRetroArch();
      return;
    }
    appSettings.confirm();
    DeviceService.stopAmbient();
    final err = await Launcher.launch(g);
    if (err != null) { _msg(err); return; }
    _playingGame = g;
    _playingSince = DateTime.now();
    await _db!.markPlayed(g.id);
    _reload();
  }

  Future<void> _pickCover(Game g) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = r?.files.single.path;
    if (path == null) return;
    await _covers!.setManual(g, path);
    await _reload();
  }

  /// Apelido de capa: nome oficial para buscar a thumbnail no
  /// Libretro quando o arquivo local tem outro nome (tradução
  /// pt-BR etc.), sem renomear o arquivo nem o jogo.
  Future<void> _editCoverName(Game g) async {
    final controller = TextEditingController(text: g.coverName ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nome para buscar a capa'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            'Nome oficial do jogo no banco de capas do Libretro, '
            'ex.: "Pokemon - Emerald Version (USA, Europe)". '
            'O arquivo e o nome na biblioteca continuam como estão. '
            'Deixe vazio para voltar a usar o nome do arquivo.',
            style: TextStyle(height: 1.35),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Nome oficial do jogo',
              border: OutlineInputBorder(),
            ),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Salvar e buscar capa')),
        ],
      ),
    );
    if (name == null || _db == null) return;
    await _db!.setCoverName(g.id, name.isEmpty ? null : name);
    await _reload();
    _fetchCovers();
  }

  Future<void> _pickCoverFromGame(Game target) async {
    final all = await _db!.all();
    final withCover = all.where((g) => g.hasCover && g.id != target.id).toList();
    if (!mounted) return;
    if (withCover.isEmpty) {
      _msg('Nenhum outro jogo com capa ainda.');
      return;
    }
    final source = await showDialog<Game>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Usar capa de qual jogo?'),
        content: SizedBox(
          width: 420,
          height: 420,
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 110, childAspectRatio: 0.72,
                crossAxisSpacing: 10, mainAxisSpacing: 10),
            itemCount: withCover.length,
            itemBuilder: (_, i) {
              final g = withCover[i];
              final sys = systemForGame(g.system, g.path);
              return InkWell(
                onTap: () => Navigator.pop(ctx, g),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _coverArt(g, sys, showTitle: true),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        ],
      ),
    );
    if (source == null) return;
    await _covers!.useCoverFrom(target, source);
    _msg('Capa de "${source.displayTitle}" aplicada em "${target.displayTitle}".');
    _reload();
  }

  void _options(Game g) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent &&
              (e.logicalKey == LogicalKeyboardKey.gameButtonB ||
                  e.logicalKey == LogicalKeyboardKey.escape ||
                  e.logicalKey == LogicalKeyboardKey.goBack)) {
            Navigator.pop(ctx);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(g.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: const Text('Opções do jogo'),
          ),
          ListTile(
            leading: Icon(g.favorite ? Icons.star_border : Icons.star),
            title: Text(g.favorite ? 'Remover dos favoritos' : 'Adicionar aos favoritos'),
            onTap: () async { Navigator.pop(ctx); await _db!.setFavorite(g.id, !g.favorite); _reload(); },
          ),
          ListTile(
            leading: const Icon(Icons.drive_file_rename_outline),
            title: const Text('Renomear na biblioteca'),
            subtitle: const Text('Não renomeia o arquivo'),
            onTap: () { Navigator.pop(ctx); _renameGame(g); },
          ),
          ListTile(
            leading: const Icon(Icons.collections_bookmark),
            title: const Text('Coleções'),
            subtitle: const Text('Suas listas personalizadas'),
            onTap: () { Navigator.pop(ctx); _editCollections(g); },
          ),
          ListTile(
            leading: const Icon(Icons.image),
            title: const Text('Escolher capa da galeria'),
            onTap: () { Navigator.pop(ctx); _pickCover(g); },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Usar capa de outro jogo'),
            subtitle: const Text('Ex.: capa do Emerald numa hack ROM'),
            onTap: () { Navigator.pop(ctx); _pickCoverFromGame(g); },
          ),
          if (g.playSeconds > 0)
            ListTile(
              leading: const Icon(Icons.timer),
              title: Text('Tempo jogado: ${g.playTimeLabel}'),
              subtitle: const Text('Estimativa pelo tempo no RetroArch'),
            ),
          ListTile(
            leading: const Icon(Icons.badge),
            title: const Text('Nome para buscar a capa'),
            subtitle: Text(g.coverName ??
                'Para ROM traduzida: nome oficial do jogo no Libretro'),
            onTap: () { Navigator.pop(ctx); _editCoverName(g); },
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('Buscar capa de novo'),
            onTap: () async { Navigator.pop(ctx); await _db!.setCover(g.id, null); await _reload(); _fetchCovers(); },
          ),
        ]),
        ),
      ),
    );
  }

  // Filtros/consoles da fileira do topo: (rótulo, ativo, ação).
  List<(String, bool, VoidCallback)> get _filters => [
        ('Todos', _mode == 'all' && _system == null, () { _mode = 'all'; _system = null; }),
        ('★ Favoritos', _mode == 'fav', () { _mode = 'fav'; _system = null; }),
        ('Recentes', _mode == 'rec', () { _mode = 'rec'; _system = null; }),
        ('Sem capa', _mode == 'nocover', () { _mode = 'nocover'; _system = null; }),
        for (final (id, name) in _collections)
          ('▦ $name', _mode == 'col' && _collectionId == id,
              () { _mode = 'col'; _collectionId = id; _system = null; }),
        for (final s in systems)
          (s.name, _system == s.id, () { _mode = 'all'; _system = s.id; }),
        // Pastas quaisquer dentro da pasta principal viram
        // consoles próprios, com o nome da pasta.
        for (final s in _folderSystems)
          (s.name, _system == s.id, () { _mode = 'all'; _system = s.id; }),
      ];

  Future<void> _applyFilter(int i) async {
    appSettings.click();
    _filters[i].$3();
    await _reload();
    if (!mounted) return;
    // Comportamento previsível: trocou de console/filtro, seleção
    // vai pro primeiro jogo da lista nova. Catálogo vazio: fica
    // nos consoles, e descer/B volta assim que houver jogo.
    setState(() {
      _focusedChip = i;
      _searchRow = false;
      _consoleRow = _games.isEmpty;
    });
    _syncFocus();
    if (_games.isNotEmpty) _scrollGameTo(0);
  }

  Widget _chip(int i) {
    final (label, on, _) = _filters[i];
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Focus(
        onFocusChange: (has) {
          if (has && (_focusedChip != i || !_consoleRow)) {
            setState(() { _focusedChip = i; _consoleRow = true; _searchRow = false; });
          }
        },
        child: ChoiceChip(
        focusNode: _focusForChip(i),
        side: BorderSide(color: _consoleRow && _focusedChip == i ? const Color(0xFF35E0C2) : Colors.white24, width: _consoleRow && _focusedChip == i ? 2.5 : 1),
        labelStyle: TextStyle(fontSize: 15, fontWeight: (_consoleRow && _focusedChip == i) || on ? FontWeight.w800 : FontWeight.w500),
        label: Text(label),
        selected: on,
        onSelected: (_) => _applyFilter(i),
        ),
      ),
    );
  }

  /// Siglas curtas dos consoles para os círculos do topo.
  static const _shortNames = <String, String>{
    'nes': 'NES', 'snes': 'SNES', 'gb': 'GB', 'gbc': 'GBC',
    'gba': 'GBA', 'nds': 'NDS', 'n64': 'N64', 'md': 'MD',
    'sms': 'SMS', 'ps1': 'PS1', 'psp': 'PSP', 'arcade': 'ARC',
    'gg': 'GG', 'segacd': 'SCD', 'sega32x': '32X', 'saturn': 'SAT',
    'dreamcast': 'DC', 'pce': 'PCE', 'atari2600': '2600',
    'atari7800': '7800', 'lynx': 'LYNX', 'ws': 'WS', 'ngp': 'NGP',
    'vb': 'VB', 'coleco': 'COL', 'vectrex': 'VEC',
  };

  /// Sigla de console de pasta: iniciais das palavras, até 4 letras.
  static String _folderShortName(String name) {
    final words = name.split(RegExp(r'[^A-Za-z0-9]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final w = words.first.toUpperCase();
      return w.length <= 4 ? w : w.substring(0, 4);
    }
    return words.take(4).map((w) => w[0].toUpperCase()).join();
  }

  /// Fileira de círculos coloridos por console (layout largo).
  /// Desenho próprio: círculo na cor do console (systems.dart) com a
  /// sigla dentro; o selecionado fica maior e com anel. Foco do
  /// controle e toque funcionam como nos chips (mesmos nós de foco).
  Widget _consoleCircles() => SizedBox(
        height: 108,
        child: ListView.builder(
          controller: _chipScroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          itemCount: _filters.length,
          itemBuilder: (_, i) => _consoleCircle(i),
        ),
      );

  Widget _consoleCircle(int i) {
    final (label, on, _) = _filters[i];
    // Índices: 4 filtros + coleções; depois, os consoles.
    final sysStart = 4 + _collections.length;
    final allSystems = [...systems, ..._folderSystems];
    final sys = i >= sysStart && i - sysStart < allSystems.length
        ? allSystems[i - sysStart]
        : null;
    final color = sys != null
        ? Color(sys.color)
        : [const Color(0xFF6C5CE7), const Color(0xFFF5A623), const Color(0xFF00B8A9), const Color(0xFF636E72), const Color(0xFF0984E3)][i < 4 ? i : 4];
    final text = sys != null
        ? (_shortNames[sys.id] ?? _folderShortName(sys.name))
        : (i < 4 ? ['TUDO', '★', '◷', '▦'][i] : '▦');
    final focused = _consoleRow && _focusedChip == i;
    final size = focused ? 66.0 : (on ? 60.0 : 50.0);
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        InkWell(
          focusNode: _focusForChip(i),
          // Foco = destaque: passou pela bolinha, já destaca, sem clicar.
          onFocusChange: (has) {
            if (!has) return;
            if (_focusedChip != i || !_consoleRow) {
              appSettings.click();
              setState(() { _focusedChip = i; _consoleRow = true; _searchRow = false; });
            }
            _scrollChipTo(i);
          },
          customBorder: const CircleBorder(),
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: () => _applyFilter(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(Colors.white.withValues(alpha: 0.25), color),
                  color,
                ],
              ),
              border: Border.all(
                color: focused ? Colors.white : (on ? const Color(0xFF35E0C2) : Colors.white24),
                width: focused ? 4 : (on ? 3 : 1),
              ),
              boxShadow: focused || on
                  ? [BoxShadow(color: color.withValues(alpha: 0.8), blurRadius: focused ? 20 : 14)]
                  : null,
            ),
            child: Text(
              text,
              style: TextStyle(
                fontSize: text.length > 3 ? 12 : 14,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                shadows: const [Shadow(blurRadius: 3)],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 64,
          child: Text(
            label.replaceFirst('★ ', ''),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: focused || on ? FontWeight.w800 : FontWeight.w400,
              color: focused || on ? Colors.white : Colors.white54,
            ),
          ),
        ),
      ]),
    );
  }

  /// Fileira de consoles/filtros do topo (layout em pé: chips).
  Widget _consoleChipsRow() => SizedBox(
        height: 60,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          itemCount: _filters.length,
          itemBuilder: (_, i) => _chip(i),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _consoleMode ? null : AppBar(
        title: const Text('OpenRetroPlay', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            icon: const Icon(Icons.sports_esports, size: 28),
            tooltip: 'Jogos homebrew grátis',
            onPressed: _openHomebrew,
          ),
          IconButton(
            icon: const Icon(Icons.casino, size: 28),
            tooltip: 'Surpreenda-me (jogo aleatório)',
            onPressed: _randomGame,
          ),
          IconButton(
            icon: Icon(
                appSettings.layout == 'list'
                    ? Icons.list
                    : appSettings.layout == 'compact'
                        ? Icons.apps
                        : Icons.grid_view,
                size: 28),
            tooltip: 'Layout: capas grandes / compacta / lista',
            onPressed: _cycleLayout,
          ),
          IconButton(
            icon: const Icon(Icons.settings, size: 28),
            tooltip: 'Configurações',
            onPressed: _openSettings,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 28),
            tooltip: 'Mais opções',
            onSelected: (v) async {
              if (v == 'refresh') { await _scanRomFolder(); _fetchCovers(); }
              if (v == 'cores') _openCoresGuide();
              if (v == 'sort') _openSortMenu();
              if (v == 'folder') _pickFolder();
              if (v == 'random') _randomGame();
              if (v == 'layout') _cycleLayout();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'refresh', child: Text('Atualizar biblioteca')),
              PopupMenuItem(value: 'cores', child: Text('Guia de núcleos')),
              PopupMenuItem(value: 'sort', child: Text('Ordenar')),
              PopupMenuItem(value: 'folder', child: Text('Trocar pasta de ROMs')),
              PopupMenuItem(value: 'random', child: Text('Surpreenda-me 🎲')),
              PopupMenuItem(value: 'layout', child: Text('Trocar layout')),
            ],
          ),
        ],
      ),
      // Tela larga (horizontal/TV Box): layout estilo console.
      // Em pé: grade atual, sem travar a orientação.
      body: LayoutBuilder(builder: (context, c) {
        final wide = _consoleMode ||
            (c.maxWidth > c.maxHeight && c.maxWidth >= 600);
        if (_lastWide != null && _lastWide != wide) {
          // Girou a tela: mantém a fileira atual (busca/consoles/
          // jogos) e realinha o foco real com o estado, para
          // descer/subir funcionar logo depois de girar.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (!_searchRow && _searchFocus.hasFocus) {
              _searchFocus.unfocus();
            }
            _syncFocus();
            final sel = _games.indexWhere((g) => g.id == _selectedId);
            if (sel >= 0 && !_consoleRow && !_searchRow) {
              _scrollGameTo(sel);
            }
            if (_consoleRow) _scrollChipTo(_focusedChip ?? 0);
          });
        }
        _lastWide = wide;
        _isWide = wide;
        // Teclas do controle são ouvidas via HardwareKeyboard (sem um
        // Focus cobrindo a tela inteira, que desenhava a borda verde
        // ao redor da tela quando o controle conectava).
        return wide ? _wideLayout() : _portraitLayout();
      }),
    );
  }

  // --- Navegação por controle (estado próprio, sem depender do
  // foco real do Flutter, que se perdia entre as fileiras) ---

  void _scrollChipTo(int i) {
    if (!_chipScroll.hasClients) return;
    final target = (i * 80.0 - 64)
        .clamp(0.0, _chipScroll.position.maxScrollExtent)
        .toDouble();
    _chipScroll.animateTo(target,
        duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  void _scrollGameTo(int index) {
    if (!_coverScroll.hasClients) return;
    // Na grade em pé quem rola é o foco; aqui só fileira/lista.
    if (!_isWide && appSettings.layout != 'list') return;
    final extent = appSettings.layout == 'list' ? 84.0 : _coverExtent;
    if (extent <= 0) return;
    final target = (index * extent - 48)
        .clamp(0.0, _coverScroll.position.maxScrollExtent)
        .toDouble();
    _coverScroll.animateTo(target,
        duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  /// Mantém o foco real do Flutter alinhado com o estado (para o
  /// toque e acessibilidade), mas quem manda é o estado.
  void _syncFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_searchRow) {
        _searchFocus.requestFocus();
      } else if (_consoleRow) {
        _focusForChip(_focusedChip ?? 0).requestFocus();
      } else if (_selectedId != null) {
        _focusForGame(_selectedId!).requestFocus();
      }
    });
  }

  void _goSearch() {
    setState(() {
      _searchRow = true;
      _consoleRow = false;
    });
    _searchFocus.requestFocus();
  }

  void _goConsoles() {
    final active = _filters.indexWhere((f) => f.$2);
    if (_searchFocus.hasFocus) _searchFocus.unfocus();
    setState(() {
      _searchRow = false;
      _consoleRow = true;
      _focusedChip ??= active < 0 ? 0 : active;
    });
    _scrollChipTo(_focusedChip!);
    _syncFocus();
  }

  void _goGames() {
    if (_games.isEmpty) return; // catálogo vazio: fica nos consoles
    final sel = _games.indexWhere((g) => g.id == _selectedId);
    if (_searchFocus.hasFocus) _searchFocus.unfocus();
    setState(() {
      _searchRow = false;
      _consoleRow = false;
      _selectedId = _games[sel < 0 ? 0 : sel].id;
    });
    _scrollGameTo(sel < 0 ? 0 : sel);
    _syncFocus();
  }

  void _moveChip(int delta) {
    final next = ((_focusedChip ?? 0) + delta)
        .clamp(0, _filters.length - 1)
        .toInt();
    if (next == _focusedChip) return;
    appSettings.click();
    setState(() => _focusedChip = next);
    _scrollChipTo(next);
    _syncFocus();
  }

  void _moveGame(int delta) {
    if (_games.isEmpty) return;
    final cur = _games.indexWhere((g) => g.id == _selectedId);
    final next = ((cur < 0 ? 0 : cur) + delta)
        .clamp(0, _games.length - 1)
        .toInt();
    if (next == cur) return;
    appSettings.click();
    setState(() => _selectedId = _games[next].id);
    _scrollGameTo(next);
    _syncFocus();
  }

  bool _onHardwareKey(KeyEvent e) {
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final k = e.logicalKey;
    final isDown = e is KeyDownEvent;
    final isRepeat = e is KeyRepeatEvent;
    if (!isDown && !isRepeat) return false;
    final isArrow = k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.arrowRight ||
        k == LogicalKeyboardKey.arrowUp ||
        k == LogicalKeyboardKey.arrowDown;
    final isBack = k == LogicalKeyboardKey.gameButtonB ||
        k == LogicalKeyboardKey.escape ||
        k == LogicalKeyboardKey.goBack;

    // Na barra de pesquisa (editando): descer sai pra consoles,
    // B/Esc sai da busca, Enter confirma e vai pros jogos.
    // Antes as setas ficavam presas no campo e o controle não
    // conseguia sair da busca.
    final focusCtx = FocusManager.instance.primaryFocus?.context;
    final editing = _searchRow ||
        (focusCtx != null &&
            focusCtx.findAncestorWidgetOfExactType<EditableText>() != null);
    if (editing) {
      if (k == LogicalKeyboardKey.arrowDown) {
        _goConsoles();
        return true;
      }
      if (k == LogicalKeyboardKey.arrowUp) {
        return true; // topo da tela: fica na busca
      }
      if (isDown && isBack) {
        _goConsoles();
        return true;
      }
      if (isDown &&
          (k == LogicalKeyboardKey.enter ||
              k == LogicalKeyboardKey.gameButtonA)) {
        _goGames();
        return true;
      }
      return false; // digitar continua normal
    }

    if (isRepeat) {
      if (!isArrow) return false;
      final now = DateTime.now();
      if (_lastRepeat != null &&
          now.difference(_lastRepeat!).inMilliseconds < 110) {
        return true;
      }
      _lastRepeat = now;
    }

    if (isArrow) {
      if (_consoleRow) {
        if (k == LogicalKeyboardKey.arrowDown) {
          _goGames();
        } else if (k == LogicalKeyboardKey.arrowUp) {
          _goSearch();
        } else {
          _moveChip(k == LogicalKeyboardKey.arrowRight ? 1 : -1);
        }
      } else {
        // Fileira/grade/lista de jogos.
        final cols = _isWide || appSettings.layout == 'list' ? 1 : _gridCols;
        if (k == LogicalKeyboardKey.arrowLeft) {
          _moveGame(-1);
        } else if (k == LogicalKeyboardKey.arrowRight) {
          _moveGame(1);
        } else if (k == LogicalKeyboardKey.arrowDown) {
          if (_isWide) {
            // Deitado é uma fileira só: descer não faz nada.
          } else {
            _moveGame(cols);
          }
        } else if (k == LogicalKeyboardKey.arrowUp) {
          final cur = _games.indexWhere((g) => g.id == _selectedId);
          if (_isWide || cur < cols) {
            _goConsoles();
          } else {
            _moveGame(-cols);
          }
        }
      }
      return true;
    }
    if (!isDown) return false;

    if (k == LogicalKeyboardKey.gameButtonA ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.select) {
      if (_consoleRow) {
        _applyFilter(_focusedChip ?? 0);
      } else {
        final g = _selectedGame;
        if (g != null) _play(g);
      }
      return true;
    }
    if (k == LogicalKeyboardKey.gameButtonX ||
        k == LogicalKeyboardKey.gameButtonY) {
      final g = _selectedGame;
      if (g != null && !_consoleRow) {
        if (k == LogicalKeyboardKey.gameButtonX) {
          _options(g);
        } else {
          _db!.setFavorite(g.id, !g.favorite).then((_) => _reload());
        }
      }
      return true;
    }
    // Atalhos de teclado Bluetooth: F favorito, O opções,
    // / busca, H homebrew, C configurações, R aleatório.
    if (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.keyO) {
      final g = _selectedGame;
      if (g != null && !_consoleRow) {
        if (k == LogicalKeyboardKey.keyF) {
          _db!.setFavorite(g.id, !g.favorite).then((_) => _reload());
        } else {
          _options(g);
        }
      }
      return true;
    }
    if (k == LogicalKeyboardKey.slash) { _goSearch(); return true; }
    if (k == LogicalKeyboardKey.keyH) { _openHomebrew(); return true; }
    if (k == LogicalKeyboardKey.keyC) { _openSettings(); return true; }
    if (k == LogicalKeyboardKey.keyR) {
      _randomGame();
      return true;
    }
    if (k == LogicalKeyboardKey.gameButtonStart ||
        k == LogicalKeyboardKey.contextMenu ||
        k == LogicalKeyboardKey.gameButtonMode) {
      _openSettings();
      return true;
    }
    if (isBack) {
      if (_consoleRow) {
        _goGames();
      } else {
        _goConsoles();
      }
      return true;
    }
    return false;
  }

  Widget _searchField({bool dense = false}) => TextField(
        controller: _searchController,
        focusNode: _searchFocus,
        style: TextStyle(fontSize: dense ? 15 : 17),
        decoration: InputDecoration(
          hintText: 'Buscar jogos…',
          prefixIcon: Icon(Icons.search, size: dense ? 22 : 26),
          isDense: dense,
          contentPadding:
              dense ? null : const EdgeInsets.symmetric(vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
                color: _searchRow ? const Color(0xFF35E0C2) : Colors.white24,
                width: _searchRow ? 2 : 1),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
                color: _searchRow ? const Color(0xFF35E0C2) : Colors.white24,
                width: _searchRow ? 2 : 1),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide:
                const BorderSide(color: Color(0xFF35E0C2), width: 2),
          ),
        ),
        onTap: () => setState(() {
          _searchRow = true;
          _consoleRow = false;
        }),
        onChanged: (v) { _query = v.trim(); _reload(); },
        onSubmitted: (_) => _goGames(),
      );

  Widget _portraitLayout() => Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _searchField(),
        ),
        _consoleChipsRow(),
        _offlineBanner(),
        _permissionBanner(),
        _retroarchBanner(),
              _retroarchOutdatedBanner(),
        if (_fetching) const LinearProgressIndicator(minHeight: 2),
        if (_mode == 'all' && _system == null && _query.isEmpty && _recents.isNotEmpty)
          _continueRow(),
        Expanded(
            child: _games.isEmpty
                ? _empty()
                : appSettings.layout == 'list'
                    ? _gameList()
                    : _grid()),
      ]);

  /// Cor de fundo derivada do console do jogo selecionado.
  Color get _bgColor {
    for (final g in _games) {
      if (g.id == _selectedId) {
        final sys = systemForGame(g.system, g.path);
        return Color(sys.color);
      }
    }
    return const Color(0xFF241B4D);
  }

  Widget _hint(String button, String label) => Padding(
        padding: const EdgeInsets.only(right: 22),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white54),
              color: Colors.white12,
            ),
            child: Text(button,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 7),
          Text(label, style: const TextStyle(fontSize: 14, color: Colors.white70)),
        ]),
      );

  /// Barra de ações estilo console (só layout largo).
  Widget _actionBar() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        decoration: const BoxDecoration(
          color: Color(0x66000000),
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        child: Row(children: [
          _hint('A', _consoleRow ? 'Abrir' : 'Jogar'),
          _hint('B', _consoleRow ? 'Jogos' : 'Consoles'),
          _hint('X', 'Opções'),
          _hint('Y', 'Favoritar'),
          _hint('⌨', 'Buscar'),
          _hint('R', 'Surpreenda-me'),
          const Spacer(),
          _hint('Options', 'Configurações'),
        ]),
      );

  Game? get _selectedGame {
    for (final g in _games) {
      if (g.id == _selectedId) return g;
    }
    return null;
  }

  /// Fundo do layout largo: capa do jogo em destaque ampliada e
  /// desfocada, com camada escura por cima e transição suave ao
  /// trocar de jogo. Sem capa, gradiente da cor do console.
  Widget _wideBackground() {
    final g = _selectedGame;
    final Widget layer;
    if (g != null && g.hasCover) {
      layer = Stack(
        key: ValueKey('bg-${g.id}-${g.cover}'),
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
            child: Image.file(
              File(g.cover!),
              fit: BoxFit.cover,
              // Amplia um pouco para o desfoque não mostrar bordas.
              scale: 0.96,
              errorBuilder: (_, __, ___) => _gradientBg(),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x590D0B16), Color(0xB30D0B16)],
              ),
            ),
          ),
        ],
      );
    } else {
      layer = KeyedSubtree(
        key: ValueKey('bg-grad-$_bgColor'),
        child: _gradientBg(),
      );
    }
    return Positioned.fill(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: layer,
      ),
    );
  }

  Widget _gradientBg() => AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(_bgColor.withValues(alpha: 0.45),
                  const Color(0xFF0D0B16)),
              const Color(0xFF0D0B16),
            ],
          ),
        ),
      );

  Widget _wideLayout() => Stack(children: [
        _wideBackground(),
        if (_consoleMode)
          const Positioned(top: 10, right: 16, child: _ClockBattery()),
        Column(children: [
        Row(children: [
          Expanded(child: _consoleCircles()),
          SizedBox(
            width: 300,
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Row(children: [
                Expanded(child: _searchField(dense: true)),
                IconButton(
                  icon: const Icon(Icons.keyboard),
                  tooltip: 'Buscar com o controle',
                  onPressed: _openGamepadSearch,
                ),
              ]),
            ),
          ),
        ]),
        _offlineBanner(),
        _permissionBanner(),
        _retroarchBanner(),
              _retroarchOutdatedBanner(),
        if (_fetching) const LinearProgressIndicator(minHeight: 2),
        if (_mode == 'all' && _system == null && _query.isEmpty && _recents.isNotEmpty)
          _continueRow(wide: true),
        Expanded(
            child: _games.isEmpty
                ? _empty()
                : appSettings.layout == 'list'
                    ? _gameList()
                    : _coverRow()),
        _actionBar(),
        ]),
      ]);

  /// Capas grandes lado a lado; a selecionada fica maior e com borda.
  Widget _coverRow() => LayoutBuilder(builder: (context, c) {
        // Reserva espaço para o nome embaixo da capa.
        final layoutScale = appSettings.layout == 'compact' ? 0.62 : 1.0;
        final coverH =
            ((c.maxHeight - 64) * appSettings.coverScale * layoutScale)
                .clamp(80.0, 460.0)
                .toDouble();
        final coverW = coverH * 0.72;
        _coverExtent = coverW + 18;
        return ListView.builder(
          controller: _coverScroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          itemCount: _games.length,
          itemBuilder: (_, i) => _wideCard(_games[i], i, coverW, coverH),
        );
      });

  Widget _wideCard(Game g, int index, double w, double h) {
    final s = systemForGame(g.system, g.path);
    final selected = g.id == _selectedId;
    return Padding(
      padding: const EdgeInsets.only(right: 18),
      child: SizedBox(
        width: w,
        child: Column(children: [
          InkWell(
            focusNode: _focusForGame(g.id),
            autofocus: selected,
            // Foco = seleção: passar pelo jogo com o controle já destaca.
            onFocusChange: (has) {
              if (!has) return;
              if (_selectedId != g.id || _consoleRow) {
                appSettings.click();
                setState(() { _selectedId = g.id; _consoleRow = false; _searchRow = false; });
              }
              _scrollGameTo(index);
            },
            borderRadius: BorderRadius.circular(16),
            focusColor: Colors.transparent,
            hoverColor: Colors.transparent,
            onTap: () {
              if (selected && !_consoleRow) {
                _play(g);
              } else {
                setState(() { _selectedId = g.id; _consoleRow = false; _searchRow = false; });
                _focusForGame(g.id).requestFocus();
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
                  color: selected && !_consoleRow ? const Color(0xFF35E0C2) : (selected ? Colors.white38 : Colors.transparent),
                  width: 3,
                ),
              ),
              child: Opacity(
                opacity: selected && !_consoleRow ? 1 : 0.65,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: selected && !_consoleRow && !_searchRow
                      ? AnimatedBuilder(
                          animation: _coverZoom,
                          builder: (_, child) => Transform.scale(
                            // Zoom suave estilo console na capa em destaque.
                            scale: 1.0 + _coverZoom.value * 0.07,
                            child: child,
                          ),
                          child: _coverArt(g, s, showTitle: false),
                        )
                      : _coverArt(g, s, showTitle: false),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            g.displayTitle,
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

  /// Fileira "Continuar jogando" com os recentes.
  Widget _continueRow({bool wide = false}) {
    final h = wide ? 128.0 : 140.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
        child: Text('Continuar jogando',
            style: TextStyle(
                fontSize: wide ? 18 : 19, fontWeight: FontWeight.w800)),
      ),
      SizedBox(
        height: h,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: _recents.length,
          itemBuilder: (_, i) {
            final g = _recents[i];
            final sys = systemForGame(g.system, g.path);
            return Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SizedBox(
                width: h * 0.72,
                child: InkWell(
                  canRequestFocus: false,
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _play(g),
                  onLongPress: () => _options(g),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _coverArt(g, sys, showTitle: true),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _empty() => Center(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Nenhum jogo por aqui.'),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Coloque seus jogos em ${_romFolder?.path ?? RomFolder.defaultPath} '
              '(uma subpasta por console) e toque em atualizar.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () async {
              await _scanRomFolder();
              _fetchCovers();
            },
            icon: const Icon(Icons.refresh),
            label: const Text('Atualizar biblioteca'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _pickFolder, icon: const Icon(Icons.folder_open), label: const Text('Escolher outra pasta')),
          const SizedBox(height: 8),
          if (_retroarchInstalled == false)
            FilledButton.icon(onPressed: _installRetroArch, icon: const Icon(Icons.download), label: const Text('Instalar o RetroArch')),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _openCoresGuide, icon: const Icon(Icons.menu_book), label: const Text('Guia de núcleos')),
          ]),
        ),
      );

  Widget _grid() => LayoutBuilder(builder: (context, c) {
        // Capas grandes aproveitando a largura real do celular:
        // 2 colunas em pé, mais só se a tela for bem larga.
        final baseCols = c.maxWidth >= 900 ? 5 : (c.maxWidth >= 640 ? 4 : (c.maxWidth >= 480 ? 3 : 2));
        final cols = appSettings.layout == 'compact' ? baseCols + 2 : baseCols;
        _gridCols = cols;
        return GridView.builder(
          controller: _coverScroll,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols, childAspectRatio: 0.72, crossAxisSpacing: 16, mainAxisSpacing: 16),
          itemCount: _games.length,
          itemBuilder: (_, i) => _card(_games[i]),
        );
      });

  /// Layout em lista: linhas com capa pequena, nome e console.
  Widget _gameList() => ListView.builder(
        controller: _coverScroll,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemExtent: 84,
        itemCount: _games.length,
        itemBuilder: (_, i) {
          final g = _games[i];
          final sys = systemForGame(g.system, g.path);
          final selected = g.id == _selectedId && !_consoleRow && !_searchRow;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              focusNode: _focusForGame(g.id),
              onFocusChange: (has) {
                if (has && (_selectedId != g.id || _consoleRow || _searchRow)) {
                  setState(() {
                    _selectedId = g.id;
                    _consoleRow = false;
                    _searchRow = false;
                  });
                }
              },
              borderRadius: BorderRadius.circular(12),
              focusColor: Colors.transparent,
              hoverColor: Colors.transparent,
              onTap: () {
                setState(() {
                  _selectedId = g.id;
                  _consoleRow = false;
                  _searchRow = false;
                });
                _play(g);
              },
              onLongPress: () => _options(g),
              child: Container(
                decoration: BoxDecoration(
                  color: selected
                      ? const Color(0xFF35E0C2).withValues(alpha: 0.14)
                      : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: selected
                          ? const Color(0xFF35E0C2)
                          : Colors.white12,
                      width: selected ? 2.5 : 1),
                ),
                child: Row(children: [
                  SizedBox(
                    width: 54,
                    height: 76,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(12)),
                      child: _coverArt(g, sys, showTitle: false),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600)),
                        Text(
                            sys.name +
                                (g.playSeconds > 0
                                    ? ' • ${g.playTimeLabel}'
                                    : ''),
                            style: const TextStyle(color: Colors.white60)),
                      ],
                    ),
                  ),
                  if (g.favorite)
                    const Icon(Icons.star, color: Color(0xFFFFD23F)),
                  const SizedBox(width: 12),
                ]),
              ),
            ),
          );
        },
      );

  Widget _placeholder(Game g, GameSystem s) {
    final initials = g.displayTitle.split(' ').where((w) => w.isNotEmpty).take(3).map((w) => w[0].toUpperCase()).join();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(s.color), const Color(0xFF0D0B16)]),
      ),
      child: Center(child: Text(initials, style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w800, color: Colors.white54))),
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
        Positioned(top: 10, left: 10, child: Text(s.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 4)]))),
        if (g.favorite) const Positioned(top: 6, right: 8, child: Icon(Icons.star, color: Color(0xFFFFD23F), size: 20)),
        if (showTitle)
          Positioned(left: 8, right: 8, bottom: 8,
              child: Text(g.displayTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
      ]);

  Widget _card(Game g) {
    final s = systemForGame(g.system, g.path);
    final selected = g.id == _selectedId && !_consoleRow && !_searchRow;
    return InkWell(
      focusNode: _focusForGame(g.id),
      onFocusChange: (has) {
        if (has && (_selectedId != g.id || _consoleRow || _searchRow)) {
          setState(() {
            _selectedId = g.id;
            _consoleRow = false;
            _searchRow = false;
          });
        }
      },
      borderRadius: BorderRadius.circular(14),
      focusColor: Colors.transparent,
      hoverColor: Colors.transparent,
      onTap: () {
        setState(() {
          _selectedId = g.id;
          _consoleRow = false;
          _searchRow = false;
        });
        _play(g);
      },
      onLongPress: () => _options(g),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: selected ? const Color(0xFF35E0C2) : Colors.transparent,
              width: 3),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: selected
              ? AnimatedBuilder(
                  animation: _coverZoom,
                  builder: (_, child) => Transform.scale(
                      scale: 1.0 + _coverZoom.value * 0.05, child: child),
                  child: _coverArt(g, s, showTitle: true),
                )
              : _coverArt(g, s, showTitle: true),
        ),
      ),
    );
  }
}

/// Diálogo de download/instalação do RetroArch oficial, com
/// progresso, cancelamento e erro claro (com fallback oficial).
class _RetroArchInstallDialog extends StatefulWidget {
  const _RetroArchInstallDialog();
  @override
  State<_RetroArchInstallDialog> createState() =>
      _RetroArchInstallDialogState();
}

class _RetroArchInstallDialogState extends State<_RetroArchInstallDialog> {
  double? _progress;
  bool _cancelled = false;
  String? _error;
  bool _installerOpened = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _progress = null;
      _error = null;
      _cancelled = false;
      _installerOpened = false;
    });
    try {
      final apk = await RetroArchService.downloadApk(
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
        isCancelled: () => _cancelled,
      );
      final err = await RetroArchService.installApk(apk);
      if (!mounted) return;
      if (err != null) {
        setState(() => _error = err);
      } else {
        setState(() => _installerOpened = true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pct = _progress == null
        ? null
        : (_progress! * 100).clamp(0, 100).toStringAsFixed(0);
    return AlertDialog(
      title: const Text('Instalar o RetroArch'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_error != null) ...[
          const Icon(Icons.error_outline, color: Color(0xFFFF6B6B), size: 36),
          const SizedBox(height: 10),
          Text(_error!, textAlign: TextAlign.center),
        ] else if (_installerOpened) ...[
          const Icon(Icons.check_circle_outline,
              color: Color(0xFF35E0C2), size: 36),
          const SizedBox(height: 10),
          const Text(
            'Download pronto! O instalador do Android foi aberto: '
            'toque em Instalar lá. Se o Play Protect perguntar, '
            'escolha instalar mesmo assim (o arquivo veio do site '
            'oficial do RetroArch).',
            textAlign: TextAlign.center,
          ),
        ] else ...[
          LinearProgressIndicator(value: _progress),
          const SizedBox(height: 12),
          Text(
            pct == null
                ? 'Baixando do site oficial do RetroArch…'
                : 'Baixando do site oficial do RetroArch… $pct%',
            textAlign: TextAlign.center,
          ),
        ],
      ]),
      actions: [
        if (_error != null) ...[
          TextButton(
            onPressed: () => RetroArchService.openOfficialPage(),
            child: const Text('Página oficial'),
          ),
          TextButton(onPressed: _run, child: const Text('Tentar de novo')),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        ] else if (_installerOpened)
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          )
        else
          TextButton(
            onPressed: () => setState(() => _cancelled = true),
            child: const Text('Cancelar download'),
          ),
      ],
    );
  }
}


/// Relógio e bateria discretos no canto (modo console).
class _ClockBattery extends StatefulWidget {
  const _ClockBattery();
  @override
  State<_ClockBattery> createState() => _ClockBatteryState();
}

class _ClockBatteryState extends State<_ClockBattery> {
  Timer? _timer;
  (int, bool)? _battery;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _refresh());
  }

  Future<void> _refresh() async {
    final b = await DeviceService.battery();
    if (mounted) setState(() => _battery = b);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final b = _battery;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0x66000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('$hh:$mm',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        if (b != null) ...[
          const SizedBox(width: 10),
          Icon(
            b.$2
                ? Icons.battery_charging_full
                : b.$1 > 60
                    ? Icons.battery_full
                    : b.$1 > 25
                        ? Icons.battery_4_bar
                        : Icons.battery_alert,
            size: 19,
            color: b.$1 <= 15 && !b.$2
                ? const Color(0xFFFF6B6B)
                : Colors.white70,
          ),
          const SizedBox(width: 3),
          Text('${b.$1}%',
              style: const TextStyle(fontSize: 14, color: Colors.white70)),
        ],
      ]),
    );
  }
}
