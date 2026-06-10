import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';

import '../store/chat_store.dart';
import 'call.dart';
import 'chat.dart';
import 'new_chat.dart';

class HomeScreen extends StatefulWidget {
  final Future<void> Function() onLogout;
  const HomeScreen({super.key, required this.onLogout});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  ChatStore? _store;
  bool _callDialogOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = context.read<ChatStore>();
    if (_store != store) {
      _store?.removeListener(_onStoreChanged);
      _store = store..addListener(_onStoreChanged);
    }
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    final store = _store;
    final call = store?.incomingCall;
    if (store == null || call == null || _callDialogOpen || !mounted) return;
    _callDialogOpen = true;
    final callerName =
        store.nameFor(call.from, room: store.client.getRoomById(call.roomId));
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        icon: const Icon(Icons.phone_in_talk, color: Color(0xFF25D366), size: 40),
        title: Text('$callerName is calling'),
        actions: [
          TextButton(
            onPressed: () {
              store.sendCallSignal(call.roomId, 'hangup').catchError((_) {});
              store.clearIncomingCall();
              Navigator.pop(dialogCtx);
            },
            child: const Text('Decline', style: TextStyle(color: Colors.red)),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.call),
            label: const Text('Accept'),
            onPressed: () {
              store.clearIncomingCall();
              Navigator.pop(dialogCtx);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ChangeNotifierProvider.value(
                    value: store,
                    child: CallScreen(roomId: call.roomId, isCaller: false),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    ).then((_) => _callDialogOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ChatStore>();
    final rooms = store.sortedRooms;

    return Scaffold(
      appBar: AppBar(
        title: const Text('SafeChat',
            style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'logout') await widget.onLogout();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                enabled: false,
                child: Text(store.session.phone,
                    style: const TextStyle(fontSize: 12)),
              ),
              const PopupMenuItem(value: 'logout', child: Text('Log out')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (store.syncError != null)
            MaterialBanner(
              backgroundColor: Colors.red.shade50,
              content: Text('Connection problem — retrying…',
                  style: TextStyle(color: Colors.red.shade900)),
              actions: const [SizedBox.shrink()],
            ),
          Expanded(
            child: !store.initialSyncDone
                ? const Center(child: CircularProgressIndicator())
                : rooms.isEmpty
                    ? const _EmptyState()
                    : ListView.separated(
                        itemCount: rooms.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, indent: 80),
                        itemBuilder: (context, i) => _ChatTile(room: rooms[i]),
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChangeNotifierProvider.value(
              value: store,
              child: const NewChatScreen(),
            ),
          ),
        ),
        child: const Icon(Icons.chat),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.forum_outlined, size: 64, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text('No chats yet', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Tap the button to message someone by phone number.'),
        ],
      ),
    );
  }
}

class _ChatTile extends StatelessWidget {
  final Room room;
  const _ChatTile({required this.room});

  static String _formatTime(DateTime t) {
    final now = DateTime.now();
    if (now.difference(t).inDays == 0 && t.day == now.day) {
      return DateFormat('HH:mm').format(t);
    }
    return DateFormat('MMM d').format(t);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<ChatStore>();
    final name = room.getLocalizedDisplayname();
    final last = room.lastEvent;
    final lastBody = last == null
        ? 'No messages yet'
        : last.calcLocalizedBodyFallback(const MatrixDefaultLocalizations(),
            hideReply: true, hideEdit: true);

    return ListTile(
      leading: CircleAvatar(
        radius: 26,
        backgroundColor:
            Colors.primaries[name.hashCode % Colors.primaries.length].shade300,
        child: Text(
          name.isNotEmpty ? name.characters.first.toUpperCase() : '?',
          style: const TextStyle(color: Colors.white, fontSize: 20),
        ),
      ),
      title: Text(name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        '${last != null && last.senderId == store.myUserId ? 'You: ' : ''}$lastBody',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (last != null)
            Text(_formatTime(last.originServerTs),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          if (room.notificationCount > 0)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF25D366),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('${room.notificationCount}',
                  style: const TextStyle(color: Colors.white, fontSize: 11)),
            ),
        ],
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChangeNotifierProvider.value(
            value: store,
            child: ChatScreen(roomId: room.id),
          ),
        ),
      ),
    );
  }
}
