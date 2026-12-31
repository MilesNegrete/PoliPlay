import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' show Mac;

String newSecret() {
  final rng = Random.secure();
  return base64Url.encode(List.generate(32, (_) => rng.nextInt(256)));
}

String deviceHash(String token) =>
    sha256.convert(utf8.encode(token)).toString();

class PairStore {
  PairStore(this.file);
  final File file;
  Map<String, dynamic> _data = {};
  Future<void> _writes = Future.value();
  bool get enabled => _data['enabled'] == true;
  Map<String, dynamic>? get identity => _data['identity'];
  Map<String, dynamic>? get joined => _data['joined'];
  Map<String, dynamic> get devices => _data['devices'] ?? <String, dynamic>{};

  Future<void> load() async {
    if (await file.exists()) _data = jsonDecode(await file.readAsString());
  }

  Future<void> _update(void Function(Map<String, dynamic>) change) {
    final task = _writes.then((_) async {
      final next = jsonDecode(jsonEncode(_data)) as Map<String, dynamic>;
      change(next);
      await file.parent.create(recursive: true);
      // Create the temporary file privately before writing any key material.
      final dir = await file.parent.createTemp('.pair-');
      try {
        final temp = await File('${dir.path}/state').create(exclusive: true);
        if (Platform.isLinux || Platform.isMacOS) {
          final result = await Process.run('/bin/chmod', ['600', temp.path]);
          if (result.exitCode != 0) {
            throw const FileSystemException('Cannot protect pairing file');
          }
        }
        await temp.writeAsString(jsonEncode(next), flush: true);
        await temp.rename(file.path);
        _data = next;
      } finally {
        await dir.delete(recursive: true);
      }
    });
    _writes = task.catchError((Object _) {});
    return task;
  }

  Future<void> rememberIdentity(String cert, String key, String pin) =>
      _update((data) {
        data['identity'] = {'cert': cert, 'key': key, 'pin': pin};
      });
  Future<void> authorize(String user, String label, String token) =>
      _update((data) {
        (data['devices'] ??= <String, dynamic>{})[deviceHash(token)] = {
          'user': user,
          'label': label,
        };
        data['enabled'] = true;
      });
  String? authenticate(String token) {
    if (!enabled) return null;
    final hash = Mac(utf8.encode(deviceHash(token)));
    for (final e in devices.entries) {
      if (hash == Mac(utf8.encode(e.key))) return e.value['user'];
    }
    return null;
  }

  Future<void> join(String ip, String pin, String token) => _update((data) {
    data['joined'] = {'ip': ip, 'pin': pin, 'token': token};
    data['enabled'] = true;
  });
  Future<void> forgetHost() => _update((data) => data.remove('joined'));
  Future<void> forget(String hash) =>
      _update((data) => data['devices']?.remove(hash));
  Future<void> pause(bool paused) =>
      _update((data) => data['enabled'] = !paused);
}
