import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';

import '../../main.dart' show kBubbleMine, kChatBackground;
import '../store/chat_store.dart';
import 'call.dart';

class ChatScreen extends StatefulWidget {
  final String roomId;
  const ChatScreen({super.key, required this.roomId});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _inputCtrl = TextEditingController();
  Timeline? _timeline;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadTimeline();
  }

  Future<void> _loadTimeline() async {
    final store = context.read<ChatStore>();
    final room = store.client.getRoomById(widget.roomId);
    if (room == null) {
      setState(() => _error = 'Room not found');
      return;
    }
    try {
      final timeline = await room.getTimeline(
        onUpdate: () {
          if (mounted) setState(() {});
        },
      );
      if (!mounted) return;
      setState(() => _timeline = timeline);
      room.setReadMarker(
        timeline.events.isNotEmpty ? timeline.events.first.eventId : '',
      ).catchError((_) {});
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _timeline?.cancelSubscriptions();
    super.dispose();
  }

  Future<void> _send(Room room) async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    try {
      await room.sendTextEvent(text);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Send failed: $e')));
      }
    }
  }

  void _callPressed(ChatStore store) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider.value(
          value: store,
          child: CallScreen(roomId: widget.roomId, isCaller: true),
        ),
      ),
    );
  }

  bool _isDisplayable(Event ev) =>
      {EventTypes.Message, EventTypes.Encrypted, EventTypes.Sticker}
          .contains(ev.type) &&
      !ev.redacted;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ChatStore>();
    final room = store.client.getRoomById(widget.roomId);
    if (room == null || _error != null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(_error ?? 'Room not found')),
      );
    }

    // Newest-first, as the SDK timeline provides; rendered with reverse: true.
    final events =
        (_timeline?.events ?? const <Event>[]).where(_isDisplayable).toList();
    final title = room.getLocalizedDisplayname();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: Colors
                  .primaries[title.hashCode % Colors.primaries.length].shade300,
              child: Text(
                title.isNotEmpty ? title.characters.first.toUpperCase() : '?',
                style: const TextStyle(color: Colors.white),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17)),
                  Text(
                    room.encrypted
                        ? '🔒 End-to-end encrypted'
                        : '${room.summary.mJoinedMemberCount ?? 0} members',
                    style:
                        const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.call),
            onPressed: () => _callPressed(store),
          ),
        ],
      ),
      body: Container(
        color: kChatBackground,
        child: Column(
          children: [
            Expanded(
              child: _timeline == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      itemCount: events.length,
                      itemBuilder: (context, i) => _MessageBubble(
                        event: events[i],
                        isMine: events[i].senderId == store.myUserId,
                        showSender:
                            !room.isDirectChat && events[i].senderId != store.myUserId,
                        senderName:
                            store.nameFor(events[i].senderId, room: room),
                      ),
                    ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inputCtrl,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(room),
                        decoration: InputDecoration(
                          hintText: 'Message',
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FloatingActionButton(
                      mini: true,
                      onPressed: () => _send(room),
                      child: const Icon(Icons.send, size: 20),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final Event event;
  final bool isMine;
  final bool showSender;
  final String senderName;

  const _MessageBubble({
    required this.event,
    required this.isMine,
    required this.showSender,
    required this.senderName,
  });

  @override
  Widget build(BuildContext context) {
    final body = event.calcLocalizedBodyFallback(
      const MatrixDefaultLocalizations(),
      hideReply: true,
      hideEdit: true,
    );
    final sending = event.status.isSending;
    final failed = event.status.isError;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints:
            BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        decoration: BoxDecoration(
          color: isMine ? kBubbleMine : Colors.white,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 1,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showSender)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  senderName,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors
                        .primaries[senderName.hashCode % Colors.primaries.length]
                        .shade700,
                  ),
                ),
              ),
            Text(body, style: const TextStyle(fontSize: 15)),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  DateFormat('HH:mm').format(event.originServerTs),
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                ),
                if (isMine) ...[
                  const SizedBox(width: 3),
                  Icon(
                    failed
                        ? Icons.error_outline
                        : sending
                            ? Icons.access_time
                            : Icons.done,
                    size: 13,
                    color: failed ? Colors.red : Colors.grey.shade600,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
