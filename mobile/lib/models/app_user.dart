class AppUser {
  const AppUser({
    required this.id,
    required this.username,
    required this.online,
    this.lastSeen,
  });

  final int id;
  final String username;
  final bool online;
  final DateTime? lastSeen;

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id'] as int,
      username: json['username'] as String,
      online: json['online'] as bool? ?? false,
      lastSeen: json['last_seen'] == null
          ? null
          : DateTime.tryParse(json['last_seen'] as String)?.toLocal(),
    );
  }

  AppUser copyWith({bool? online, DateTime? lastSeen, bool clearLastSeen = false}) {
    return AppUser(
      id: id,
      username: username,
      online: online ?? this.online,
      lastSeen: clearLastSeen ? null : (lastSeen ?? this.lastSeen),
    );
  }
}
