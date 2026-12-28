import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:basic_utils/basic_utils.dart'
    show CryptoUtils, X509Utils, ECPrivateKey, ECPublicKey;
import 'package:crypto/crypto.dart';

import 'progress_sync.dart';
import 'sync_users.dart';

const _port = 42836;
const _probe = 'PoliPlay/progress/1';
const _timeout = Duration(seconds: 90);
const _limit = 4 * 1024 * 1024;

bool _local(InternetAddress address) {
  final b = address.rawAddress;
  return b.length == 4 &&
      (address.isLoopback ||
          b[0] == 10 ||
          b[0] == 192 && b[1] == 168 ||
          b[0] == 172 && b[1] >= 16 && b[1] <= 31 ||
          b[0] == 169 && b[1] == 254);
}

Future<List<String>> localAddresses() async => [
  for (final interface in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  ))
    for (final ip in interface.addresses)
      if (_local(ip)) ip.address,
];

Future<List<String>> discoverHosts({
  InternetAddress? destination,
  int port = _port,
}) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final found = <String>{};
  try {
    socket.broadcastEnabled = true;
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final packet = socket.receive();
      if (packet == null || !_local(packet.address) || packet.port != port) {
        return;
      }
      if (ascii.decode(packet.data, allowInvalid: true) == '$_probe/host') {
        found.add(packet.address.address);
      }
    }, onError: (Object _) {});
    for (var i = 0; i < 3; i++) {
      socket.send(
        ascii.encode(_probe),
        destination ?? InternetAddress('255.255.255.255'),
        port,
      );
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    return found.toList();
  } finally {
    socket.close();
  }
}

String _pin(List<int> der) => sha256.convert(der).toString().substring(0, 24);

(String, String, String) _identity() {
  final keys = CryptoUtils.generateEcKeyPair();
  final private = keys.privateKey as ECPrivateKey;
  final csr = X509Utils.generateEccCsrPem(
    {'CN': 'PoliPlay'},
    private,
    keys.publicKey as ECPublicKey,
  );
  final cert = X509Utils.generateSelfSignedCertificate(private, csr, 1);
  final der = base64Decode(
    cert
        .replaceAll('\r', '')
        .split('\n')
        .where((s) => !s.startsWith('---'))
        .join()
        .trim(),
  );
  return (cert, CryptoUtils.encodeEcPrivateKeyToPem(private), _pin(der));
}

Stream<ProgressMap> _messages(SecureSocket socket, int limit) async* {
  var bytes = <int>[];
  await for (final chunk in socket) {
    for (final b in chunk) {
      if (b == 10) {
        final data = jsonDecode(utf8.decode(bytes)) as ProgressMap;
        bytes = [];
        limit = _limit;
        yield data;
      } else {
        if (bytes.length >= limit) throw const FormatException();
        bytes.add(b);
      }
    }
  }
}

class _Channel {
  _Channel(this.socket, {int firstLimit = _limit})
    : messages = StreamIterator(_messages(socket, firstLimit));
  final SecureSocket socket;
  final StreamIterator<ProgressMap> messages;
  Future<ProgressMap> read() async {
    if (!await messages.moveNext().timeout(_timeout)) {
      throw const SocketException('Closed');
    }
    return messages.current;
  }

  Future<void> send(ProgressMap value) async {
    final bytes = utf8.encode(jsonEncode(value));
    if (bytes.length > _limit) {
      throw const FormatException('Progress exceeds transfer limit.');
    }
    socket.add(bytes);
    socket.add([10]);
    await socket.flush().timeout(_timeout);
  }

  void close() {
    socket.destroy();
    unawaited(messages.cancel());
  }
}

class WifiHost {
  WifiHost(this.users, this.progress, this.status);
  final SyncUsers users;
  final ProgressSync progress;
  final void Function(String) status;
  SecureServerSocket? _server;
  SecureSocket? _active;
  RawDatagramSocket? _udp;
  String pin = '';
  bool _closed = false;
  var _failures = 0;
  DateTime _retry = DateTime(2000);
  bool get discoverable => _udp != null;

  Future<void> start({int port = _port}) async {
    if (users.names.isEmpty) throw StateError('No sync users');
    final (cert, key, code) = await Isolate.run(_identity);
    if (_closed) return;
    pin = code;
    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(cert))
      ..usePrivateKeyBytes(utf8.encode(key));
    _server = await SecureServerSocket.bind(
      InternetAddress.anyIPv4,
      port,
      context,
    );
    if (_closed) {
      close();
      return;
    }
    _server!.listen(_accept, onError: (Object _) {});
    try {
      final udp = _udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _server!.port,
        reuseAddress: false,
      );
      if (_closed) {
        close();
        return;
      }
      udp.listen((event) {
        if (event != RawSocketEvent.read || _closed) return;
        final packet = udp.receive();
        if (packet != null &&
            _local(packet.address) &&
            ascii.decode(packet.data, allowInvalid: true) == _probe) {
          try {
            udp.send(ascii.encode('$_probe/host'), packet.address, packet.port);
          } on SocketException {
            return;
          }
        }
      }, onError: (Object _) {});
    } on SocketException {
      _udp = null;
    }
  }

  int get port => _server!.port;
  Future<void> _accept(SecureSocket socket) async {
    if (_closed ||
        !_local(socket.remoteAddress) ||
        _active != null ||
        DateTime.now().isBefore(_retry)) {
      socket.destroy();
      return;
    }
    _active = socket;
    final channel = _Channel(socket, firstLimit: 2048);
    try {
      final auth = await channel.read().timeout(const Duration(seconds: 10));
      final user = auth['user'], password = auth['password'];
      if (user is! String ||
          password is! String ||
          !await users.verify(user, password)) {
        _failures++;
        _retry = DateTime.now().add(
          Duration(seconds: 1 << _failures.clamp(0, 5)),
        );
        await channel.send({'denied': true});
        return;
      }
      if (_closed) return;
      _failures = 0;
      status('Sharing progress with $user…');
      await channel.send({'progress': await progress.snapshot()});
      final incoming = await channel.read();
      if (_closed) return;
      final count = await progress.merge(
        incoming['progress'] as ProgressMap,
        cancelled: () => _closed,
      );
      await channel.send({'updated': count});
      if (!_closed) {
        status('Synced with $user. Updated $count local positions.');
      }
    } catch (_) {
      if (!_closed) status('Connection interrupted. Ready to retry.');
    } finally {
      channel.close();
      _active = null;
    }
  }

  void close() {
    _closed = true;
    _udp?.close();
    _server?.close();
    _active?.destroy();
  }
}

Future<(int, int)> joinHost(
  String ip,
  String pin,
  String user,
  String password,
  ProgressSync progress, {
  int port = _port,
}) async {
  final address = InternetAddress.tryParse(ip);
  if (address == null || !_local(address)) {
    throw const FormatException('Enter a local IPv4 address.');
  }
  final code = pin.replaceAll(RegExp(r'\s|-'), '').toLowerCase();
  if (!RegExp(r'^[0-9a-f]{24}$').hasMatch(code)) {
    throw const FormatException(
      'Enter the 24-character code shown on the host.',
    );
  }
  final socket = await SecureSocket.connect(
    address,
    port,
    context: SecurityContext(),
    onBadCertificate: (certificate) => _pin(certificate.der) == code,
    timeout: const Duration(seconds: 10),
  );
  final channel = _Channel(socket);
  try {
    if (_pin(socket.peerCertificate!.der) != code) {
      throw const FormatException('Incorrect host code.');
    }
    await channel.send({'user': user, 'password': password});
    final reply = await channel.read();
    if (reply['denied'] == true) {
      throw const FormatException('Sign-in failed. Wait a moment and retry.');
    }
    final remote = reply['progress'] as ProgressMap;
    await channel.send({'progress': await progress.snapshot()});
    final ack = await channel.read();
    final updated = ack['updated'] as int;
    return (await progress.merge(remote), updated);
  } finally {
    channel.close();
  }
}
