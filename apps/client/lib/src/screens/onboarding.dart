import 'package:flutter/material.dart';

import '../api/proxy_api.dart';
import '../session.dart';

/// Phone -> OTP -> name. WhatsApp-style three-step onboarding.
class OnboardingScreen extends StatefulWidget {
  final Future<void> Function(Session) onLoggedIn;
  final String? initialError;
  const OnboardingScreen(
      {super.key, required this.onLoggedIn, this.initialError});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _proxy = ProxyApi();
  final _phoneCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  int _step = 0;
  bool _busy = false;
  String? _error;
  String? _devCode;

  @override
  void initState() {
    super.initState();
    _error = widget.initialError;
  }

  Future<void> _guard(Future<void> Function() fn) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await fn();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestOtp() => _guard(() async {
        final dev = await _proxy.requestOtp(_phoneCtrl.text);
        setState(() {
          _devCode = dev;
          if (dev != null) _codeCtrl.text = dev; // dev convenience: prefill
          _step = 1;
        });
      });

  Future<void> _verify() => _guard(() async {
        final name = _nameCtrl.text.trim();
        if (name.isEmpty) throw Exception('Please enter your name');
        final j = await _proxy.verifyOtp(_phoneCtrl.text, _codeCtrl.text.trim(), name);
        final session = Session(
          proxyToken: j['token'] as String,
          phone: j['phone'] as String,
          matrixUserId: j['matrixUserId'] as String,
          matrixAccessToken: j['matrixAccessToken'] as String,
          matrixDeviceId: j['matrixDeviceId'] as String? ?? '',
          homeserverUrl: j['homeserverUrl'] as String,
          livekitUrl: j['livekitUrl'] as String? ?? '',
          displayName: name,
        );
        await SessionStore.save(session);
        await widget.onLoggedIn(session);
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SafeChat')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.lock_outline, size: 56, color: Color(0xFF128C7E)),
                const SizedBox(height: 12),
                Text(
                  _step == 0 ? 'Verify your phone number' : 'Almost there',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  _step == 0
                      ? 'SafeChat will send a one-time code to verify your number.'
                      : 'Enter the code and pick the name your contacts will see.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 24),
                if (_step == 0) ...[
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone number',
                      hintText: '+1 555 123 4567',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _requestOtp(),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _requestOtp,
                    child: _busy
                        ? const SizedBox(
                            height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Send code'),
                  ),
                ] else ...[
                  if (_devCode != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('DEV MODE — your code is $_devCode',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.orange)),
                    ),
                  TextField(
                    controller: _codeCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '6-digit code',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Your name',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _verify(),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _verify,
                    child: _busy
                        ? const SizedBox(
                            height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Continue'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => setState(() => _step = 0),
                    child: const Text('Change number'),
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
