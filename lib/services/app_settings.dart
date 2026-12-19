import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'device_service.dart';

/// Preferências do app (tema, cor, tamanho das capas, sons, modo console).
/// Guardadas num JSON simples na pasta interna do app.
class AppSettings extends ChangeNotifier {
  bool dark = true;
  int accent = 0xFFFF3D7F;
  double coverScale = 1.0; // 0.7 .. 1.4
  bool sounds = true;
  bool consoleMode = false;
  String sort = 'name'; // name | system | recent | playtime
  String layout = 'large'; // large | compact | list
  bool ambientMusic = true;
  double textScale = 1.0; // 0.85 .. 1.4
  bool highContrast = false;
  bool welcomeDone = false;
  bool screenLockConsole = true;
  Map<String, dynamic>? resumePoint;
  List<String> installHistory = [];
  Set<String> confirmedCores = {};

  static const accents = <(String, int)>[
    ('Rosa neon', 0xFFFF3D7F),
    ('Ciano', 0xFF35E0C2),
    ('Roxo', 0xFF6C5CE7),
    ('Azul', 0xFF0984E3),
    ('Verde', 0xFF00B894),
    ('Laranja', 0xFFE67E22),
    ('Amarelo', 0xFFF5A623),
    ('Vermelho', 0xFFD63031),
  ];

  Future<File> _file() async {
    final dir = await databaseFactory.getDatabasesPath();
    return File(p.join(dir, 'app_settings.json'));
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      dark = m['dark'] != false;
      accent = (m['accent'] as num?)?.toInt() ?? accent;
      coverScale = ((m['coverScale'] as num?)?.toDouble() ?? 1.0).clamp(0.7, 1.4);
      sounds = m['sounds'] != false;
      // 'tvMode' é a chave antiga do modo console.
      consoleMode = (m['consoleMode'] ?? m['tvMode']) == true;
      sort = m['sort'] as String? ?? 'name';
      layout = m['layout'] as String? ?? 'large';
      ambientMusic = m['ambientMusic'] != false;
      textScale = ((m['textScale'] as num?)?.toDouble() ?? 1.0).clamp(0.85, 1.4);
      highContrast = m['highContrast'] == true;
      welcomeDone = m['welcomeDone'] == true;
      screenLockConsole = m['screenLockConsole'] != false;
      resumePoint = (m['resumePoint'] as Map?)?.cast<String, dynamic>();
      installHistory = ((m['installHistory'] as List?) ?? []).cast<String>();
      confirmedCores = ((m['confirmedCores'] as List?) ?? []).cast<String>().toSet();
    } catch (_) {}
  }

  Future<void> save() async {
    notifyListeners();
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({
        'dark': dark,
        'accent': accent,
        'coverScale': coverScale,
        'sounds': sounds,
        'consoleMode': consoleMode,
        'tvMode': consoleMode,
        'sort': sort,
        'layout': layout,
        'ambientMusic': ambientMusic,
        'textScale': textScale,
        'highContrast': highContrast,
        'welcomeDone': welcomeDone,
        'screenLockConsole': screenLockConsole,
        'resumePoint': resumePoint,
        'installHistory': installHistory,
        'confirmedCores': confirmedCores.toList(),
      }));
    } catch (_) {}
  }

  Map<String, Object?> snapshot() => {
        'dark': dark,
        'accent': accent,
        'coverScale': coverScale,
        'sounds': sounds,
        'consoleMode': consoleMode,
        'sort': sort,
        'layout': layout,
        'ambientMusic': ambientMusic,
        'textScale': textScale,
        'highContrast': highContrast,
        'welcomeDone': welcomeDone,
        'screenLockConsole': screenLockConsole,
        'resumePoint': resumePoint,
        'installHistory': installHistory,
        'confirmedCores': confirmedCores.toList(),
      };

  void logInstall(String what) {
    final now = DateTime.now();
    installHistory = [
      '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} — $what',
      ...installHistory,
    ].take(50).toList();
    save();
  }

  /// Volta às configurações padrão SEM apagar biblioteca,
  /// favoritos, capas, coleções nem histórico.
  void resetDefaults() {
    dark = true;
    accent = 0xFFFF3D7F;
    coverScale = 1.0;
    sounds = true;
    sort = 'name';
    layout = 'large';
    ambientMusic = true;
    textScale = 1.0;
    highContrast = false;
    screenLockConsole = true;
    save();
  }

  /// Som curto de navegação (se ligado nas configurações).
  /// Gerado pelo próprio app (DeviceService.playTone): o som de
  /// clique do sistema fica mudo no Android quando os sons de
  /// toque do aparelho estão desligados.
  void click() {
    if (sounds) DeviceService.playTone();
  }

  void confirm() {
    if (sounds) DeviceService.playTone(confirm: true);
  }
}

/// Instância única, acessível das telas.
final appSettings = AppSettings();
