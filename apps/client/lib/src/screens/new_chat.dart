import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../store/chat_store.dart';
import 'chat.dart';

/// Start a DM by phone number (the only discovery path), or create a group
/// from previously discovered contacts.
class NewChatScreen extends StatefulWidget {
  const NewChatScreen({super.key});

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _phoneCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _startDm() async {
    final store = context.read<ChatStore>();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final roomId = await store.startDmByPhone(_phoneCtrl.text.trim());
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChangeNotifierProvider.value(
            value: store,
            child: ChatScreen(roomId: roomId),
          ),
        ),
      );
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ChatStore>();

    return Scaffold(
      appBar: AppBar(title: const Text('New chat')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Phone number',
              hintText: '+1 555 123 4567',
              helperText:
                  'You can only find people by phone number — no public directory.',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _startDm(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _startDm,
            icon: const Icon(Icons.chat),
            label: Text(_busy ? 'Looking up…' : 'Start chat'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          const Divider(height: 32),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.group_add)),
            title: const Text('New group'),
            subtitle: Text(store.contacts.isEmpty
                ? 'Discover at least one contact first'
                : 'Create a group from your contacts'),
            enabled: store.contacts.isNotEmpty,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChangeNotifierProvider.value(
                  value: store,
                  child: const NewGroupScreen(),
                ),
              ),
            ),
          ),
          if (store.contacts.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Known contacts',
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            ...store.contacts.map(
              (c) => ListTile(
                leading: CircleAvatar(
                  child: Text((c.displayName ?? c.phone)
                      .characters.first
                      .toUpperCase()),
                ),
                title: Text(c.displayName ?? c.phone),
                subtitle: Text(c.phone),
                onTap: () async {
                  final roomId = await store.startDmByPhone(c.phone);
                  if (!context.mounted) return;
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChangeNotifierProvider.value(
                        value: store,
                        child: ChatScreen(roomId: roomId),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class NewGroupScreen extends StatefulWidget {
  const NewGroupScreen({super.key});

  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  final _nameCtrl = TextEditingController();
  final Set<String> _selected = {};
  bool _busy = false;

  Future<void> _create() async {
    final store = context.read<ChatStore>();
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _selected.isEmpty) return;
    setState(() => _busy = true);
    try {
      final members =
          store.contacts.where((c) => _selected.contains(c.matrixUserId)).toList();
      final roomId = await store.createGroup(name, members);
      if (!mounted) return;
      Navigator.pop(context); // pop group screen
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChangeNotifierProvider.value(
            value: store,
            child: ChatScreen(roomId: roomId),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Group creation failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ChatStore>();

    return Scaffold(
      appBar: AppBar(title: const Text('New group')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Group name',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              children: store.contacts
                  .map(
                    (Contact c) => CheckboxListTile(
                      value: _selected.contains(c.matrixUserId),
                      title: Text(c.displayName ?? c.phone),
                      subtitle: Text(c.phone),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _selected.add(c.matrixUserId);
                        } else {
                          _selected.remove(c.matrixUserId);
                        }
                      }),
                    ),
                  )
                  .toList(),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: _busy ? null : _create,
                child: Text(_busy ? 'Creating…' : 'Create group'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
