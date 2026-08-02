import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../models/chat_message.dart';

class PresenceUpdate {
  const PresenceUpdate({
    required this.userId,
    required this.online,
    this.lastSeen,
  });

  final int userId;
  final bool online;
  final DateTime? lastSeen;
}

class SocketService {
  SocketService({required this.serverUrl, required this.token});

  final String serverUrl;
  final String token;
  io.Socket? _socket;

  final _messages = StreamController<ChatMessage>.broadcast();
  final _presence = StreamController<PresenceUpdate>.broadcast();
  final _connection = StreamController<bool>.broadcast();

  Stream<ChatMessage> get messages => _messages.stream;
  Stream<PresenceUpdate> get presence => _presence.stream;
  Stream<bool> get connection => _connection.stream;
  bool get isConnected => _socket?.connected ?? false;

  void connect() {
    if (_socket != null) return;
    final url = serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final socket = io.io(
      url,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .enableReconnection()
          .setReconnectionAttempts(999999)
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(10000)
          .enableForceNew()
          .setAuth({'token': token})
          .build(),
    );
    _socket = socket;

    socket.onConnect((_) => _connection.add(true));
    socket.onDisconnect((_) => _connection.add(false));
    socket.onConnectError((_) => _connection.add(false));
    socket.onError((_) => _connection.add(false));

    socket.on('message:new', (data) {
      if (data is Map) {
        _messages.add(ChatMessage.fromJson(Map<String, dynamic>.from(data)));
      }
    });

    socket.on('presence:update', (data) {
      if (data is! Map) return;
      final map = Map<String, dynamic>.from(data);
      _presence.add(
        PresenceUpdate(
          userId: map['user_id'] as int,
          online: map['online'] as bool? ?? false,
          lastSeen: map['last_seen'] == null
              ? null
              : DateTime.tryParse(map['last_seen'] as String)?.toLocal(),
        ),
      );
    });

    socket.connect();
  }

  Future<void> sendMessage({
    required int receiverId,
    required String body,
  }) async {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      throw StateError('Not connected to real-time chat.');
    }
    final completer = Completer<void>();
    socket.emitWithAck(
      'message:send',
      {'receiver_id': receiverId, 'body': body},
      ack: (response) {
        if (response is Map && response['ok'] == true) {
          completer.complete();
        } else {
          final message = response is Map
              ? response['error']?.toString()
              : 'Could not send message.';
          completer.completeError(StateError(message ?? 'Could not send message.'));
        }
      },
    );
    return completer.future.timeout(const Duration(seconds: 15));
  }

  void dispose() {
    _socket?.dispose();
    _socket = null;
    _messages.close();
    _presence.close();
    _connection.close();
  }
}
