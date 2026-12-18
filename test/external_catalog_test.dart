import 'package:flutter_test/flutter_test.dart';
import 'package:fliperama_livre/services/external_catalog_service.dart';

void main() {
  test('lê catalogo.json no formato combinado', () {
    final c = ExternalCatalogService.parseCatalog(
      '''
      {
        "zip": "jogos.zip",
        "jogos": [
          {
            "nome": "Jogo Exemplo",
            "console": "gba",
            "arquivo": "Jogo Exemplo.gba",
            "autor": "Autora Exemplo",
            "licenca": "MIT",
            "descricao": "Um exemplo.",
            "tamanho": 1234,
            "capa": "Example Game (USA)"
          },
          {"nome": "Sem Licença", "console": "nes", "autor": "Alguém"},
          {"nome": "Console Errado", "console": "xyz", "autor": "A", "licenca": "MIT"}
        ]
      }
      ''',
      zipUrl: 'https://example.invalid/jogos.zip',
      zipName: 'jogos.zip',
    );
    expect(c.games.length, 2);
    expect(c.games.first.title, 'Jogo Exemplo');
    expect(c.games.first.fileName, 'Jogo Exemplo.gba');
    expect(c.games.first.author, 'Autora Exemplo');
    expect(c.games.first.coverName, 'Example Game (USA)');
    // Sem licença agora entra (a licença é opcional).
    expect(c.games.last.title, 'Sem Licença');
    expect(c.games.last.license, '');
    // Só o console desconhecido é ignorado.
    expect(c.skipped, 1);
  });

  test('sem campo arquivo, usa o nome do jogo', () {
    final c = ExternalCatalogService.parseCatalog(
      '{"jogos": [{"nome": "Meu Jogo", "console": "gb", '
      '"autor": "Eu", "licenca": "GPL-3.0-or-later"}]}',
      zipUrl: 'https://example.invalid/jogos.zip',
      zipName: 'jogos.zip',
    );
    expect(c.games.single.fileName, 'Meu Jogo');
  });

  test('json inválido dá erro claro', () {
    expect(
      () => ExternalCatalogService.parseCatalog('não é json',
          zipUrl: 'x', zipName: 'jogos.zip'),
      throwsA(isA<String>()),
    );
  });
}