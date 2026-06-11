import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  bool _recoveryDialogOpen = false;
  bool _restoreDialogOpen = false;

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
    if (store == null || !mounted) return;

    // One-time "save your recovery key" moment after a fresh account's
    // crypto bootstrap.
    final recoveryKey = store.newRecoveryKey;
    if (recoveryKey != null && !_recoveryDialogOpen) {
      _recoveryDialogOpen = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) => AlertDialog(
          icon: const Icon(Icons.key, color: Color(0xFF128C7E), size: 40),
          title: const Text('Your recovery key'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This key restores your encrypted chat history if you ever '
                'log in on a new device. Save it somewhere safe — it is '
                'shown only once.',
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  recoveryKey,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.copy),
              label: const Text('Copy'),
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: recoveryKey)),
            ),
            FilledButton(
              onPressed: () {
                store.ackRecoveryKey();
                Navigator.pop(dialogCtx);
              },
              child: const Text('I saved it'),
            ),
          ],
        ),
      ).then((_) => _recoveryDialogOpen = false);
      return;
    }

    final call = store.incomingCall;
    if (call == null || _callDialogOpen) return;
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

  void _showCouponDialog(ChatStore store) {
    final codeCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Enter coupon code'),
        content: TextField(
          controller: codeCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Coupon code',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await store.proxy.redeemCoupon(codeCtrl.text);
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                messenger.showSnackBar(const SnackBar(
                    content: Text('Coupon accepted — SafeChat is free for you!')));
              } catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('$e')));
              }
            },
            child: const Text('Redeem'),
          ),
        ],
      ),
    );
  }

  void _showRestoreDialog(ChatStore store) {
    if (_restoreDialogOpen) return;
    _restoreDialogOpen = true;
    final keyCtrl = TextEditingController();
    String? error;
    bool busy = false;
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: const Text('Restore encrypted history'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Enter the recovery key you saved when you first '
                  'set up SafeChat.'),
              const SizedBox(height: 12),
              TextField(
                controller: keyCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Recovery key',
                  border: const OutlineInputBorder(),
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setDialogState(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        await store.restoreKeys(keyCtrl.text);
                        if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          error = 'Invalid key: $e';
                        });
                      }
                    },
              child: Text(busy ? 'Unlocking…' : 'Unlock'),
            ),
          ],
        ),
      ),
    ).then((_) => _restoreDialogOpen = false);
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
              if (v == 'coupon') _showCouponDialog(store);
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                enabled: false,
                child: Text(store.session.phone,
                    style: const TextStyle(fontSize: 12)),
              ),
              const PopupMenuItem(
                  value: 'coupon', child: Text('Enter coupon code')),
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
          if (store.needsKeyRestore)
            MaterialBanner(
              backgroundColor: Colors.amber.shade50,
              leading: const Icon(Icons.lock_clock, color: Colors.amber),
              content: const Text(
                  'New device: enter your recovery key to unlock your '
                  'encrypted chat history.'),
              actions: [
                TextButton(
                  onPressed: () => _showRestoreDialog(store),
                  child: const Text('Restore'),
                ),
              ],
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
