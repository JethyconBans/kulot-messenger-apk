import 'dart:async';

import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../models/chat_message.dart';
import '../services/api_service.dart';
import '../services/session_store.dart';
import '../services/socket_service.dart';
import 'chat_screen.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.session});

  final SessionData session;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ApiService _api;
  late final SocketService _socket;
  StreamSubscription<PresenceUpdate>? _presenceSub;
  StreamSubscription<ChatMessage>? _messageSub;
  StreamSubscription<bool>? _connectionSub;

  List<AppUser> _users = [];
  final Map<int, int> _unread = {};
  bool _loading = true;
  bool _connected = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _api = ApiService(serverUrl: widget.session.serverUrl, token: widget.session.token);
    _socket = SocketService(serverUrl: widget.session.serverUrl, token: widget.session.token);
    _presenceSub = _socket.presence.listen(_applyPresence);
    _messageSub = _socket.messages.listen(_receiveMessage);
    _connectionSub = _socket.connection.listen((connected) {
      if (mounted) setState(() => _connected = connected);
    });
    _socket.connect();
    _loadUsers();
  }

  @override
  void dispose() {
    _presenceSub?.cancel();
    _messageSub?.cancel();
    _connectionSub?.cancel();
    _socket.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final users = await _api.users();
      if (mounted) setState(() => _users = users);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is ApiException ? error.message : error.toString());
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyPresence(PresenceUpdate update) {
    final index = _users.indexWhere((user) => user.id == update.userId);
    if (index == -1 || !mounted) return;
    setState(() {
      _users[index] = _users[index].copyWith(
        online: update.online,
        lastSeen: update.lastSeen,
        clearLastSeen: update.online,
      );
    });
  }

  void _receiveMessage(ChatMessage message) {
    if (message.receiverId != widget.session.userId || !mounted) return;
    setState(() {
      _unread[message.senderId] = (_unread[message.senderId] ?? 0) + 1;
    });
  }

  Future<void> _openChat(AppUser user) async {
    setState(() => _unread.remove(user.id));
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          currentUserId: widget.session.userId,
          user: user,
          api: _api,
          socket: _socket,
        ),
      ),
    );
    await _loadUsers();
  }

  Future<void> _logout() async {
    try {
      await _api.logout();
    } catch (_) {
      // Local logout must still work when the phone has no internet.
    }
    await SessionStore.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  String _status(AppUser user) {
    if (user.online) return 'Online';
    final lastSeen = user.lastSeen;
    if (lastSeen == null) return 'Offline';
    final difference = DateTime.now().difference(lastSeen);
    if (difference.inMinutes < 1) return 'Offline just now';
    if (difference.inHours < 1) return 'Offline ${difference.inMinutes}m ago';
    if (difference.inDays < 1) return 'Offline ${difference.inHours}h ago';
    return 'Offline ${difference.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Chats'),
            Text(
              _connected ? 'Connected' : 'Connecting…',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        actions: [
          IconButton(onPressed: _loadUsers, icon: const Icon(Icons.refresh)),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'logout') _logout();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'logout', child: Text('Logout')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadUsers,
        child: _body(),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          const Icon(Icons.cloud_off, size: 56),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Center(child: FilledButton(onPressed: _loadUsers, child: const Text('Retry'))),
        ],
      );
    }
    if (_users.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 130),
          Icon(Icons.people_outline, size: 60),
          SizedBox(height: 12),
          Text(
            'No other users yet.\nRegister another account on another phone.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    return ListView.separated(
      itemCount: _users.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 76),
      itemBuilder: (context, index) {
        final user = _users[index];
        final unread = _unread[user.id] ?? 0;
        return ListTile(
          onTap: () => _openChat(user),
          leading: Stack(
            clipBehavior: Clip.none,
            children: [
              CircleAvatar(
                radius: 25,
                child: Text(user.username.substring(0, 1).toUpperCase()),
              ),
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    color: user.online ? Colors.green : Colors.grey,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      width: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
          title: Text(user.username, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(_status(user)),
          trailing: unread > 0
              ? Badge(label: Text(unread > 99 ? '99+' : '$unread'))
              : const Icon(Icons.chevron_right),
        );
      },
    );
  }
}
