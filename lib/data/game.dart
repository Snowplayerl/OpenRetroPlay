class Game {
  final int id;
  final String title, path, system;
  final bool favorite;
  final int? lastPlayed;
  const Game(this.id, this.title, this.path, this.system, this.favorite, this.lastPlayed);
  factory Game.fromMap(Map<String, Object?> m) => Game(m['id'] as int, m['title'] as String,
      m['path'] as String, m['system'] as String, (m['favorite'] as int) == 1, m['last_played'] as int?);
}