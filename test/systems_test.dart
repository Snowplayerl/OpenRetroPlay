import 'package:flutter_test/flutter_test.dart';
import 'package:fliperama_livre/data/systems.dart';

void main() {
  test('reconhece consoles pela extensão', () {
    expect(systemForFile('/roms/Jogo.SFC')?.id, 'snes');
    expect(systemForFile('a/b/c.gba')?.id, 'gba');
    expect(systemForFile('x.nes')?.id, 'nes');
    expect(systemForFile('x.txt'), isNull);
    expect(systemForFile('x.gg')?.id, 'gg');
    expect(systemForFile('x.a26')?.id, 'atari2600');
    expect(systemForFile('x.pce')?.id, 'pce');
    // CD: a subpasta manda na extensão genérica.
    expect(systemForFile('/roms/Sega Saturn/Jogo.chd')?.id, 'saturn');
    expect(systemForFile('/roms/Sega CD/Jogo.cue')?.id, 'segacd');
    expect(systemForFile('/roms/PlayStation/Jogo.chd')?.id, 'ps1');
  });
  test('limpa título', () {
    expect(cleanTitle('/r/Super_Game (USA) [!].sfc'), 'Super Game');
    expect(cleanTitle(r'C:\roms\Zelda.gb'), 'Zelda');
  });
  test('pasta de console conhecido mapeia pro console certo', () {
    const root = '/storage/emulated/0/OpenRetroPlay/ROMs';
    expect(systemForFile('$root/SNES/Jogo.sfc', root: root)?.id, 'snes');
    expect(systemForFile('$root/Super Nintendo/Jogo.smc', root: root)?.id, 'snes');
    expect(systemForFile('$root/Super Famicom/Jogo.zip', root: root)?.id, 'snes');
    expect(systemForFile('$root/Game Boy Advance/Jogo.gba', root: root)?.id, 'gba');
    // Arquivo solto na raiz continua pela extensão.
    expect(systemForFile('$root/Jogo.sfc', root: root)?.id, 'snes');
    expect(systemForFile('$root/Jogo.txt', root: root), isNull);
  });
  test('pasta qualquer vira console com o nome da pasta', () {
    const root = '/roms';
    final s = systemForFile('$root/Meus Favoritos/Jogo.sfc', root: root);
    expect(s?.id, 'folder:Meus Favoritos');
    expect(s?.name, 'Meus Favoritos');
    // Extensão conhecida herda o núcleo pra conseguir jogar.
    expect(s?.core, 'snes9x');
    // Extensão desconhecida: entra, mas sem núcleo conhecido.
    final u = systemForFile('$root/Outro Console/Jogo.xyz', root: root);
    expect(u?.name, 'Outro Console');
    expect(u?.core, '');
    // Save/imagem dentro da pasta não vira jogo.
    expect(systemForFile('$root/Meus Favoritos/Jogo.sav', root: root), isNull);
    expect(isLikelyGameFile('$root/Meus Favoritos/capa.png'), isFalse);
    // Subpasta dentro da pasta-console continua nela.
    expect(systemForFile('$root/Meus Favoritos/rpg/Jogo.sfc', root: root)?.id,
        'folder:Meus Favoritos');
    expect(displaySystemName('folder:Meus Favoritos'), 'Meus Favoritos');
    expect(systemForGame('folder:X', '/roms/X/Jogo.gba').core, 'mgba');
  });
  test('todos os consoles pedidos existem', () {
    expect(systems.length, 26);
  });
}