/// Catálogo curado de homebrew/freeware com permissão verificada.
///
/// Regras: só entra jogo com licença/permissão de distribuição
/// gratuita comprovada na página do autor (link em [licenseUrl]).
/// Nada de ROM comercial, hack ROM ou BIOS. O download é direto da
/// fonte do autor (ex.: GitHub Releases dele), sem cadastro.
class HomebrewGame {
  final String id;
  final String title;
  final String system; // id em systems.dart
  final String author;
  final String license;
  final String licenseUrl; // página da permissão/licença
  final String pageUrl; // página original do jogo
  final String downloadUrl; // download direto estável do autor
  final String fileName; // nome do arquivo baixado
  final int sizeBytes; // 0 = desconhecido
  final String? sha256; // hash esperado, quando conhecido
  final String description;

  /// Nome oficial para buscar a capa no Libretro, quando o nome
  /// local do arquivo/jogo difere dele (ex.: tradução pt-BR).
  final String? coverName;

  const HomebrewGame({
    required this.id,
    required this.title,
    required this.system,
    required this.author,
    required this.license,
    required this.licenseUrl,
    required this.pageUrl,
    required this.downloadUrl,
    required this.fileName,
    this.sizeBytes = 0,
    this.sha256,
    this.description = '',
    this.coverName,
  });
}

const homebrewCatalog = <HomebrewGame>[
  HomebrewGame(
    id: '2048-gb',
    title: '2048',
    system: 'gb',
    author: 'Wyatt Ferguson',
    license: 'MIT',
    licenseUrl: 'https://github.com/wyattferguson/2048-gb/blob/main/LICENSE',
    pageUrl: 'https://github.com/wyattferguson/2048-gb',
    downloadUrl: 'https://github.com/wyattferguson/2048-gb/releases/download/v1.1/2048.gb',
    fileName: '2048.gb',
    sizeBytes: 32768,
    sha256: 'b8b0ab5dc8159dcd83680a2796010ecf9fc8c94c2cfb9cd3ff30c1998d790aa5',
    description: 'O quebra-cabeça 2048 no Game Boy: junte os blocos até chegar no 2048.',
  ),
  HomebrewGame(
    id: 'rhythm-land',
    title: 'Rhythm Land',
    system: 'gb',
    author: 'martendo e Adrian-kwok',
    license: 'MIT',
    licenseUrl: 'https://martendo.itch.io/rhythm-land',
    pageUrl: 'https://martendo.itch.io/rhythm-land',
    downloadUrl: 'https://github.com/sinusoid-studios/rhythm-land/releases/download/v1.0.1/rhythm-land.gb',
    fileName: 'rhythm-land.gb',
    sizeBytes: 131072,
    sha256: '820b4e543bc1afb80b66be81aca64f429e97c8c0f4b5377350353788381ab160',
    description: 'Minijogos de ritmo no Game Boy. O autor avisa que a versão atual ainda tem alguns bugs.',
  ),
  HomebrewGame(
    id: 'geometrix',
    title: 'Geometrix',
    system: 'gbc',
    author: 'Antonio Niño Díaz',
    license: 'GPL-3.0-or-later',
    licenseUrl: 'https://github.com/AntonioND/geometrix',
    pageUrl: 'https://github.com/AntonioND/geometrix',
    downloadUrl: 'https://raw.githubusercontent.com/AntonioND/geometrix/8f5467ec225e21d67b2e6621eabede70dc6cc8fa/geometrix.gbc',
    fileName: 'geometrix.gbc',
    sizeBytes: 32768,
    sha256: '56efdf82118e5faf22511c18dd1fc2ab8bc0c5e44cd634b8e06050ff08124586',
    description: 'Quebra-cabeça de formas geométricas para Game Boy Color.',
  ),
  HomebrewGame(
    id: 'ucity',
    title: 'µCity',
    system: 'gbc',
    author: 'Antonio Niño Díaz',
    license: 'GPL-3.0-or-later (mídia CC BY-SA 4.0)',
    licenseUrl: 'https://www.skylyrac.net/p/2018-01-31-ucity-v1-2/',
    pageUrl: 'https://www.skylyrac.net/p/2018-01-31-ucity-v1-2/',
    downloadUrl: 'https://github.com/AntonioND/ucity/releases/download/v1.3/ucity.gbc',
    fileName: 'ucity.gbc',
    sizeBytes: 131072,
    sha256: '9422ee2ca7b7ea1d46b58b2a429fff3f354dfd3e732dee1e7ae6220f148ce6e0',
    description: 'Construa e administre uma cidade no Game Boy Color, estilo SimCity.',
  ),
  HomebrewGame(
    id: 'file-fixers',
    title: 'File Fixers',
    system: 'nes',
    author: 'Wendel Scardua',
    license: 'MIT',
    licenseUrl: 'https://github.com/wendelscardua/file-fixers/blob/main/LICENSE',
    pageUrl: 'https://wendelscardua.itch.io/file-fixers',
    downloadUrl: 'https://github.com/wendelscardua/file-fixers/releases/download/0.1.0/file-fixers.nes',
    fileName: 'file-fixers.nes',
    sizeBytes: 81936,
    sha256: 'ba6c88a13bb63f180e5e542258c53e5676e3f1514898bfd16aba4da43c34cc34',
    description: 'Aventura brasileira de NES feita pelo Wendel Scardua.',
  ),
  HomebrewGame(
    id: 'gothicvania-demo',
    title: 'Gothicvania (demo)',
    system: 'snes',
    author: 'Tom D (arte de ansimuz, CC0)',
    license: 'MIT',
    licenseUrl: 'https://github.com/donth77/snes-homebrew',
    pageUrl: 'https://github.com/donth77/snes-homebrew',
    downloadUrl: 'https://github.com/donth77/snes-homebrew/releases/download/v1.0.0/gothicvania.sfc',
    fileName: 'gothicvania.sfc',
    sizeBytes: 524288,
    sha256: '11d32045c69839309490676fe2dd46e3385806f79c8dad279c2d1f4ffa6027df',
    description: 'Demo de um nível de plataforma gótica no Super Nintendo.',
  ),
  HomebrewGame(
    id: 'skyland',
    title: 'Skyland',
    system: 'gba',
    author: 'Evan Bowman',
    license: 'MPL-2.0',
    licenseUrl: 'https://github.com/evanbowman/skyland-beta',
    pageUrl: 'https://evanbowman.itch.io/skyland',
    downloadUrl: 'https://github.com/evanbowman/skyland-beta/releases/download/2026.12.15.0/Skyland.gba',
    fileName: 'Skyland.gba',
    sizeBytes: 26889560,
    sha256: '22b0391f5dd2bcf146a3081e365fb89061065090f95aca751c1daa4399f51bf3',
    description: 'Estratégia em tempo real com ilhas voadoras no GBA. Atenção: são ~26 MB de download.',
  ),
  HomebrewGame(
    id: 'miniplanets-remix',
    title: 'Miniplanets REMIX',
    system: 'md',
    author: 'Javier Degirolmo (Sik)',
    license: 'zlib',
    licenseUrl: 'https://github.com/sikthehedgehog/miniplanets',
    pageUrl: 'https://sik.itch.io/miniplanets',
    downloadUrl: 'https://raw.githubusercontent.com/sikthehedgehog/miniplanets/0ac9c395289cc5d0837c96d45e61a27300e8eebc/Miniplanets%20REMIX%20Ver%20(REV04).bin',
    fileName: 'Miniplanets REMIX.md',
    sizeBytes: 524288,
    sha256: 'e8aee1b9fedca87b638a7624709d7f6e1a2aff8a5222083346d1cd63963acbe7',
    description: 'Plataforma de gravidade maluca entre planetinhas, no Mega Drive.',
  ),
];
