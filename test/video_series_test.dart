import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/organization.dart';

void main() {
  test('video groups and independent sort preferences survive reload', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    Organization create() => Organization(
      () async => File('${dir.path}/org.json'),
      () {},
      (error) => fail('$error'),
    );
    final org = create()
      ..sort = 'Author'
      ..videoSort = 'Series';
    final files = [
      for (final name in ['A', 'B', 'C', 'D', 'E'])
        LibraryMediaFile(path: name, name: name, kind: MediaKind.video),
    ];
    org.data.addAll({
      'video:A': {'Series': 'Show', 'Season': '1', 'Episode': '10'},
      'video:B': {'Series': 'Show', 'Season': '2', 'Episode': '1'},
      'video:C': {'Series': 'Show', 'Season': '1', 'Episode': '2'},
      'video:D': {'Series': 'Another'},
    });
    org.save();
    await org.saved;
    final loaded = create();
    await loaded.load();
    expect(loaded.sort, 'Author');
    final groups = loaded.videoGroups(files);
    expect(groups.keys, ['Another', 'Show', '']);
    expect(groups['Show']!.map((f) => f.name), ['C', 'A', 'B']);
    expect(loaded.videoLabel(files.first), 'S1 E10 A');
    loaded.videoSort = 'Title (Z–A)';
    expect(loaded.videoGroups(files).values.single, files.reversed);
  });
}
