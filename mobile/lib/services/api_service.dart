import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/app_user.dart';
import '../models/chat_message.dart';
import 'session_store.dart';

class ApiException implements Exception {
  const ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ApiService {
  ApiService({required this.serverUrl, this.token});

  final String serverUrl;
  final String? token;

  String get _base => serverUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<Map<String, dynamic>> _decode(http.Response response) async {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw const ApiException('The server returned an invalid response.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(data['error']?.toString() ?? 'Request failed.');
    }
    return data;
  }

  Future<T> _network<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on TimeoutException {
      throw const ApiException('The server took too long to respond.');
    } on SocketException {
      throw const ApiException('No internet connection or the server is offline.');
    } on http.ClientException {
      throw const ApiException('Cannot connect to the messenger server.');
    }
  }

  Future<SessionData> authenticate({
    required bool register,
    required String username,
    required String password,
  }) {
    return _network(() async {
      final response = await http
          .post(
            Uri.parse('$_base/api/${register ? 'register' : 'login'}'),
            headers: _headers,
            body: jsonEncode({'username': username, 'password': password}),
          )
          .timeout(const Duration(seconds: 20));
      final data = await _decode(response);
      final user = data['user'] as Map<String, dynamic>;
      return SessionData(
        serverUrl: _base,
        token: data['token'] as String,
        userId: user['id'] as int,
        username: user['username'] as String,
      );
    });
  }

  Future<List<AppUser>> users({String search = ''}) {
    return _network(() async {
      final uri = Uri.parse('$_base/api/users').replace(
        queryParameters: search.trim().isEmpty ? null : {'search': search.trim()},
      );
      final response = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 20));
      final data = await _decode(response);
      return (data['users'] as List<dynamic>)
          .map((item) => AppUser.fromJson(item as Map<String, dynamic>))
          .toList();
    });
  }

  Future<List<ChatMessage>> messages(int otherUserId) {
    return _network(() async {
      final response = await http
          .get(Uri.parse('$_base/api/messages/$otherUserId'), headers: _headers)
          .timeout(const Duration(seconds: 20));
      final data = await _decode(response);
      return (data['messages'] as List<dynamic>)
          .map((item) => ChatMessage.fromJson(item as Map<String, dynamic>))
          .toList();
    });
  }

  Future<ChatMessage> sendMessage({
    required int receiverId,
    required String body,
  }) {
    return _network(() async {
      final response = await http
          .post(
            Uri.parse('$_base/api/messages'),
            headers: _headers,
            body: jsonEncode({'receiver_id': receiverId, 'body': body}),
          )
          .timeout(const Duration(seconds: 20));
      final data = await _decode(response);
      return ChatMessage.fromJson(data['message'] as Map<String, dynamic>);
    });
  }

  Future<void> logout() {
    return _network(() async {
      await http
          .post(Uri.parse('$_base/api/logout'), headers: _headers)
          .timeout(const Duration(seconds: 10));
    });
  }
}
