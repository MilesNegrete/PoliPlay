import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/progress_sync.dart';
import 'package:poliplay/reader_state_store.dart';
import 'package:poliplay/sync_users.dart';
import 'package:poliplay/video_history.dart';
import 'package:poliplay/wifi_sync.dart';
import 'package:poliplay/pair_store.dart';
import 'package:poliplay/auto_sync.dart';

void main() {
  test(
    'TLS sync verifies host and user, merges only matching read/watch progress',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      Future<ProgressSync> device(String name) async {
        final root = await Directory('${dir.path}/$name').create();
        final pdf = await File('${root.path}/$name.pdf')
            .writeAsString('same book');
        final video = await File('${root.path}/$name.mp4')
            .writeAsString('same video');
        final history = VideoHistory();
        await history.load(File('${root.path}/history'));
        return ProgressSync(
          [EpubBook(path: pdf.path, title: 'Private title', format: 'pdf')],
          [
            LibraryMediaFile(
              path: video.path,
              name: 'Private',
              kind: MediaKind.video,
            ),
          ],
          ReaderStateStore(directory: root),
          history,
          (_) => 'M',
        );
      }

      final a = await device('host'), b = await device('client');
      await a.reader.savePosition(
        'pdf:${a.books.first.path}',
        {'page': 15, 'extra': 'private'},
        progress: 0.5,
        path: a.books.first.path,
      );
      await b.history.save(b.videos.first.path, const Duration(seconds: 32));
      await a.history.save(a.videos.first.path, const Duration(seconds: 3));
      expect((await a.snapshot()).toString(), isNot(contains('private')));
      final file = File('${dir.path}/users');
      const password = 'a long test password';
      await SyncUsers(file).add('reader', password);
      expect(await file.readAsString(), isNot(contains(password)));
      final users = SyncUsers(file);
      await users.load();
      final hostFile = File('${dir.path}/host-pair');
      final clientFile = File('${dir.path}/client-pair');
      final memory = PairStore(hostFile);
      final host = WifiHost(users, memory, () => a, print);
      addTearDown(host.close);
      await host.start(port: 0);
      expect(
        await discoverHosts(
          destination: InternetAddress.loopbackIPv4,
          port: host.port,
        ),
        ['127.0.0.1'],
      );
      const ip = '127.0.0.1';
      await expectLater(
        host.invite('reader', 'incorrect password', [ip]),
        throwsFormatException,
      );
      final code = await host.invite('reader', password, [ip]);
      await expectLater(
        joinHost(ip, '0' * 64, newSecret(), b, port: host.port),
        throwsA(isA<HandshakeException>()),
      );
      expect((await b.reader.load()).positions, isEmpty);
      final client = AutoSync(
        users,
        PairStore(clientFile),
        () => b,
        () {},
        port: host.port,
      );
      await client.tick(scan: code);
      expect(client.status, contains('Synced'));
      client.dispose();
      expect(memory.devices, hasLength(1));
      expect(host.inviting, isFalse);
      await expectLater(
        joinHost(
          ip,
          code.pin,
          newSecret(),
          b,
          invite: code.invite,
          label: 'replay',
          port: host.port,
        ),
        throwsFormatException,
      );
      expect(await hostFile.readAsString(), isNot(contains(password)));
      expect(await clientFile.readAsString(), isNot(contains(password)));
      host.close();
      final restoredHost = PairStore(hostFile);
      final restoredClient = PairStore(clientFile);
      await restoredHost.load();
      await restoredClient.load();
      final server = WifiHost(users, restoredHost, () => a, print);
      await server.start(port: 0);
      addTearDown(server.close);
      expect(server.pin, code.pin);
      final reconnect = AutoSync(
        users,
        restoredClient,
        () => b,
        () {},
        port: server.port,
      );
      addTearDown(reconnect.dispose);
      await a.history.save(a.videos.first.path, const Duration(seconds: 45));
      await reconnect.start();
      expect(b.history.resume(b.videos.first.path).inSeconds, 45);
      await reconnect.pause(true);
      await a.history.save(a.videos.first.path, const Duration(seconds: 52));
      await reconnect.tick();
      expect(b.history.resume(b.videos.first.path).inSeconds, 45);
      await reconnect.pause(false);
      expect(b.history.resume(b.videos.first.path).inSeconds, 52);
      await restoredHost.forget(restoredHost.devices.keys.single);
      await reconnect.tick();
      expect(reconnect.status, contains('revoked'));
      expect(a.history.resume(a.videos.first.path).inSeconds, 52);
      expect(
        (await b.reader.load())
            .positions['pdf:${b.books.first.path}']['position'],
        {'page': 15},
      );
      expect(await b.merge(await a.snapshot()), 0);
      final videoKey = (await a.snapshot()).keys.singleWhere(
        (key) => key.startsWith('M'),
      );
      expect(await b.merge({videoKey.replaceFirst('M', 'S'): 50000}), 0);
      expect(
        await b.merge({'${videoKey.split(':').first}:different': 50000}),
        0,
      );
      expect(await b.merge({videoKey: -1}), 0);
      await users.remove('reader');
      expect(await users.verify('reader', password), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
