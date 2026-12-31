import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'pair_store.dart';
import 'progress_sync.dart';
import 'sync_users.dart';
import 'wifi_sync.dart';

class AutoSync extends ChangeNotifier {
  AutoSync(
    this.users,
    this.store,
    this.progress,
    this.refresh, {
    this.port = 42836,
  });
  final SyncUsers users;
  final PairStore store;
  final ProgressSync Function() progress;
  final VoidCallback refresh;
  final int port;
  WifiHost? _server;
  Timer? _timer;
  bool _closed = false;
  bool busy = false;
  String status = '';
  PairCode? code;

  bool get remembered => store.devices.isNotEmpty || store.joined != null;
  void _message(String message) {
    if (_closed) return;
    if (_server?.inviting != true) code = null;
    status = message;
    notifyListeners();
  }

  Future<void> start() async {
    if (_closed) return;
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) => tick());
    await tick();
  }

  Future<void> _host() async {
    if (_server?.closed == false || _closed) return;
    final server = WifiHost(users, store, progress, (message) {
      if (_closed) return;
      _message(message);
      if (message.startsWith('Synced')) refresh();
    });
    _server = server;
    try {
      await server.start(port: port);
    } catch (_) {
      server.close();
      _server = null;
      rethrow;
    }
  }

  Future<void> invite(String user, String password) async {
    if (_closed) return;
    await _host();
    if (_closed) return;
    try {
      code = await _server!.invite(user, password, await localAddresses());
      _message('Scan within two minutes. This code works once.');
    } catch (_) {
      cancelInvite();
      rethrow;
    }
  }

  void cancelInvite() {
    code = null;
    _server?.cancelInvite();
    if (store.devices.isEmpty || !store.enabled) _stop();
    _message('');
  }

  void _stop() {
    _server?.close();
    _server = null;
    code = null;
  }

  Future<void> pause(bool paused) async {
    if (paused) _stop();
    await store.pause(paused);
    _message(paused ? 'Automatic sync paused.' : 'Automatic sync enabled.');
    if (!paused) await tick();
  }

  Future<void> forget(String hash) async {
    await store.forget(hash);
    if (store.devices.isEmpty) _stop();
    _message('Device access removed.');
  }

  Future<void> removeUser(String name) async {
    for (final e in store.devices.entries.toList()) {
      if (e.value['user'] == name) await forget(e.key);
    }
    await users.remove(name);
    _message('Sync user removed.');
  }

  Future<void> forgetHost() async {
    await store.forgetHost();
    _message('Host forgotten.');
  }

  Future<void> tick({PairCode? scan}) async {
    if (busy || _closed || (scan == null && !store.enabled)) return;
    busy = true;
    notifyListeners();
    try {
      if (store.enabled && store.devices.isNotEmpty) await _host();
      final saved = store.joined;
      if (scan == null && saved == null) return;
      final String token = scan != null ? newSecret() : saved!['token'];
      final String pin = scan?.pin ?? saved!['pin'];
      final ips = scan?.addresses ?? <String>[saved!['ip']];
      final tried = <String>{};
      final current = progress();
      bool cancelled() =>
          _closed ||
          (scan == null && (!store.enabled || store.joined?['token'] != token));
      for (var round = 0; round < 2; round++) {
        final candidates = round == 0 ? ips : await discoverHosts(port: port);
        for (final ip in candidates.take(12)) {
          if (cancelled()) return;
          if (!tried.add(ip)) continue;
          try {
            final (here, there) = await joinHost(
              ip,
              pin,
              token,
              current,
              port: port,
              invite: scan?.invite,
              label: scan == null
                  ? null
                  : '${Platform.operatingSystem} ${deviceHash(token).substring(0, 6)}',
              paired: () async {
                if (scan != null || ip != saved?['ip']) {
                  await store.join(ip, pin, token);
                }
              },
              cancelled: cancelled,
            );
            if (_closed) return;
            _message(
              'Synced with $ip. Updated $here here and $there on the host.',
            );
            if (here > 0) refresh();
            return;
          } on HandshakeException {
            continue;
          } on SocketException {
            continue;
          }
        }
      }
      _message(
        'Host unavailable. ${scan == null ? "Will retry automatically." : "Check Wi-Fi and scan again."}',
      );
    } on FormatException {
      _message('Pairing expired or access was revoked. Scan a fresh QR code.');
    } catch (_) {
      _message('Sync unavailable. Check Wi-Fi and local network permissions.');
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _stop();
    super.dispose();
  }
}
