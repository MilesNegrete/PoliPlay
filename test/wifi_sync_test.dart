import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/progress_sync.dart';
import 'package:poliplay/reader_state_store.dart';
import 'package:poliplay/sync_users.dart';
import 'package:poliplay/video_history.dart';
import 'package:poliplay/wifi_sync.dart';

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
      final host = WifiHost(users, a, print);
      addTearDown(host.close);
      await host.start(port: 0);
      expect(
        await discoverHosts(
          destination: InternetAddress.loopbackIPv4,
          port: host.port,
        ),
        ['127.0.0.1'],
      );
      Future<(int, int)> join(String code, String pass) =>
          joinHost('127.0.0.1', code, 'reader', pass, b, port: host.port);
      await expectLater(
        join('0' * 24, password),
        throwsA(isA<HandshakeException>()),
      );
      await expectLater(
        join(host.pin, 'incorrect password'),
        throwsFormatException,
      );
      expect((await b.reader.load()).positions, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(await join(host.pin, password), (1, 1));
      expect(a.history.resume(a.videos.first.path).inSeconds, 32);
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
