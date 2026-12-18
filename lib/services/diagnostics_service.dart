import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../data/game.dart';
import '../data/systems.dart';

/// Registro do último erro, para mostrar nas configurações e o
/// usuário mandar print. Fica num arquivo interno do app.
class ErrorLog {
  static Future<File> _file() async {
    final dir = await databaseFactory.getDatabasesPath();
    return File(p.join(dir, 'last_error.json'));
  }

  static Future<void> record(String where, Object error) async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({
        'when': DateTime.now().toIso8601String(),
        'where': where,
        'error': '$error',
      }));
    } catch (_) {}
  }

  static Future<(DateTime, String, String)?> last() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return (
        DateTime.tryParse(m['when'] as String? ?? '') ?? DateTime.now(),
        m['where'] as String? ?? '',
        m['error'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  return '${(mb / 1024).toStringAsFixed(2)} GB';
}

/// Validação rápida da ROM antes de abrir o RetroArch, para avisar
/// arquivo corrompido/incompleto em vez de tela preta.
/// Retorna null se parece válida, ou a mensagem do problema.
Future<String?> validateRom(Game g) async {
  final file = File(g.path);
  if (!await file.exists()) {
    return 'O arquivo do jogo não foi encontrado:\n${g.path}\n\n'
        'Ele pode ter sido movido ou apagado. Atualize a biblioteca.';
  }
  final size = await file.length();
  if (size == 0) {
    return 'O arquivo está vazio (0 bytes), provavelmente o download '
        'não terminou. Baixe o jogo de novo.';
  }
  if (size < 1024) {
    return 'O arquivo é pequeno demais (${formatBytes(size)}) para ser '
        'um jogo de ${systemById(g.system)?.name ?? g.system}. '
        'Provavelmente está incompleto ou é outro arquivo com a '
        'extensão trocada.';
  }
  List<int> head;
  try {
    final raf = await file.open();
    head = await raf.read(512);
    await raf.close();
  } catch (e) {
    return 'Não consegui ler o arquivo do jogo: $e';
  }
  bool startsWith(List<int> magic, [int offset = 0]) {
    if (head.length < offset + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (head[offset + i] != magic[i]) return false;
    }
    return true;
  }

  final ext = p.extension(g.path).replaceFirst('.', '').toLowerCase();
  String? problem;
  switch (g.system) {
    case 'nes':
      if (!startsWith([0x4E, 0x45, 0x53, 0x1A])) {
        problem = 'não tem o cabeçalho de ROM de NES';
      }
    case 'gb':
    case 'gbc':
      // Logo da Nintendo no offset 0x104.
      if (!startsWith([0xCE, 0xED, 0x66, 0x66], 0x104)) {
        problem = 'não tem a assinatura de cartucho de Game Boy';
      }
    case 'gba':
      if (!startsWith([0x24, 0xFF, 0xAE, 0x51], 0x04)) {
        problem = 'não tem a assinatura de cartucho de Game Boy Advance';
      }
    case 'arcade':
      if (ext == 'zip' && !startsWith([0x50, 0x4B])) {
        problem = 'o ZIP não abre como ZIP (pode estar quebrado)';
      }
    case 'psp':
      if (ext == 'iso' && size < 1024 * 1024) {
        problem = 'é pequeno demais para uma ISO de PSP';
      }
    case 'ps1':
    case 'saturn':
    case 'segacd':
      if (ext == 'cue' && size < 20) {
        problem = 'o arquivo .cue está incompleto';
      }
  }
  if (problem != null) {
    return 'Este arquivo parece corrompido ou com a extensão trocada: '
        'ele $problem.\n\nArquivo: ${p.basename(g.path)} '
        '(${formatBytes(size)})\n\n'
        'Baixe o jogo de novo ou confira se ele é mesmo de '
        '${systemById(g.system)?.name ?? g.system}.';
  }
  return null;
}
