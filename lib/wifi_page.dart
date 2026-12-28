import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'progress_sync.dart';
import 'sync_users.dart';
import 'wifi_sync.dart';

class WifiPage extends StatefulWidget {
  const WifiPage(this.users, this.progress, {super.key});
  final SyncUsers users;
  final ProgressSync progress;
  @override
  State<WifiPage> createState() => _WifiPageState();
}

class _WifiPageState extends State<WifiPage> with WidgetsBindingObserver {
  final user = TextEditingController(),
      password = TextEditingController(),
      address = TextEditingController(),
      code = TextEditingController();
  WifiHost? host;
  bool hosting = false, busy = false;
  String status = '';
  List<String> devices = [], addresses = [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (host != null) stop();
    }
  }

  void stop() {
    host?.close();
    setState(() {
      host = null;
      status = 'Sharing stopped.';
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    host?.close();
    for (final c in [user, password, address, code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = '';
    });
    try {
      await task();
    } on FormatException catch (e) {
      status = e.message;
    } on HandshakeException {
      status = 'Could not verify the host. Check its code and try again.';
    } catch (_) {
      status = 'Could not complete the operation. Check local network access, the host and your connection.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> share() async {
    try {
      addresses = await localAddresses();
    } on SocketException {
      addresses = [];
    }
    if (!mounted) return;
    final server = WifiHost(widget.users, widget.progress, (message) {
      if (mounted && host != null) setState(() => status = message);
    });
    host = server;
    try {
      await server.start();
    } catch (error) {
      server.close();
      host = null;
      status = switch (error) {
        SocketException e =>
          'Sharing could not start on TCP port 42836. ${e.osError?.message ?? e.message}. Check for another running copy of PoliPlay.',
        TlsException _ => 'Could not set up the encrypted connection. Stop sharing and try again.',
        _ =>
          'Could not start sharing (${error.runtimeType}). No verification code was issued.',
      };
    }
  }

  Future<void> sync() async {
    final secret = password.text;
    password.clear();
    final (here, there) = await joinHost(
      address.text.trim(),
      code.text,
      user.text.trim(),
      secret,
      widget.progress,
    );
    status = 'Synced. Updated $here positions here and $there on the host.';
  }

  Widget field(TextEditingController c, String label, {bool secret = false}) =>
      TextField(
        controller: c,
        enabled: !busy,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) {
    final server = host;
    final users = widget.users;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Wi-Fi progress sync')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (server == null)
                    const Text(
                      'Connect both devices to the same trusted Wi-Fi. Sync keeps the farther reading or video position for each matching file. Media files and notes stay on this device.',
                    ),
                  if (hosting && status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(status),
                    ),
                  const SizedBox(height: 16),
                  if (server == null) ...[
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Join')),
                        ButtonSegment(value: true, label: Text('Host')),
                      ],
                      selected: {hosting},
                      onSelectionChanged: busy
                          ? null
                          : (v) => setState(() {
                              hosting = v.first;
                              status = '';
                              password.clear();
                              user.clear();
                            }),
                    ),
                    const SizedBox(height: 16),
                    if (hosting) ...[
                      const Text(
                        'Sync users can read and update this library’s progress while sharing is on. Use a separate password for each user.',
                      ),
                      for (final name in users.names)
                        ListTile(
                          title: Text(name),
                          trailing: IconButton(
                            tooltip: 'Remove user',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: busy
                                ? null
                                : () => run(() async {
                                    final remove = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: Text('Remove $name?'),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(ctx),
                                            child: const Text('Cancel'),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: const Text('Remove'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (remove == true) {
                                      await users.remove(name);
                                    }
                                  }),
                          ),
                        ),
                      if (users.names.isEmpty)
                        const Text(
                          'Add a sync user, then select Start sharing to see your 24-character verification code.',
                        ),
                      if (users.names.isNotEmpty)
                        FilledButton(
                          onPressed: busy ? null : () => run(share),
                          child: const Text('Start sharing'),
                        ),
                      field(user, 'New username'),
                      field(
                        password,
                        'New password (15–128 characters)',
                        secret: true,
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                await users.add(
                                  user.text.trim(),
                                  password.text,
                                );
                                if (mounted) {
                                  password.clear();
                                  user.clear();
                                }
                                status =
                                    'User added. Start sharing when ready.';
                              }),
                        child: const Text('Add sync user'),
                      ),
                    ] else ...[
                      const Text(
                        'On the other device, choose Host, add a sync user and start sharing.',
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.wifi),
                        label: const Text('Find devices'),
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                devices = await discoverHosts();
                                if (devices.isEmpty) status = 'No hosts found. Enter the host address manually.';
                              }),
                      ),
                      for (final ip in devices)
                        ListTile(
                          leading: const Icon(Icons.devices),
                          title: Text(ip),
                          onTap: busy
                              ? null
                              : () => setState(() => address.text = ip),
                        ),
                      field(address, 'Host IPv4 address'),
                      field(code, 'Verification code shown on host'),
                      field(user, 'Sync username'),
                      field(password, 'Sync password', secret: true),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: busy ? null : () => run(sync),
                        child: const Text('Sync progress'),
                      ),
                    ],
                  ] else if (!busy) ...[
                    HostCode(server.pin),
                    const SizedBox(height: 16),
                    const Text(
                      'Enter the code on the joining device. Keep this screen open.',
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Host IPv4 addresses',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final ip in addresses) SelectableText(ip),
                    if (addresses.isEmpty)
                      const Text(
                        'No local address found. Check your network connection.',
                      ),
                    const SizedBox(height: 16),
                    if (!server.discoverable)
                      const Text(
                        'Discovery unavailable. Enter the address manually.',
                      ),
                    FilledButton(
                      onPressed: stop,
                      child: const Text('Stop sharing'),
                    ),
                  ],
                  if (busy) const LinearProgressIndicator(),
                  if (!hosting && status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(status),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HostCode extends StatelessWidget {
  const HostCode(this.pin, {super.key});
  final String pin;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Verification code (24 characters)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SelectableText(
            RegExp('.{4}').allMatches(pin).map((m) => m[0]).join(' '),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    ),
  );
}
