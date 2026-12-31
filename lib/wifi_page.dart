import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:zxing2/qrcode.dart' as zx;

import 'auto_sync.dart';
import 'wifi_sync.dart';

String readPairImage(String path) {
  final image = img.decodeImage(File(path).readAsBytesSync())!;
  final source = zx.RGBLuminanceSource(
    image.width,
    image.height,
    image
        .convert(numChannels: 4)
        .getBytes(order: img.ChannelOrder.abgr)
        .buffer
        .asInt32List(),
  );
  return zx.QRCodeReader()
      .decode(zx.BinaryBitmap(zx.HybridBinarizer(source)))
      .text;
}

class WifiPage extends StatefulWidget {
  const WifiPage(this.sync, {super.key});
  final AutoSync sync;
  @override
  State<WifiPage> createState() => _WifiPageState();
}

class _WifiPageState extends State<WifiPage> {
  AutoSync get sync => widget.sync;
  final user = TextEditingController(), password = TextEditingController();
  bool hosting = false, busy = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    hosting = sync.store.devices.isNotEmpty;
    user.text = sync.users.names.firstOrNull ?? '';
  }

  @override
  void dispose() {
    if (sync.code != null) sync.cancelInvite();
    user.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await task();
    } on FormatException catch (e) {
      error = e.message;
    } on SocketException catch (e) {
      error =
          'Cannot start sharing. ${e.osError?.message ?? e.message}. Check for another running copy of PoliPlay.';
    } catch (_) {
      error = 'Could not complete pairing. Check the QR code, network and device permissions.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> scan(bool camera) async {
    String? raw;
    if (camera) {
      raw = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (_) => const _Scanner()),
      );
    } else {
      final file = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png'],
      );
      final path = file?.files.single.path;
      if (path != null) raw = await Isolate.run(() => readPairImage(path));
    }
    if (!mounted || raw == null) return;
    await sync.tick(scan: PairCode.parse(raw));
  }

  Future<void> invite() async {
    final name = user.text.trim();
    final secret = password.text;
    password.clear();
    if (!sync.users.names.contains(name)) await sync.users.add(name, secret);
    if (!mounted) return;
    final service = sync;
    await service.invite(name, secret);
    if (!mounted) service.cancelInvite();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      final store = sync.store;
      final blocked = busy || sync.busy;
      final join = store.joined;
      final qr = sync.code;
      final names = sync.users.names;
      final existing = names.contains(user.text.trim());
      return Scaffold(
        appBar: AppBar(title: const Text('Wi-Fi progress sync')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (qr != null) ...[
                    Text(
                      'Scan to pair',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Text(
                      'On the other device, open Wi-Fi progress sync and choose Scan QR code. Keep this code private.',
                    ),
                    Center(
                      child: QrImageView(
                        data: qr.encode(),
                        size: 320,
                        padding: const EdgeInsets.all(28),
                        backgroundColor: Colors.white,
                      ),
                    ),
                    OutlinedButton(
                      onPressed: sync.cancelInvite,
                      child: const Text('Cancel pairing'),
                    ),
                  ] else ...[
                    const Text(
                      'Pair once on trusted Wi-Fi. While both apps are running, they sync the farther reading and video positions. Files and notes stay local.',
                    ),
                    if (sync.remembered) ...[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Automatic sync'),
                        subtitle: const Text(
                          'On startup, resume and every minute while running',
                        ),
                        value: store.enabled,
                        onChanged: blocked
                            ? null
                            : (v) => run(() => sync.pause(!v)),
                      ),
                      if (join != null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.computer),
                          title: Text('Host · ${join['ip']}'),
                          trailing: TextButton(
                            onPressed: blocked
                                ? null
                                : () => run(sync.forgetHost),
                            child: const Text('Forget'),
                          ),
                        ),
                      for (final d in store.devices.entries)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.devices),
                          title: Text(d.value['label']),
                          subtitle: Text(d.value['user']),
                          trailing: TextButton(
                            onPressed: blocked
                                ? null
                                : () => run(() => sync.forget(d.key)),
                            child: const Text('Revoke'),
                          ),
                        ),
                      if (join != null && store.enabled)
                        OutlinedButton(
                          onPressed: blocked
                              ? null
                              : () => run(() => sync.tick()),
                          child: const Text('Sync now'),
                        ),
                    ],
                    const SizedBox(height: 16),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Join')),
                        ButtonSegment(value: true, label: Text('Host')),
                      ],
                      selected: {hosting},
                      onSelectionChanged: blocked
                          ? null
                          : (v) => setState(() {
                              hosting = v.first;
                              password.clear();
                              error = '';
                            }),
                    ),
                    const SizedBox(height: 16),
                    if (hosting) ...[
                      const Text(
                        'Enter a sync user and password to show a one-time QR code. A paired device can read and update this library’s progress automatically.',
                      ),
                      TextField(
                        controller: user,
                        enabled: !blocked,
                        autocorrect: false,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Sync username',
                          suffixIcon: names.isEmpty
                              ? null
                              : PopupMenuButton<String>(
                                  onSelected: (value) => setState(() {
                                    user.text = value;
                                    password.clear();
                                  }),
                                  itemBuilder: (_) => [
                                    for (final name in names)
                                      PopupMenuItem(
                                        value: name,
                                        child: Text(name),
                                      ),
                                  ],
                                ),
                        ),
                      ),
                      TextField(
                        controller: password,
                        enabled: !blocked,
                        obscureText: true,
                        enableSuggestions: false,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: existing
                              ? 'Sync password'
                              : 'New password (15–128 characters)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: blocked ? null : () => run(invite),
                        child: Text(
                          existing
                              ? 'Show QR code'
                              : 'Create user and show QR code',
                        ),
                      ),
                      if (existing)
                        TextButton(
                          onPressed: blocked
                              ? null
                              : () => run(() async {
                                  final name = user.text.trim();
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Text(
                                        'Remove $name and revoke their devices?',
                                      ),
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
                                  if (ok == true) {
                                    await sync.removeUser(name);
                                    if (mounted) {
                                      user.clear();
                                      password.clear();
                                    }
                                  }
                                }),
                          child: const Text('Remove sync user'),
                        ),
                    ] else if (join == null) ...[
                      const Text(
                        'Choose Host on the other device. Only scan a code from a device you trust.',
                      ),
                      if (Platform.isAndroid ||
                          Platform.isIOS ||
                          Platform.isMacOS)
                        FilledButton.icon(
                          onPressed: blocked
                              ? null
                              : () => run(() => scan(true)),
                          icon: const Icon(Icons.qr_code_scanner),
                          label: const Text('Scan QR code'),
                        ),
                      OutlinedButton(
                        onPressed: blocked
                            ? null
                            : () => run(() => scan(false)),
                        child: const Text('Open QR image'),
                      ),
                    ],
                  ],
                  if (blocked) const LinearProgressIndicator(),
                  if (error.isNotEmpty || sync.status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(error.isEmpty ? sync.status : error),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Scanner extends StatefulWidget {
  const _Scanner();
  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> {
  bool done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan QR code')),
    body: MobileScanner(
      errorBuilder: (_, _) => const Center(
        child: Text(
          'Camera unavailable. Allow camera access or open a QR image.',
        ),
      ),
      onDetect: (capture) {
        if (done || !mounted) return;
        for (final item in capture.barcodes) {
          if (item.format == BarcodeFormat.qrCode && item.rawValue != null) {
            done = true;
            Navigator.pop(context, item.rawValue);
            return;
          }
        }
      },
    ),
  );
}
