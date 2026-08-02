import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

class SessionData {
  const SessionData({
    required this.serverUrl,
    required this.token,
    required this.userId,
    required this.username,
  });

  final String serverUrl;
  final String token;
  final int userId;
  final String username;
}

class SessionStore {
  static const _serverKey = 'server_url';
  static const _tokenKey = 'token';
  static const _userIdKey = 'user_id';
  static const _usernameKey = 'username';

  static Future<SessionData?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenKey);
    final userId = prefs.getInt(_userIdKey);
    final username = prefs.getString(_usernameKey);
    final savedServer = prefs.getString(_serverKey);
    final configuredServer = AppConfig.normalizedApiUrl;

    if (token == null || userId == null || username == null || savedServer == null) {
      return null;
    }

    // A token belongs to one backend. Log out automatically after changing API_URL.
    if (savedServer != configuredServer) {
      await clear();
      return null;
    }

    return SessionData(
      serverUrl: configuredServer,
      token: token,
      userId: userId,
      username: username,
    );
  }

  static Future<void> save(SessionData session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverKey, session.serverUrl);
    await prefs.setString(_tokenKey, session.token);
    await prefs.setInt(_userIdKey, session.userId);
    await prefs.setString(_usernameKey, session.username);
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_serverKey);
    await prefs.remove(_tokenKey);
    await prefs.remove(_userIdKey);
    await prefs.remove(_usernameKey);
  }
}
