class Game {
  final int id;
  final String title, path, system;
  final bool favorite;
  final int? lastPlayed;

  /// null = ainda não tentou buscar; '' = tentou e não achou; senão, caminho da imagem.
  final String? cover;

  const Game(this.id, this.title, this.path, this.system, this.favorite, this.lastPlayed, this.cover);

  factory Game.fromMap(Map<String, Object?> m) => Game(
      m['id'] as int,
      m['title'] as String,
      m['path'] as String,
      m['system'] as String,
      (m['favorite'] as int) == 1,
      m['last_played'] as int?,
      m['cover'] as String?);

  bool get hasCover => cover != null && cover!.isNotEmpty;
}