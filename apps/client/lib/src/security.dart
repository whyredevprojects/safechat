import 'dart:async';

import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart' hide Contact;

/// Headless driver for the SDK's Bootstrap state machine: sets up SSSS,
/// cross-signing, and online key backup for an account that has none.
/// Returns the generated recovery key (show it to the user ONCE), or null
/// if nothing needed setting up / the flow stalled.
///
/// Deliberately conservative: it never wipes existing SSSS or cross-signing —
/// if it hits a state that would require destroying another device's trust,
/// it stalls and the timeout returns null rather than doing damage.
Future<String?> bootstrapCryptoIdentity(Client client) async {
  final enc = client.encryption;
  if (enc == null) return null;

  final completer = Completer<String?>();
  String? recoveryKey;
  final inFlight = <BootstrapState>{};

  late final Bootstrap bootstrap;

  Future<void> advance() async {
    final state = bootstrap.state;
    if (completer.isCompleted || inFlight.contains(state)) return;
    inFlight.add(state);
    try {
      switch (state) {
        case BootstrapState.loading:
          inFlight.remove(state); // recurs between stages
          break;
        case BootstrapState.askWipeSsss:
          bootstrap.wipeSsss(false);
          break;
        case BootstrapState.askBadSsss:
          bootstrap.ignoreBadSecrets(false);
          break;
        case BootstrapState.askUseExistingSsss:
          // Keep whatever exists; we only auto-run on accounts without
          // cross-signing, so this branch is rare.
          bootstrap.useExistingSsss(false);
          break;
        case BootstrapState.askUnlockSsss:
          bootstrap.unlockedSsss();
          break;
        case BootstrapState.openExistingSsss:
          // Would need the user's existing key — out of scope for the
          // headless fresh-account path. Stall; the timeout returns null.
          break;
        case BootstrapState.askNewSsss:
          await bootstrap.newSsss();
          recoveryKey = bootstrap.newSsssKey?.recoveryKey;
          break;
        case BootstrapState.askWipeCrossSigning:
          bootstrap.wipeCrossSigning(false);
          break;
        case BootstrapState.askSetupCrossSigning:
          await bootstrap.askSetupCrossSigning(
            setupMasterKey: true,
            setupSelfSigningKey: true,
            setupUserSigningKey: true,
          );
          break;
        case BootstrapState.askWipeOnlineKeyBackup:
          bootstrap.wipeOnlineKeyBackup(false);
          break;
        case BootstrapState.askSetupOnlineKeyBackup:
          await bootstrap.askSetupOnlineKeyBackup(true);
          break;
        case BootstrapState.error:
          if (!completer.isCompleted) completer.complete(null);
          break;
        case BootstrapState.done:
          if (!completer.isCompleted) completer.complete(recoveryKey);
          break;
      }
    } catch (e) {
      if (!completer.isCompleted) completer.completeError(e);
    }
  }

  bootstrap = enc.bootstrap(onUpdate: (_) => unawaited(advance()));
  unawaited(advance());

  try {
    return await completer.future.timeout(const Duration(seconds: 60));
  } on TimeoutException {
    return null;
  }
}

/// New-device restore: unlock SSSS with the recovery key, cache the secrets
/// (which unlocks the online key backup so old Megolm sessions can be
/// fetched), and cross-sign this device.
Future<void> unlockWithRecoveryKey(Client client, String key) async {
  final enc = client.encryption;
  if (enc == null) throw Exception('Encryption is not enabled');
  final trimmed = key.trim();

  final handle = enc.ssss.open(EventTypes.MegolmBackup);
  await handle.unlock(keyOrPassphrase: trimmed);
  await handle.maybeCacheAll();

  try {
    await enc.crossSigning.selfSign(keyOrPassphrase: trimmed);
  } catch (_) {
    // Key backup is unlocked even if self-signing fails; history will still
    // decrypt. Verification badge work is tracked in TODO.md.
  }
}
