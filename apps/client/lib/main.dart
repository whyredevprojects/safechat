import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';

import 'src/matrix_client.dart';
import 'src/screens/home.dart';
import 'src/screens/onboarding.dart';
import 'src/session.dart';
import 'src/store/chat_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SafeChatApp());
}

// WhatsApp-ish palette.
const kPrimaryDark = Color(0xFF075E54);
const kPrimary = Color(0xFF128C7E);
const kAccent = Color(0xFF25D366);
const kBubbleMine = Color(0xFFDCF8C6);
const kChatBackground = Color(0xFFECE5DD);

class SafeChatApp extends StatefulWidget {
  const SafeChatApp({super.key});

  @override
  State<SafeChatApp> createState() => _SafeChatAppState();
}

class _SafeChatAppState extends State<SafeChatApp> {
  Session? _session;
  Client? _client;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  /// Cold start: restore the SDK session from its sqlite store if we have one.
  Future<void> _restore() async {
    try {
      final session = await SessionStore.load();
      if (session == null) {
        setState(() => _loading = false);
        return;
      }
      final client =
          await buildMatrixClient(dbScope: _scopeFor(session.matrixUserId));
      await client.init(waitForFirstSync: false);
      if (!client.isLogged()) {
        // sqlite store is gone/stale (fresh checkout, cleared data) but we
        // still hold valid credentials from the proxy — log back in with them.
        await client.init(
          newToken: session.matrixAccessToken,
          newUserID: session.matrixUserId,
          newHomeserver: Uri.parse(session.effectiveHomeserverUrl),
          newDeviceID: session.matrixDeviceId.isNotEmpty
              ? session.matrixDeviceId
              : null,
          newDeviceName: 'SafeChat',
          waitForFirstSync: false,
        );
      }
      await _bootstrapEncryption(client);
      setState(() {
        _session = session;
        _client = client;
        _loading = false;
      });
    } catch (e) {
      // Don't brick the app on a bad cached session — fall back to onboarding.
      await SessionStore.clear();
      setState(() {
        _error = '$e';
        _session = null;
        _client = null;
        _loading = false;
      });
    }
  }

  /// Fresh login from onboarding: stand up a client with the proxy-issued
  /// Matrix credentials.
  Future<void> _onLoggedIn(Session session) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client =
          await buildMatrixClient(dbScope: _scopeFor(session.matrixUserId));
      await client.init(
        newToken: session.matrixAccessToken,
        newUserID: session.matrixUserId,
        newHomeserver: Uri.parse(session.effectiveHomeserverUrl),
        newDeviceID:
            session.matrixDeviceId.isNotEmpty ? session.matrixDeviceId : null,
        newDeviceName: 'SafeChat',
        waitForFirstSync: false,
      );
      await _bootstrapEncryption(client);
      setState(() {
        _session = session;
        _client = client;
        _loading = false;
      });
    } catch (e) {
      await SessionStore.clear();
      setState(() {
        _error = 'Login failed: $e';
        _loading = false;
      });
    }
  }

  /// Megolm E2EE works out of the box once the SDK's encryption module is up
  /// (device keys are uploaded by client.init). Cross-signing + key backup
  /// (restoring history on brand-new devices) is a deliberate gap — see
  /// DEFERRED.md "E2EE".
  Future<void> _bootstrapEncryption(Client client) async {
    if (!client.encryptionEnabled) {
      debugPrint('WARNING: E2EE not enabled — vodozemac init likely failed');
    }
  }

  Future<void> _onLoggedOut() async {
    final client = _client;
    setState(() {
      _session = null;
      _client = null;
    });
    await SessionStore.clear();
    try {
      await client?.logout();
    } catch (_) {}
  }

  static String _scopeFor(String mxid) =>
      mxid.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_');

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SafeChat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: kPrimary,
          primary: kPrimaryDark,
          secondary: kAccent,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: kPrimaryDark,
          foregroundColor: Colors.white,
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: kAccent,
          foregroundColor: Colors.white,
        ),
      ),
      home: _loading
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (_session == null || _client == null)
              ? OnboardingScreen(onLoggedIn: _onLoggedIn, initialError: _error)
              : ChangeNotifierProvider(
                  key: ValueKey(_session!.matrixUserId),
                  create: (_) => ChatStore(_session!, _client!),
                  child: HomeScreen(onLogout: _onLoggedOut),
                ),
    );
  }
}
