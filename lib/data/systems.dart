/// Definição dos consoles. Para adicionar um sistema, basta incluir um item aqui.
class GameSystem {
  final String id, name, core;
  final List<String> extensions;
  final int color;
  const GameSystem(this.id, this.name, this.core, this.extensions, this.color);
}

const systems = <GameSystem>[
  GameSystem('nes', 'NES', 'fceumm', ['nes'], 0xFFD63031),
  GameSystem('snes', 'Super Nintendo', 'snes9x', ['sfc', 'smc', 'fig', 'swc', 'bs'], 0xFF6C5CE7),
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

/// Extensões que claramente não são jogos (save, imagem, texto...).
/// Dentro de uma subpasta qualquer elas não viram "jogo".
const nonGameExtensions = {
  'sav', 'srm', 'state', 'ss0', 'ss1', 'ss2', 'ss3', 'ss4', 'ss5',
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'txt', 'md', 'json',
  'xml', 'ini', 'cfg', 'log', 'pdf', 'mp3', 'wav', 'ogg', 'mp4',
  'nfo', 'diz', 'htm', 'html', 'css', 'js', 'db', 'sqlite', 'tmp',
  'part', 'crdownload', 'sbi', 'sub', 'ccd', 'dat', 'ips', 'bps',
  'ups', 'xdelta', 'patch',
};

bool isLikelyGameFile(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  if (name.startsWith('.')) return false;
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return true; // sem extensão: dentro de pasta, assume jogo
  return !nonGameExtensions.contains(name.substring(dot + 1).toLowerCase());
}

String _normalizeFolder(String name) {
  var n = name.toLowerCase();
  const accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'é': 'e', 'ê': 'e',
    'í': 'i', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ú': 'u', 'ç': 'c',
  };
  accents.forEach((k, v) => n = n.replaceAll(k, v));
  return n.replaceAll(RegExp(r'[^a-z0-9]'), '');
}

/// Apelidos de pasta -> console conhecido. Assim "SNES",
/// "Super Nintendo", "Super Famicom" e "SFC" caem todos no
/// mesmo console, com núcleo/capa/sigla certos.
const _folderAliases = <String, String>{
  'nes': 'nes', 'famicom': 'nes', 'nintendoentertainmentsystem': 'nes',
  'nintendinho': 'nes',
  'snes': 'snes', 'supernintendo': 'snes', 'superfamicom': 'snes',
  'sfc': 'snes', 'supernintendoentertainmentsystem': 'snes',
  'gb': 'gb', 'gameboy': 'gb',
  'gbc': 'gbc', 'gameboycolor': 'gbc',
  'gba': 'gba', 'gameboyadvance': 'gba',
  'nds': 'nds', 'ds': 'nds', 'nintendods': 'nds',
  'n64': 'n64', 'nintendo64': 'n64',
  'md': 'md', 'megadrive': 'md', 'genesis': 'md', 'segagenesis': 'md',
  'sms': 'sms', 'mastersystem': 'sms', 'segamastersystem': 'sms',
  'gg': 'gg', 'gamegear': 'gg',
  'segacd': 'segacd', 'megacd': 'segacd',
  'sega32x': 'sega32x', '32x': 'sega32x',
  'saturn': 'saturn', 'segasaturn': 'saturn',
  'dreamcast': 'dreamcast', 'dc': 'dreamcast',
  'ps1': 'ps1', 'psx': 'ps1', 'playstation': 'ps1',
  'playstation1': 'ps1', 'psone': 'ps1',
  'psp': 'psp', 'playstationportable': 'psp',
  'pce': 'pce', 'pcengine': 'pce', 'turbografx16': 'pce',
  'turbografx': 'pce',
  'atari2600': 'atari2600', '2600': 'atari2600',
  'atari7800': 'atari7800', '7800': 'atari7800',
  'lynx': 'lynx', 'atarilynx': 'lynx',
  'ws': 'ws', 'wonderswan': 'ws',
  'ngp': 'ngp', 'neogeopocket': 'ngp',
  'vb': 'vb', 'virtualboy': 'vb',
  'coleco': 'coleco', 'colecovision': 'coleco',
  'vectrex': 'vectrex',
  'arcade': 'arcade', 'mame': 'arcade', 'fbneo': 'arcade',
  'fliperama': 'arcade',
};

/// Console conhecido pelo nome da pasta, ou null se for uma
/// pasta qualquer (vira console próprio com o nome da pasta).
GameSystem? systemForFolderName(String folder) {
  final id = _folderAliases[_normalizeFolder(folder)];
  return id == null ? null : systemById(id);
}

/// Id gravado no banco para console criado a partir de uma pasta
/// qualquer dentro da pasta principal de ROMs.
String folderSystemId(String folder) => 'folder:$folder';

bool isFolderSystem(String id) => id.startsWith('folder:');

String folderSystemName(String id) =>
    isFolderSystem(id) ? id.substring('folder:'.length) : id;

/// Nome de exibição de qualquer id de console (conhecido ou pasta).
String displaySystemName(String id) =>
    systemById(id)?.name ?? folderSystemName(id);

const _folderColors = [
  0xFF6C5CE7, 0xFF00B894, 0xFFE17055, 0xFF0984E3, 0xFFE84393,
  0xFFF39C12, 0xFF16A085, 0xFF8E44AD, 0xFFD63031, 0xFF2E86DE,
];

int _folderColor(String name) {
  var h = 0;
  for (final c in name.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _folderColors[h % _folderColors.length];
}

/// Console de um jogo da biblioteca, nunca null: conhecido pelo
/// id; pasta qualquer vira console com o nome da pasta e, se a
/// extensão for conhecida, herda o núcleo dela (senão core vazio
/// = não dá pra saber como jogar, e quem chama avisa).
GameSystem systemForGame(String systemId, String path) {
  final known = systemById(systemId);
  if (known != null) return known;
  final name = folderSystemName(systemId);
  final inferred = systemForExtension(path);
  return GameSystem(systemId, name, inferred?.core ?? '',
      inferred?.extensions ?? const [], _folderColor(name));
}

GameSystem? systemForExtension(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return null;
  final ext = name.substring(dot + 1).toLowerCase();
  for (final s in systems) {
    if (s.extensions.contains(ext)) return s;
  }
  return null;
}

/// Descobre o console de um arquivo.
///
/// Com [root] (pasta principal de ROMs): arquivo dentro de uma
/// subpasta pertence a ela — pasta de console conhecido (SNES e
/// variações) mapeia pro console certo; pasta qualquer vira um
/// console próprio com o nome da pasta. Arquivo solto na raiz
/// continua sendo reconhecido pela extensão.
///
/// Sem [root]: comportamento antigo, pela extensão (com a dica
/// da pasta pai para extensões genéricas de CD).
GameSystem? systemForFile(String path, {String? root}) {
  if (root != null) {
    final normRoot = root.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final normPath = path.replaceAll('\\', '/');
    if (normPath.startsWith('$normRoot/')) {
      final rel = normPath.substring(normRoot.length + 1);
      final parts = rel.split('/');
      if (parts.length >= 2) {
        final folder = parts.first;
        final known = systemForFolderName(folder);
        if (known != null) return known;
        if (!isLikelyGameFile(path)) return null;
        return systemForGame(folderSystemId(folder), path);
      }
      return systemForExtension(path);
    }
  }
  final ext = path.split('.').last.toLowerCase();
  if (_cdExtensions.contains(ext)) {
    final parts = path.split(RegExp(r'[\\/]'));
    if (parts.length >= 2) {
      final known = systemForFolderName(parts[parts.length - 2]);
      if (known != null) return known;
    }
  }
  return systemForExtension(path);
}

String cleanTitle(String path) {
  var n = path.split(RegExp(r'[\\/]')).last;
  if (n.contains('.')) n = n.substring(0, n.lastIndexOf('.'));
  n = n.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '').replaceAll('_', ' ').trim();
  return n.isEmpty ? path : n;
}
