import 'package:flutter_test/flutter_test.dart';
import 'package:fliperama_livre/data/systems.dart';

void main() {
  test('reconhece consoles pela extensão', () {
    expect(systemForFile('/roms/Jogo.SFC')?.id, 'snes');
    expect(systemForFile('a/b/c.gba')?.id, 'gba');
    expect(systemForFile('x.nes')?.id, 'nes');
    expect(systemForFile('x.txt'), isNull);
  });
  test('limpa título', () {
    expect(cleanTitle('/r/Super_Game (USA) [!].sfc'), 'Super Game');
    expect(cleanTitle(r'C:\roms\Zelda.gb'), 'Zelda');
  });
  test('todos os consoles pedidos existem', () {
    expect(systems.length, 12);
  });
}