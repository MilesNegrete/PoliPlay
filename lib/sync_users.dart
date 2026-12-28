import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

Future<List<int>> _derive(String password, List<int> salt) =>
    Isolate.run(() async {
      final hash = await Argon2id(
        memory: 19456,
        iterations: 2,
        parallelism: 1,
        hashLength: 32,
      ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
      return hash.extractBytes();
    });

class SyncUsers {
  SyncUsers(this.file);
  final File file;
  final _users = <String, dynamic>{};
  Iterable<String> get names => _users.keys;

  Future<void> load() async {
    if (await file.exists()) {
      _users.addAll(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    }
  }

  Future<void> _save(Map<String, dynamic> updated) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(updated), flush: true);
    await temp.rename(file.path);
    _users
      ..clear()
      ..addAll(updated);
  }

  Future<void> remove(String name) => _save({..._users}..remove(name));

  Future<void> add(String name, String password) async {
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,40}$').hasMatch(name) ||
        password.length < 15 ||
        password.length > 128 ||
        _users.containsKey(name)) {
      throw const FormatException(
        'Use a new username (1–40 letters, digits, dots, underscores or hyphens) and a 15–128 character password.',
      );
    }
    final random = Random.secure();
    final salt = List.generate(16, (_) => random.nextInt(256));
    final hash = await _derive(password, salt);
    await _save({
      ..._users,
      name: {'salt': base64Encode(salt), 'hash': base64Encode(hash)},
    });
  }

  Future<bool> verify(String name, String password) async {
    if (password.length > 128 || name.length > 40 || _users.isEmpty) {
      return false;
    }
    final user = _users[name] ?? _users.values.first;
    final hash = await _derive(password, base64Decode(user['salt']));
    return Mac(hash) == Mac(base64Decode(user['hash'])) &&
        _users.containsKey(name);
  }
}
