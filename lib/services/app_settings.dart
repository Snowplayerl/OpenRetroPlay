import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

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
        'confirmedCores': confirmedCores.toList(),
      };

  /// Som curto de navegação (se ligado nas configurações).
  void click() {
    if (sounds) SystemSound.play(SystemSoundType.click);
  }

  void confirm() {
    if (sounds) SystemSound.play(SystemSoundType.alert);
  }
}

/// Instância única, acessível das telas.
final appSettings = AppSettings();
