import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'models.dart';

/// Persisted login state: proxy session token + Matrix credentials.
class Session {
  final String proxyToken;
  final String phone;
  final String matrixUserId;
  final String matrixAccessToken;
  final String matrixDeviceId;
  final String homeserverUrl;
  final String livekitUrl;
  final String displayName;

  Session({
    required this.proxyToken,
    required this.phone,
    required this.matrixUserId,
    required this.matrixAccessToken,
    required this.matrixDeviceId,
    required this.homeserverUrl,
    required this.livekitUrl,
    required this.displayName,
  });

  /// Effective homeserver URL: build-time override beats the proxy-provided one
  /// (the proxy returns its own loopback view, e.g. 127.0.0.1, which is wrong
  /// from an Android emulator).
  String get effectiveHomeserverUrl => AppConfig.homeserverUrlOverride.isNotEmpty
      ? AppConfig.homeserverUrlOverride
      : homeserverUrl;

  Map<String, dynamic> toJson() => {
        'proxyToken': proxyToken,
        'phone': phone,
        'matrixUserId': matrixUserId,
        'matrixAccessToken': matrixAccessToken,
        'matrixDeviceId': matrixDeviceId,
        'homeserverUrl': homeserverUrl,
        'livekitUrl': livekitUrl,
        'displayName': displayName,
      };

  factory Session.fromJson(Map<String, dynamic> j) => Session(
        proxyToken: j['proxyToken'] as String,
        phone: j['phone'] as String,
        matrixUserId: j['matrixUserId'] as String,
        matrixAccessToken: j['matrixAccessToken'] as String,
        matrixDeviceId: j['matrixDeviceId'] as String? ?? '',
        homeserverUrl: j['homeserverUrl'] as String,
        livekitUrl: j['livekitUrl'] as String? ?? '',
        displayName: j['displayName'] as String? ?? '',
      );
}

class SessionStore {
  static const _sessionKey = 'safechat.session';
  static const _contactsKey = 'safechat.contacts';

  static Future<Session?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sessionKey);
    if (raw == null) return null;
    try {
      return Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(Session s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionKey, jsonEncode(s.toJson()));
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
    await prefs.remove(_contactsKey);
  }

  /// Dev convenience: stash the E2EE recovery key locally so a re-login on
  /// the SAME machine restores silently. A real release should keep this in
  /// platform secure storage (and arguably not at all).
  static Future<void> saveRecoveryKey(String userId, String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('safechat.recovery.$userId', key);
  }

  static Future<String?> loadRecoveryKey(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('safechat.recovery.$userId');
  }

  /// Local "address book" cache: people discovered via phone lookup.
  static Future<List<Contact>> loadContacts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_contactsKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Contact.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveContacts(List<Contact> contacts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _contactsKey, jsonEncode(contacts.map((c) => c.toJson()).toList()));
  }
}
