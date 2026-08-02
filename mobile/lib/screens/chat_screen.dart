import 'dart:async';

import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../models/chat_message.dart';
import '../services/api_service.dart';
import '../services/socket_service.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.currentUserId,
    required this.user,
    required this.api,
    required this.socket,
  });

  final int currentUserId;
  final AppUser user;
  final ApiService api;
  final SocketService socket;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription<ChatMessage>? _messageSub;
  StreamSubscription<PresenceUpdate>? _presenceSub;
  List<ChatMessage> _messages = [];
  late AppUser _user;
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _user = widget.user;
    _messageSub = widget.socket.messages.listen((message) {
      final belongs = (message.senderId == widget.currentUserId &&
              message.receiverId == _user.id) ||
          (message.senderId == _user.id &&
              message.receiverId == widget.currentUserId);
      if (!belongs || _messages.any((item) => item.id == message.id)) return;
      if (mounted) {
        setState(() => _messages.add(message));
        _scrollToBottom();
      }
    });
    _presenceSub = widget.socket.presence.listen((presence) {
      if (presence.userId != _user.id || !mounted) return;
      setState(() {
        _user = _user.copyWith(
          online: presence.online,
          lastSeen: presence.lastSeen,
          clearLastSeen: presence.online,
        );
      });
    });
    _loadMessages();
  }

  @override
  void dispose() {
    _messageSub?.cancel();
    _presenceSub?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadMessages() async {
    try {
      final messages = await widget.api.messages(_user.id);
      if (mounted) setState(() => _messages = messages);
      _scrollToBottom();
    } catch (error) {
      _show(error is ApiException ? error.message : error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      if (widget.socket.isConnected) {
        await widget.socket.sendMessage(receiverId: _user.id, body: body);
      } else {
        final sent = await widget.api.sendMessage(receiverId: _user.id, body: body);
        if (!_messages.any((item) => item.id == sent.id) && mounted) {
          setState(() => _messages.add(sent));
        }
      }
      _text.clear();
      _scrollToBottom();
    } catch (error) {
      _show(error is ApiException
          ? error.message
          : error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String _status() {
    if (_user.online) return 'Online';
    final seen = _user.lastSeen;
    if (seen == null) return 'Offline';
    final diff = DateTime.now().difference(seen);
    if (diff.inMinutes < 1) return 'Offline just now';
    if (diff.inHours < 1) return 'Offline ${diff.inMinutes}m ago';
    if (diff.inDays < 1) return 'Offline ${diff.inHours}h ago';
    return 'Offline ${diff.inDays}d ago';
  }

  String _time(DateTime value) {
    final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
    final minute = value.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${value.hour >= 12 ? 'PM' : 'AM'}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(child: Text(_user.username[0].toUpperCase())),
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: _user.online ? Colors.green : Colors.grey,
                      shape: BoxShape.circle,
                      border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_user.username, style: const TextStyle(fontSize: 17)),
                Text(_status(), style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? const Center(child: Text('Send the first message.'))
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final message = _messages[index];
                          final mine = message.senderId == widget.currentUserId;
                          return Align(
                            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              constraints: BoxConstraints(
                                maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                              ),
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.fromLTRB(14, 10, 14, 7),
                              decoration: BoxDecoration(
                                color: mine
                                    ? Theme.of(context).colorScheme.primaryContainer
                                    : Theme.of(context).colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(message.body),
                                  const SizedBox(height: 3),
                                  Text(
                                    _time(message.createdAt),
                                    style: Theme.of(context).textTheme.labelSmall,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Message',
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
