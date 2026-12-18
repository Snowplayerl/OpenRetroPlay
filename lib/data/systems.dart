/// Definição dos consoles. Para adicionar um sistema, basta incluir um item aqui.
class GameSystem {
  final String id, name, core;
  final List<String> extensions;
  final int color;
  const GameSystem(this.id, this.name, this.core, this.extensions, this.color);
}

const systems = <GameSystem>[
  GameSystem('nes', 'NES', 'fceumm', ['nes'], 0xFFD63031),
  GameSystem('snes', 'Super Nintendo', 'snes9x', ['sfc', 'smc'], 0xFF6C5CE7),
  GameSystem('gb', 'Game Boy', 'gambatte', ['gb'], 0xFF55A630),
  GameSystem('gbc', 'Game Boy Color', 'gambatte', ['gbc'], 0xFF00B894),
  GameSystem('gba', 'Game Boy Advance', 'mgba', ['gba'], 0xFF5F27CD),
  GameSystem('nds', 'Nintendo DS', 'melonds', ['nds'], 0xFF636E72),
  GameSystem('n64', 'Nintendo 64', 'mupen64plus_next', ['z64', 'n64', 'v64'], 0xFF0984E3),
  GameSystem('md', 'Mega Drive', 'genesis_plus_gx', ['md', 'gen', 'smd'], 0xFF2D3436),
  GameSystem('sms', 'Master System', 'genesis_plus_gx', ['sms'], 0xFFE84393),
  GameSystem('gg', 'Game Gear', 'genesis_plus_gx', ['gg'], 0xFF00B8D4),
  GameSystem('segacd', 'Sega CD', 'genesis_plus_gx', [], 0xFF7F8C8D),
  GameSystem('sega32x', 'Sega 32X', 'picodrive', ['32x'], 0xFFB71540),
  GameSystem('saturn', 'Sega Saturn', 'mednafen_saturn', [], 0xFF3C6382),
  GameSystem('dreamcast', 'Dreamcast', 'flycast', ['cdi', 'gdi'], 0xFFF39C12),
  GameSystem('ps1', 'PlayStation', 'pcsx_rearmed', ['cue', 'chd', 'pbp'], 0xFF2E86DE),
  GameSystem('psp', 'PSP', 'ppsspp', ['iso', 'cso'], 0xFF1B1464),
  GameSystem('pce', 'PC Engine', 'mednafen_pce_fast', ['pce'], 0xFFE67E22),
  GameSystem('atari2600', 'Atari 2600', 'stella', ['a26'], 0xFFA0522D),
  GameSystem('atari7800', 'Atari 7800', 'prosystem', ['a78'], 0xFF8E44AD),
  GameSystem('lynx', 'Atari Lynx', 'mednafen_lynx', ['lnx'], 0xFF16A085),
  GameSystem('ws', 'WonderSwan', 'mednafen_wswan', ['ws', 'wsc'], 0xFFD35400),
  GameSystem('ngp', 'Neo Geo Pocket', 'mednafen_ngp', ['ngp', 'ngc'], 0xFF2980B9),
  GameSystem('vb', 'Virtual Boy', 'mednafen_vb', ['vb'], 0xFFC0392B),
  GameSystem('coleco', 'ColecoVision', 'gearcoleco', ['col'], 0xFF27AE60),
  GameSystem('vectrex', 'Vectrex', 'vecx', ['vec'], 0xFF7D6608),
  GameSystem('arcade', 'Arcade', 'fbneo', ['zip'], 0xFFE17055),
];

GameSystem? systemById(String id) {
  for (final s in systems) {
    if (s.id == id) return s;
  }
  return null;
}

/// Consoles de CD usam extensões genéricas (.cue/.chd/.iso) que já
/// pertencem a outro console. Nesses casos quem manda é a subpasta:
/// um .chd dentro da pasta "Sega Saturn" é Saturn, não PlayStation.
const _cdExtensions = {'cue', 'chd', 'iso', 'bin', 'img', 'm3u'};

GameSystem? systemForFile(String path) {
  final ext = path.split('.').last.toLowerCase();
  // Dica pela pasta pai (nome do console ou id), só para CD.
  if (_cdExtensions.contains(ext)) {
    final parts = path.split(RegExp(r'[\\/]'));
    if (parts.length >= 2) {
      final folder = parts[parts.length - 2].toLowerCase();
      for (final s in systems) {
        if (folder == s.name.toLowerCase() || folder == s.id) return s;
      }
    }
  }
  for (final s in systems) {
    if (s.extensions.contains(ext)) return s;
  }
  return null;
}

String cleanTitle(String path) {
  var n = path.split(RegExp(r'[\\/]')).last;
  if (n.contains('.')) n = n.substring(0, n.lastIndexOf('.'));
  n = n.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '').replaceAll('_', ' ').trim();
  return n.isEmpty ? path : n;
}
