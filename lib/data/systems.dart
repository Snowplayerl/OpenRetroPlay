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
  GameSystem('ps1', 'PlayStation', 'pcsx_rearmed', ['cue', 'chd', 'pbp'], 0xFF2E86DE),
  GameSystem('psp', 'PSP', 'ppsspp', ['iso', 'cso'], 0xFF1B1464),
  GameSystem('arcade', 'Arcade', 'fbneo', ['zip'], 0xFFE17055),
];

GameSystem? systemForFile(String path) {
  final ext = path.split('.').last.toLowerCase();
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