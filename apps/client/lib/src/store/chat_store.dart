import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart' hide Contact;

import '../api/proxy_api.dart';
import '../models.dart';
import '../security.dart';
import '../session.dart';

/// App-wide state on top of the matrix SDK client: room list change
/// notifications, contact cache, call signaling, discovery-driven DM/group
/// creation. Message timelines are handled per-screen via [Room.getTimeline].
class ChatStore extends ChangeNotifier {
  final Session session;
  final Client client;
  final ProxyApi proxy;

  final List<Contact> contacts = [];

  /// Call signaling state (ring events ride over Matrix as custom events).
  IncomingCall? incomingCall;
  String? lastHangupRoomId;
  int lastHangupTs = 0;

  String? syncError;

  /// E2EE identity state. [newRecoveryKey] is set exactly once right after a
  /// fresh account's crypto bootstrap — the UI must show it and call
  /// [ackRecoveryKey]. [needsKeyRestore] means this is a new device for an
  /// existing account and old history stays locked until the user enters
  /// their recovery key.
  String? newRecoveryKey;
  bool needsKeyRestore = false;
  bool _securityChecked = false;

  StreamSubscription<SyncUpdate>? _syncSub;
  StreamSubscription<SyncStatusUpdate>? _statusSub;

  ChatStore(this.session, this.client)
      : proxy = ProxyApi()..token = session.proxyToken {
    _syncSub = client.onSync.stream.listen(_onSync);
    _statusSub = client.onSyncStatus.stream.listen((s) {
      final newError =
          s.status == SyncStatus.error ? (s.error?.toString() ?? 'sync error') : null;
      if (newError != syncError) {
        syncError = newError;
        notifyListeners();
      }
    });
    SessionStore.loadContacts().then((list) {
      contacts.addAll(list);
      notifyListeners();
    });
  }

  String get myUserId => client.userID ?? session.matrixUserId;

  bool get initialSyncDone => client.prevBatch != null;

  List<Room> get sortedRooms =>
      client.rooms.where((r) => r.membership == Membership.join).toList();

  void _onSync(SyncUpdate update) {
    // Auto-join invites — WhatsApp behavior: groups just appear.
    final invites = update.rooms?.invite;
    if (invites != null) {
      for (final roomId in invites.keys) {
        client.joinRoom(roomId).catchError((_) => '');
      }
    }

    // Once the first sync has landed we know the account's crypto state.
    if (!_securityChecked && initialSyncDone) {
      _securityChecked = true;
      unawaited(_checkSecurity());
    }

    // Call ring signaling.
    final join = update.rooms?.join;
    if (join != null) {
      for (final entry in join.entries) {
        for (final ev in entry.value.timeline?.events ?? const <MatrixEvent>[]) {
          _handleCallEvent(entry.key, ev);
        }
      }
    }

    notifyListeners();
  }

  void _handleCallEvent(String roomId, MatrixEvent ev) {
    if (ev.type != 'app.safechat.call') return;
    final action = ev.content['action'];
    final ts = ev.originServerTs.millisecondsSinceEpoch;
    final fresh = DateTime.now().millisecondsSinceEpoch - ts < 45 * 1000;
    if (action == 'invite' && ev.senderId != myUserId && fresh) {
      incomingCall = IncomingCall(roomId: roomId, from: ev.senderId, ts: ts);
    } else if (action == 'hangup' && ev.senderId != myUserId) {
      lastHangupRoomId = roomId;
      lastHangupTs = ts;
      if (incomingCall?.roomId == roomId) incomingCall = null;
    }
  }

  /// Resolve a display name: contact cache first (your "address book"),
  /// then room member state, then the localpart.
  String nameFor(String userId, {Room? room}) {
    final cached = contacts.where((c) => c.matrixUserId == userId).toList();
    if (cached.isNotEmpty && (cached.first.displayName?.isNotEmpty ?? false)) {
      return cached.first.displayName!;
    }
    if (room != null) {
      return room.unsafeGetUserFromMemoryOrFallback(userId).calcDisplayname();
    }
    return userId.startsWith('@') ? userId.substring(1).split(':').first : userId;
  }

  Future<void> _checkSecurity() async {
    final enc = client.encryption;
    if (enc == null) return;
    try {
      if (!enc.crossSigning.enabled) {
        // Fresh account: stand up SSSS + cross-signing + online key backup.
        final key = await bootstrapCryptoIdentity(client);
        if (key != null) {
          await SessionStore.saveRecoveryKey(myUserId, key);
          newRecoveryKey = key;
        }
      } else if (client.isUnknownSession) {
        // Existing account, brand-new device. Try the locally stashed key
        // first (same-machine relogin); otherwise ask the user.
        final saved = await SessionStore.loadRecoveryKey(myUserId);
        if (saved != null) {
          try {
            await unlockWithRecoveryKey(client, saved);
            notifyListeners();
            return;
          } catch (_) {}
        }
        needsKeyRestore = true;
      }
    } catch (e) {
      debugPrint('E2EE security check failed: $e');
    }
    notifyListeners();
  }

  /// User-entered recovery key from the restore banner.
  Future<void> restoreKeys(String key) async {
    await unlockWithRecoveryKey(client, key);
    await SessionStore.saveRecoveryKey(myUserId, key.trim());
    needsKeyRestore = false;
    notifyListeners();
  }

  void ackRecoveryKey() {
    newRecoveryKey = null;
    notifyListeners();
  }

  /// Ring signaling: 'invite' starts ringing on the other side, 'hangup'
  /// ends/declines. Riding over Matrix means no separate signaling channel.
  Future<void> sendCallSignal(String roomId, String action) async {
    final room = client.getRoomById(roomId);
    if (room == null) throw Exception('Unknown room $roomId');
    await room.sendEvent({'action': action}, type: 'app.safechat.call');
  }

  void clearIncomingCall() {
    incomingCall = null;
    notifyListeners();
  }

  /// Look up a phone number; on match, cache the contact and open (or reuse)
  /// an E2EE DM. The SDK returns the existing DM if one already exists.
  Future<String> startDmByPhone(String phone) async {
    final matches = await proxy.discoverContacts([phone]);
    if (matches.isEmpty) {
      throw Exception('No SafeChat user with that number');
    }
    final m = matches.first;
    final otherId = m['matrixUserId'] as String;
    if (otherId == myUserId) throw Exception("That's you!");

    _cacheContact(Contact(
      matrixUserId: otherId,
      phone: m['phone'] as String? ?? phone,
      displayName: m['displayName'] as String?,
    ));

    final roomId = await client.startDirectChat(otherId, enableEncryption: true);
    notifyListeners();
    return roomId;
  }

  Future<String> createGroup(String name, List<Contact> members) async {
    final roomId = await client.createGroupChat(
      groupName: name,
      invite: members.map((c) => c.matrixUserId).toList(),
      enableEncryption: true,
      preset: CreateRoomPreset.privateChat,
    );
    notifyListeners();
    return roomId;
  }

  void _cacheContact(Contact c) {
    if (!contacts.any((x) => x.matrixUserId == c.matrixUserId)) {
      contacts.add(c);
      SessionStore.saveContacts(contacts);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }
}
