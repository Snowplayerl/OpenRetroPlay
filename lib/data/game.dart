class Game {
  final int id;
  final String title, path, system;
  final bool favorite;
  final int? lastPlayed;

  /// null = ainda não tentou buscar; '' = tentou e não achou; senão, caminho da imagem.
  final String? cover;

  /// Capa escolhida manualmente (galeria ou capa de outro jogo).
  final bool coverManual;

  /// Segundos jogados estimados (tempo entre abrir o RetroArch e voltar).
  final int playSeconds;

  /// Tamanho do arquivo em bytes (0 = desconhecido). Usado p/ duplicados.
  final int fileSize;

  /// Apelido para buscar a capa no Libretro quando o nome do
  /// arquivo difere do oficial (ex.: ROM traduzida pt-BR).
  /// null = usa o nome do arquivo, como sempre.
  final String? coverName;

  /// Nome personalizado na biblioteca (não renomeia o arquivo).
  final String? customTitle;

  const Game(this.id, this.title, this.path, this.system, this.favorite,
      this.lastPlayed, this.cover,
      {this.coverManual = false, this.playSeconds = 0, this.fileSize = 0,
      this.coverName, this.customTitle});

  factory Game.fromMap(Map<String, Object?> m) => Game(
        m['id'] as int,
        m['title'] as String,
        m['path'] as String,
        m['system'] as String,
        (m['favorite'] as int) == 1,
        m['last_played'] as int?,
        m['cover'] as String?,
        coverManual: (m['cover_manual'] as int? ?? 0) == 1,
        playSeconds: m['play_seconds'] as int? ?? 0,
        fileSize: m['file_size'] as int? ?? 0,
        coverName: m['cover_name'] as String?,
        customTitle: m['custom_title'] as String?,
      );

  String get displayTitle =>
      (customTitle == null || customTitle!.trim().isEmpty) ? title : customTitle!.trim();

  bool get hasCover => cover != null && cover!.isNotEmpty;

  String get playTimeLabel {
    if (playSeconds < 60) return 'menos de 1 min';
    final h = playSeconds ~/ 3600;
    final min = (playSeconds % 3600) ~/ 60;
    if (h == 0) return '$min min';
    return min == 0 ? '${h}h' : '${h}h ${min}min';
  }
}
