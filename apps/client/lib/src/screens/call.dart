import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:provider/provider.dart';

import '../config.dart';
import '../store/chat_store.dart';

/// Voice call screen. Connects to LiveKit with a proxy-minted token;
/// ring/hangup signaling rides over Matrix custom events.
class CallScreen extends StatefulWidget {
  final String roomId;
  final bool isCaller;
  const CallScreen({super.key, required this.roomId, required this.isCaller});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  lk.Room? _room;
  String? _error;
  bool _micEnabled = true;
  bool _ending = false;
  int _joinedAt = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final store = context.read<ChatStore>();
    try {
      final t = await store.proxy.callToken(widget.roomId);
      final url = AppConfig.livekitUrlOverride.isNotEmpty
          ? AppConfig.livekitUrlOverride
          : (store.session.livekitUrl.isNotEmpty
              ? store.session.livekitUrl
              : t['url'] as String);
      final room = lk.Room();
      await room.connect(url, t['token'] as String);
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (widget.isCaller) {
        await store.sendCallSignal(widget.roomId, 'invite');
      }
      if (!mounted) {
        await room.disconnect();
        return;
      }
      setState(() {
        _room = room;
        _joinedAt = DateTime.now().millisecondsSinceEpoch;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _hangup({bool sendSignal = true}) async {
    if (_ending) return;
    _ending = true;
    final store = context.read<ChatStore>();
    if (sendSignal) {
      try {
        await store.sendCallSignal(widget.roomId, 'hangup');
      } catch (_) {}
    }
    try {
      await _room?.disconnect();
    } catch (_) {}
    if (mounted) Navigator.pop(context);
  }

  Future<void> _toggleMic() async {
    final lp = _room?.localParticipant;
    if (lp == null) return;
    _micEnabled = !_micEnabled;
    await lp.setMicrophoneEnabled(_micEnabled);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _room?.disconnect();
    _room?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ChatStore>();
    final room = store.client.getRoomById(widget.roomId);
    final title = room?.getLocalizedDisplayname() ?? 'Call';

    // Remote side hung up / declined after we joined -> end our side too.
    if (!_ending &&
        _joinedAt > 0 &&
        store.lastHangupRoomId == widget.roomId &&
        store.lastHangupTs > _joinedAt - 60 * 1000) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _hangup(sendSignal: false));
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0B1416),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 48),
            CircleAvatar(
              radius: 48,
              backgroundColor: Colors
                  .primaries[title.hashCode % Colors.primaries.length].shade300,
              child: Text(
                title.isNotEmpty ? title.characters.first.toUpperCase() : '?',
                style: const TextStyle(fontSize: 40, color: Colors.white),
              ),
            ),
            const SizedBox(height: 16),
            Text(title,
                style: const TextStyle(color: Colors.white, fontSize: 24)),
            const SizedBox(height: 8),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Call failed: $_error',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.redAccent)),
              )
            else if (_room == null)
              const Text('Connecting…',
                  style: TextStyle(color: Colors.white70))
            else
              ListenableBuilder(
                listenable: _room!,
                builder: (context, _) {
                  final remotes = _room!.remoteParticipants.length;
                  return Text(
                    remotes > 0
                        ? 'Connected · ${remotes + 1} on the call'
                        : (widget.isCaller ? 'Ringing…' : 'Waiting…'),
                    style: const TextStyle(color: Colors.white70),
                  );
                },
              ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FloatingActionButton(
                  heroTag: 'mic',
                  backgroundColor:
                      _micEnabled ? Colors.white24 : Colors.white,
                  onPressed: _toggleMic,
                  child: Icon(_micEnabled ? Icons.mic : Icons.mic_off,
                      color: _micEnabled ? Colors.white : Colors.black87),
                ),
                const SizedBox(width: 32),
                FloatingActionButton(
                  heroTag: 'hangup',
                  backgroundColor: Colors.red,
                  onPressed: () => _hangup(),
                  child: const Icon(Icons.call_end, color: Colors.white),
                ),
              ],
            ),
            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  }
}
