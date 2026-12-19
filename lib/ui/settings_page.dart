import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/game.dart';
import '../data/library_db.dart';
import '../data/systems.dart';
import '../services/app_settings.dart';
import '../services/backup_service.dart';
import '../services/save_service.dart';
import '../services/device_service.dart';
import '../services/diagnostics_service.dart';
import '../services/update_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Configurações e ferramentas: tema, capas, sons, modo console,
/// backup, duplicados, saves, estatísticas e atualização.
class SettingsPage extends StatefulWidget {
  final LibraryDb db;
  final String romFolder;
  final VoidCallback onPickFolder;
  final VoidCallback onOpenCoresGuide;
  const SettingsPage({
    super.key,
    required this.db,
    required this.romFolder,
    required this.onPickFolder,
    required this.onOpenCoresGuide,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<Game> _games = [];
  List<List<Game>> _dupes = [];
  List<SaveFile> _saves = [];
  bool _checkingUpdate = false;
  (DateTime, String, String)? _lastError;
  int? _freeSpace;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    _load();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    super.dispose();
  }

  /// Controle nas configurações: setas/D-pad andam entre os itens,
  /// A liga/desliga o item focado (inclusive o modo console),
  /// B/Esc/Options volta pra biblioteca.
  bool _onHardwareKey(KeyEvent e) {
    if (!mounted || e is KeyUpEvent) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final k = e.logicalKey;
    final scope = FocusScope.of(context);
    if (k == LogicalKeyboardKey.arrowDown) {
      scope.focusInDirection(TraversalDirection.down);
      return true;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      scope.focusInDirection(TraversalDirection.up);
      return true;
    }
    if (k == LogicalKeyboardKey.arrowLeft) {
      scope.focusInDirection(TraversalDirection.left);
      return true;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      scope.focusInDirection(TraversalDirection.right);
      return true;
    }
    if (e is! KeyDownEvent) return false;
    if (k == LogicalKeyboardKey.gameButtonA ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.select) {
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx != null) {
        Actions.maybeInvoke(ctx, const ActivateIntent());
      }
      return true;
    }
    if (k == LogicalKeyboardKey.gameButtonB ||
        k == LogicalKeyboardKey.escape ||
        k == LogicalKeyboardKey.goBack ||
        k == LogicalKeyboardKey.gameButtonStart ||
        k == LogicalKeyboardKey.contextMenu ||
        k == LogicalKeyboardKey.gameButtonMode) {
      Navigator.pop(context);
      return true;
    }
    return false;
  }

  Future<void> _load() async {
    final games = await widget.db.all();
    final dupes = await widget.db.duplicates();
    final saves = await SaveService.find(widget.romFolder, games);
    final lastError = await ErrorLog.last();
    final freeSpace = await DeviceService.freeSpace();
    if (mounted) {
      setState(() {
        _games = games;
        _dupes = dupes;
        _saves = saves;
        _lastError = lastError;
        _freeSpace = freeSpace;
      });
    }
  }

  void _msg(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 8)));

  // ---------- Backup ----------
  Future<void> _exportBackup() async {
    try {
      final json = await BackupService(widget.db).exportJson();
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Salvar backup da biblioteca',
        fileName: 'openretroplay-backup.json',
        bytes: utf8.encode(json),
      );
      if (path != null) _msg('Backup salvo: $path');
    } catch (e) {
      _msg('Não consegui exportar: $e');
    }
  }

  Future<void> _importBackup() async {
    try {
      final r = await FilePicker.platform.pickFiles(
          type: FileType.custom, allowedExtensions: ['json'], withData: true);
      final bytes = r?.files.single.bytes;
      if (bytes == null) return;
      final n = await BackupService(widget.db).importJson(utf8.decode(bytes));
      _msg('Backup importado: $n jogos restaurados (favoritos, capas e tempo).');
      _load();
    } catch (e) {
      _msg('Não consegui importar: $e');
    }
  }

  // ---------- Atualização ----------
  Future<void> _checkUpdate() async {
    setState(() => _checkingUpdate = true);
    try {
      final info = await UpdateService.check();
      if (!mounted) return;
      if (info == null) {
        _msg('Você já está na versão mais nova (v$appVersion), '
            'ou ainda não há release publicada no GitHub.');
        return;
      }
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Nova versão: v${info.version}'),
          content: Text('Você está na v$appVersion. Baixar e instalar '
              'a v${info.version} direto do GitHub do projeto?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Depois')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Atualizar')),
          ],
        ),
      );
      if (go == true) {
        // Backup automático antes de atualizar.
        final backup =
            await BackupService(widget.db).autoBackupBeforeUpdate();
        if (mounted && backup != null) {
          _msg('Backup automático salvo antes de atualizar.');
        }
        final err = await UpdateService.downloadAndInstall(info);
        if (err != null) {
          ErrorLog.record('Atualizar o app', err);
          if (mounted) _msg(err);
        }
      }
    } catch (e) {
      if (mounted) _msg('$e');
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  // ---------- Estatísticas ----------
  Widget _stats() {
    final bySystem = <String, int>{};
    var withCover = 0, favs = 0, seconds = 0;
    for (final g in _games) {
      bySystem[g.system] = (bySystem[g.system] ?? 0) + 1;
      if (g.hasCover) withCover++;
      if (g.favorite) favs++;
      seconds += g.playSeconds;
    }
    final hours = (seconds / 3600).toStringAsFixed(1).replaceAll('.', ',');
    final entries = bySystem.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${_games.length} jogos • $withCover com capa • $favs favoritos • '
          '$hours h jogadas (estimativa)'),
      const SizedBox(height: 4),
      Text(
        'Biblioteca ocupa ${formatBytes(_games.fold(0, (a, g) => a + g.fileSize))}'
        '${_freeSpace == null ? '' : ' • livre no aparelho: ${formatBytes(_freeSpace!)}'}',
        style: const TextStyle(color: Colors.white70),
      ),
      const SizedBox(height: 8),
      for (final e in entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            CircleAvatar(
              radius: 10,
              backgroundColor: Color(systemById(e.key)?.color ?? 0xFF555555),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(systemById(e.key)?.name ?? e.key)),
            Text('${e.value}'),
          ]),
        ),
    ]);
  }

  Future<void> _cleanOrphanCovers() async {
    final base = await databaseFactory.getDatabasesPath();
    final dir = Directory(p.join(base, 'covers'));
    if (!await dir.exists()) { _msg('Nenhuma capa guardada ainda.'); return; }
    final used = _games.map((g) => g.cover).whereType<String>().toSet();
    var n = 0;
    await for (final e in dir.list()) {
      if (e is File && !used.contains(e.path)) {
        try { await e.delete(); n++; } catch (_) {}
      }
    }
    _msg(n == 0 ? 'Nenhuma capa órfã encontrada.' : '$n capas órfãs apagadas.');
  }

  Future<void> _checkIntegrity() async {
    var missing = 0, broken = 0, noCover = 0;
    for (final g in _games) {
      if (!await File(g.path).exists()) { missing++; continue; }
      if (await validateRom(g) != null) broken++;
      if (!g.hasCover) noCover++;
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Integridade da biblioteca'),
        content: Text('${_games.length} jogos conferidos.\n'
            'Arquivos faltando: $missing\n'
            'Arquivos com problema: $broken\n'
            'Sem capa: $noCover\n'
            'Duplicados possíveis: ${_dupes.length} grupos'),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendi')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListenableBuilder(
        listenable: appSettings,
        builder: (_, __) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const _Section('Aparência'),
            SwitchListTile(
              autofocus: true,
              title: const Text('Tema escuro'),
              value: appSettings.dark,
              onChanged: (v) { appSettings.dark = v; appSettings.save(); },
            ),
            const ListTile(title: Text('Cor de destaque')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(spacing: 10, runSpacing: 10, children: [
                for (final (name, color) in AppSettings.accents)
                  Tooltip(
                    message: name,
                    child: InkWell(
                      onTap: () { appSettings.accent = color; appSettings.save(); },
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(color),
                          border: Border.all(
                            color: appSettings.accent == color
                                ? Colors.white
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            const ListTile(title: Text('Layout da biblioteca')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'large', icon: Icon(Icons.grid_view), label: Text('Capas grandes')),
                  ButtonSegment(value: 'compact', icon: Icon(Icons.apps), label: Text('Compacta')),
                  ButtonSegment(value: 'list', icon: Icon(Icons.list), label: Text('Lista')),
                ],
                selected: {appSettings.layout},
                onSelectionChanged: (s) {
                  appSettings.layout = s.first;
                  appSettings.save();
                },
              ),
            ),
            ListTile(
              title: const Text('Tamanho das capas'),
              subtitle: Slider(
                value: appSettings.coverScale,
                min: 0.7,
                max: 1.4,
                divisions: 7,
                label: '${(appSettings.coverScale * 100).round()}%',
                onChanged: (v) { appSettings.coverScale = v; appSettings.save(); },
              ),
            ),
            const _Section('Acessibilidade'),
            ListTile(
              title: const Text('Tamanho do texto'),
              subtitle: Slider(
                value: appSettings.textScale,
                min: 0.85,
                max: 1.4,
                divisions: 11,
                label: '${(appSettings.textScale * 100).round()}%',
                onChanged: (v) { appSettings.textScale = v; appSettings.save(); },
              ),
            ),
            SwitchListTile(
              title: const Text('Contraste alto'),
              subtitle: const Text('Fundo preto/branco puro e texto mais forte'),
              value: appSettings.highContrast,
              onChanged: (v) { appSettings.highContrast = v; appSettings.save(); },
            ),
            const _Section('Som e modo console'),
            SwitchListTile(
              title: const Text('Sons de navegação'),
              subtitle: const Text('Clique suave ao navegar e confirmar'),
              value: appSettings.sounds,
              onChanged: (v) { appSettings.sounds = v; appSettings.save(); },
            ),
            SwitchListTile(
              title: const Text('Música ambiente do menu'),
              subtitle: const Text('Som suave gerado pelo próprio app, baixinho. Para ao jogar ou sair do app.'),
              value: appSettings.ambientMusic,
              onChanged: (v) { appSettings.ambientMusic = v; appSettings.save(); },
            ),
            SwitchListTile(
              title: const Text('Modo console'),
              subtitle: const Text(
                  'Tela cheia deitado, estilo console. Liga e desliga aqui nas configurações (botão Options do controle abre esta tela). Liga sozinho numa TV Box.'),
              value: appSettings.consoleMode,
              onChanged: (v) async {
                if (!v) {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Sair do modo console?'),
                      content: const Text('A tela volta ao normal, sem tela cheia deitado.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ficar')),
                        FilledButton(autofocus: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Sair')),
                      ],
                    ),
                  );
                  if (ok != true) return;
                }
                appSettings.consoleMode = v;
                appSettings.save();
              },
            ),
            SwitchListTile(
              title: const Text('Trava de tela no modo console'),
              subtitle: const Text('Mantém a tela acesa enquanto o modo console estiver ligado'),
              value: appSettings.screenLockConsole,
              onChanged: (v) { appSettings.screenLockConsole = v; appSettings.save(); },
            ),
            const _Section('Biblioteca'),
            ListTile(
              leading: const Icon(Icons.folder_open),
              title: const Text('Pasta de ROMs'),
              subtitle: Text(widget.romFolder),
              trailing: const Icon(Icons.swap_horiz),
              onTap: widget.onPickFolder,
            ),
            ListTile(
              leading: const Icon(Icons.menu_book),
              title: const Text('Guia de núcleos do RetroArch'),
              onTap: widget.onOpenCoresGuide,
            ),
            ListTile(
              leading: const Icon(Icons.backup),
              title: const Text('Exportar backup'),
              subtitle: const Text('Favoritos, capas manuais e tempo jogado'),
              onTap: _exportBackup,
            ),
            ListTile(
              leading: const Icon(Icons.restore),
              title: const Text('Importar backup'),
              onTap: _importBackup,
            ),
            ListTile(
              leading: const Icon(Icons.cleaning_services),
              title: const Text('Limpar capas órfãs'),
              subtitle: const Text('Apaga imagens de capa que nenhum jogo usa'),
              onTap: _cleanOrphanCovers,
            ),
            ListTile(
              leading: const Icon(Icons.fact_check),
              title: const Text('Verificar integridade da biblioteca'),
              subtitle: const Text('Arquivos faltando, com problema e sem capa'),
              onTap: _checkIntegrity,
            ),
            ListTile(
              leading: const Icon(Icons.keyboard),
              title: const Text('Atalhos de teclado Bluetooth'),
              subtitle: const Text('Setas navegar • Enter jogar • F favorito • O opções • / busca • H homebrew • C configurações • R aleatório • Esc voltar'),
            ),
            ListTile(
              leading: const Icon(Icons.restart_alt),
              title: const Text('Restaurar configurações padrão'),
              subtitle: const Text('Não apaga biblioteca, favoritos nem capas'),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Restaurar configurações?'),
                    content: const Text('Tema, sons, layout e acessibilidade voltam ao padrão. Biblioteca, favoritos e capas ficam.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restaurar')),
                    ],
                  ),
                );
                if (ok == true) { appSettings.resetDefaults(); _msg('Configurações restauradas.'); }
              },
            ),
            const _Section('Histórico de instalações'),
            if (appSettings.installHistory.isEmpty)
              const Text('Nada instalado pelo app ainda.')
            else
              for (final h in appSettings.installHistory.take(20))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(h, style: const TextStyle(color: Colors.white70)),
                ),
            const _Section('Estatísticas'),
            _stats(),
            const _Section('Jogos duplicados'),
            if (_dupes.isEmpty)
              const Text('Nenhum duplicado encontrado (mesmo jogo, mesmo '
                  'tamanho, em pastas diferentes).')
            else
              for (final group in _dupes) ...[
                Text(group.first.title,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final g in group)
                  ListTile(
                    dense: true,
                    title: Text(g.path, style: const TextStyle(fontSize: 12)),
                    trailing: TextButton(
                      onPressed: () async {
                        await widget.db.removeFromLibrary(g.id);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: const Text(
                                'Removido da biblioteca (o arquivo continua na pasta).'),
                            duration: const Duration(seconds: 6),
                            action: SnackBarAction(
                              label: 'Desfazer',
                              onPressed: () async {
                                await widget.db.restoreGame(g);
                                _load();
                              },
                            ),
                          ),
                        );
                        _load();
                      },
                      child: const Text('Remover da biblioteca'),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            const _Section('Saves'),
            if (_saves.isEmpty)
              const Text('Nenhum arquivo de save (.srm, .sav…) encontrado '
                  'na pasta de ROMs.')
            else ...[
              Text('${_saves.length} saves encontrados, '
                  '${_saves.where((s) => s.game != null && !s.besideRom).length} '
                  'fora da pasta do jogo.'),
              const SizedBox(height: 8),
              Builder(builder: (_) {
                final byGame = <String, DateTime?>{};
                for (final s in _saves) {
                  if (s.game == null) continue;
                  final cur = byGame[s.game!.title];
                  if (cur == null ||
                      (s.modified != null && s.modified!.isAfter(cur))) {
                    byGame[s.game!.title] = s.modified;
                  }
                }
                final titles = byGame.keys.toList()..sort();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Jogos com save (${titles.length}):',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    for (final t in titles)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(children: [
                          const Icon(Icons.save, size: 16),
                          const SizedBox(width: 8),
                          Expanded(child: Text(t)),
                          Text(
                            byGame[t] == null
                                ? ''
                                : '${byGame[t]!.day.toString().padLeft(2, '0')}/'
                                    '${byGame[t]!.month.toString().padLeft(2, '0')}/'
                                    '${byGame[t]!.year} '
                                    '${byGame[t]!.hour.toString().padLeft(2, '0')}:'
                                    '${byGame[t]!.minute.toString().padLeft(2, '0')}',
                            style: const TextStyle(color: Colors.white60),
                          ),
                        ]),
                      ),
                  ],
                );
              }),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () async {
                  final n = await SaveService.organize(_saves);
                  _msg(n == 0
                      ? 'Nada para organizar: os saves já estão junto dos jogos.'
                      : '$n saves copiados para junto das ROMs (originais mantidos).');
                  _load();
                },
                icon: const Icon(Icons.folder_copy),
                label: const Text('Organizar saves junto das ROMs'),
              ),
              const SizedBox(height: 8),
              for (final s in _saves.take(30))
                ListTile(
                  dense: true,
                  leading: Icon(s.besideRom ? Icons.check_circle : Icons.save,
                      size: 18),
                  title: Text(s.name, style: const TextStyle(fontSize: 13)),
                  subtitle: Text(
                      s.game == null
                          ? 'sem jogo com esse nome'
                          : s.besideRom
                              ? 'junto da ROM'
                              : 'jogo: ${s.game!.title} (outra pasta)',
                      style: const TextStyle(fontSize: 11)),
                ),
            ],
            const _Section('Último erro'),
            if (_lastError == null)
              const Text('Nenhum erro registrado. 🎉')
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF2A1414),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFF6B6B)),
                ),
                child: SelectableText(
                  '${_lastError!.$1.day.toString().padLeft(2, '0')}/'
                  '${_lastError!.$1.month.toString().padLeft(2, '0')}/'
                  '${_lastError!.$1.year} '
                  '${_lastError!.$1.hour.toString().padLeft(2, '0')}:'
                  '${_lastError!.$1.minute.toString().padLeft(2, '0')}\n'
                  'Onde: ${_lastError!.$2}\n'
                  'Erro: ${_lastError!.$3}\n\n'
                  'Mande print desta tela se precisar de ajuda.',
                  style: const TextStyle(height: 1.4),
                ),
              ),
            const _Section('Atualização'),
            ListTile(
              leading: const Icon(Icons.system_update),
              title: Text('Versão v$appVersion'),
              subtitle: const Text('Conferir no GitHub do projeto'),
              trailing: _checkingUpdate
                  ? const SizedBox(
                      width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : null,
              onTap: _checkingUpdate ? null : _checkUpdate,
            ),
            const SizedBox(height: 24),
            const Text(
              'OpenRetroPlay é software livre (GPL-3.0). Não inclui ROMs, '
              'BIOS nem núcleos: a emulação é do RetroArch, app separado.',
              style: TextStyle(color: Colors.white54, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  const _Section(this.title);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(title,
            style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.primary)),
      );
}
