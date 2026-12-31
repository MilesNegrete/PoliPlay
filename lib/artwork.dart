import 'eink.dart';
import 'device.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

import 'android_library.dart';
import 'book_cover.dart';
import 'cbz_archive.dart';
import 'media_scanner.dart';
import 'zip_range.dart';

Uint8List? epubCover(String path) {
  final input = InputFileStream(path);
  try {
    final archive = ZipDecoder().decodeStream(input);
    for (final opf in archive.files.where(
      (f) => f.name.endsWith('.opf') && f.size < 2000000,
    )) {
      final doc = XmlDocument.parse(utf8.decode(opf.content));
      final id =
          doc
              .findAllElements('meta')
              .where((m) => m.getAttribute('name') == 'cover')
              .firstOrNull
              ?.getAttribute('content') ??
          'cover';
      for (final item in doc.findAllElements('item')) {
        if (item.getAttribute('id') == id ||
            item.getAttribute('properties')?.contains('cover-image') == true) {
          final name = Uri(path: opf.name)
              .resolve(item.getAttribute('href') ?? '')
              .pathSegments
              .join('/');
          final image = archive.findFile(name);
          if (image != null && image.size < 12000000) return image.content;
        }
      }
    }
    return archive.files
        .where(
          (f) =>
              f.size < 12000000 &&
              f.name.toLowerCase().contains('cover') &&
              RegExp(
                r'\.(png|jpe?g|webp)$',
                caseSensitive: false,
              ).hasMatch(f.name),
        )
        .firstOrNull
        ?.content;
  } finally {
    input.closeSync();
  }
}

Future<Uint8List?> epubCoverFromUri(String uri) async {
  final size = await AndroidLibrary.fileSize(uri);
  Future<Map<String, Uint8List>> read(bool Function(String name) want) =>
      zipReadFiles(
        (offset, length) => AndroidLibrary.readRange(uri, offset, length),
        size,
        want,
      );
  final meta = await read(
    (name) =>
        name == 'META-INF/container.xml' || name.toLowerCase().endsWith('.opf'),
  );
  String? coverName;
  for (final entry in meta.entries.where((e) => e.key.endsWith('.opf'))) {
    final doc = XmlDocument.parse(utf8.decode(entry.value));
    final id =
        doc
            .findAllElements('meta')
            .where((m) => m.getAttribute('name') == 'cover')
            .firstOrNull
            ?.getAttribute('content') ??
        'cover';
    for (final item in doc.findAllElements('item')) {
      if (item.getAttribute('id') == id ||
          item.getAttribute('properties')?.contains('cover-image') == true) {
        coverName = Uri(path: entry.key)
            .resolve(item.getAttribute('href') ?? '')
            .pathSegments
            .join('/');
        break;
      }
    }
  }
  if (coverName != null) {
    final image = (await read((name) => name == coverName))[coverName];
    if (image != null && image.length < 12000000) return image;
  }
  final images = await read(
    (name) =>
        name.toLowerCase().contains('cover') &&
        RegExp(r'\.(png|jpe?g|webp)$', caseSensitive: false).hasMatch(name),
  );
  return images.values.firstOrNull;
}

Future<Uint8List?> cbzCoverFromUri(String uri) async {
  final size = await AndroidLibrary.fileSize(uri);
  Future<Uint8List> read(int offset, int length) =>
      AndroidLibrary.readRange(uri, offset, length);
  final pages = [
    for (final entry in await zipListEntries(read, size))
      if (isComicPageName(entry.name)) entry,
  ]..sort((a, b) => naturalCompare(a.name, b.name));
  final named = pages.where((entry) {
    final base = entry.name.replaceAll('\\', '/').split('/').last.toLowerCase();
    return base.contains('cover');
  });
  for (final entry in [...named, ...pages]) {
    final bytes = await zipReadEntry(
      read,
      size,
      entry,
      maxCompressed: 12000000,
    );
    if (bytes != null && bytes.isNotEmpty && bytes.length < 12000000) {
      return bytes;
    }
  }
  return null;
}

// EXTH 201 gives the cover offset relative to the first image record.
Uint8List? mobiCover(String path) {
  final file = File(path).openSync();
  try {
    final header = ByteData.sublistView(file.readSync(1024 * 1024));
    final count = header.getUint16(76);
    int offset(int index) => header.getUint32(78 + index * 8);
    final mobi = offset(0) + 16;
    if (header.getUint32(mobi) != 0x4d4f4249) return null;
    final ext = mobi + header.getUint32(mobi + 4);
    if (header.getUint32(ext) != 0x45585448) return null;
    var p = ext + 12;
    for (var i = 0; i < header.getUint32(ext + 8); i++) {
      final size = header.getUint32(p + 4);
      if (size < 8 || p + size > header.lengthInBytes) return null;
      if (header.getUint32(p) == 201 && size >= 12) {
        final index = header.getUint32(mobi + 92) + header.getUint32(p + 8);
        if (index >= count) return null;
        final start = offset(index);
        final end = index + 1 < count ? offset(index + 1) : file.lengthSync();
        if (end <= start || end - start > 12000000) return null;
        file.setPositionSync(start);
        return file.readSync(end - start);
      }
      p += size;
    }
    return null;
  } finally {
    file.closeSync();
  }
}

class Artwork extends StatelessWidget {
  const Artwork(
    this.path,
    this.kind, {
    super.key,
    this.size = 48,
    this.placeholder,
  });
  final String path, kind;
  final double size;
  final String? placeholder;
  static final _cache = <String, Future<Uint8List?>>{};
  static void clearCache() => _cache.clear();
  static int _active = 0;
  static final _waiters = <Completer<void>>[];

  static Future<void> _acquire() async {
    final limit = display.device.has(DeviceOption.lowMemory) ? 2 : 4;
    if (_active < limit) {
      _active++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
  }

  static void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeAt(0).complete();
    } else if (_active > 0) {
      _active--;
    }
  }

  Future<File?> _cacheFile() async {
    try {
      final root = await getApplicationSupportDirectory();
      final dir = Directory('${root.path}/poliplay/thumbs');
      await dir.create(recursive: true);
      var stamp = path;
      if (!AndroidLibrary.isContentUri(path)) {
        final stat = await File(path).stat();
        stamp = '$path:${stat.size}:${stat.modified.millisecondsSinceEpoch}';
      }
      final key = sha256.convert(utf8.encode('$kind:$stamp')).toString();
      return File('${dir.path}/$key');
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _load() async {
    try {
      if (kind == 'epub' ||
          kind == 'mobi' ||
          kind == 'pdf' ||
          kind == 'cbz') {
        final custom = await loadBookCover(path);
        if (custom != null) return custom;
      }
      final cached = await _cacheFile();
      if (cached != null && await cached.exists()) {
        final bytes = await cached.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      }
      Uint8List? bytes;
      if (kind == 'epub' && AndroidLibrary.isContentUri(path)) {
        bytes = await epubCoverFromUri(path);
      } else if (kind == 'cbz' && AndroidLibrary.isContentUri(path)) {
        bytes = await cbzCoverFromUri(path);
      } else if (kind == 'epub' || kind == 'mobi' || kind == 'cbz') {
        final local = await AndroidLibrary.localFile(path);
        bytes = await compute(switch (kind) {
          'epub' => epubCover,
          'cbz' => cbzCover,
          _ => mobiCover,
        }, local);
      } else if (Platform.isAndroid) {
        bytes = await const MethodChannel('poliplay/android_library')
            .invokeMethod<Uint8List>('artwork', {'uri': path, 'kind': kind});
      } else if (Platform.isMacOS || Platform.isWindows) {
        final data = await playbackChannel.invokeMapMethod<String, dynamic>(
          'artwork',
          {'path': path, 'kind': kind},
        );
        bytes = data?['bytes'] as Uint8List?;
      }
      if (cached != null && bytes != null && bytes.isNotEmpty) {
        unawaited(
          cached.writeAsBytes(bytes, flush: false).catchError((_) => cached),
        );
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> get image {
    final key = '$kind:$path';
    while (_cache.length >=
            (display.device.has(DeviceOption.lowMemory) ? 20 : 100) &&
        !_cache.containsKey(key)) {
      _cache.remove(_cache.keys.first);
    }
    return _cache.putIfAbsent(key, () async {
      await _acquire();
      try {
        return await _load();
      } finally {
        _release();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([display, bookCoversChanged]),
      builder: (_, _) => _cover(),
    );
  }

  Widget _cover() {
    final video = kind == 'video', music = kind == 'music';
    final fallback = ColoredBox(
      color: display.palette.art,
      child: Center(
        child: placeholder != null
            ? Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  placeholder!,
                  maxLines: 3,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: display.palette.artInk,
                  ),
                ),
              )
            : Icon(
                video
                    ? Icons.movie_outlined
                    : music
                    ? Icons.music_note
                    : Icons.menu_book,
                color: display.palette.accentInk,
                size: size * .48,
              ),
      ),
    );
    if (display.enabled && display.covers == CoverStyle.hidden) {
      return SizedBox.square(dimension: size, child: fallback);
    }
    final art = ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: video ? size * 1.6 : size,
        height: music || video ? size : size * 1.43,
        child: FutureBuilder<Uint8List?>(
          key: ValueKey(path),
          future: image,
          builder: (_, snapshot) {
            final data = snapshot.data;
            return data == null || data.isEmpty
                ? (snapshot.connectionState == ConnectionState.done
                      ? fallback
                      : ColoredBox(color: display.palette.art))
                : Image.memory(
                    data,
                    fit: BoxFit.cover,
                    cacheWidth:
                        (size *
                                (display.device.has(DeviceOption.lowMemory)
                                    ? 1
                                    : 2))
                            .round(),
                    errorBuilder: (_, _, _) => fallback,
                  );
          },
        ),
      ),
    );
    if (!display.enabled) return art;
    return Container(
      foregroundDecoration: BoxDecoration(border: Border.all()),
      child: display.covers == CoverStyle.grayscale
          ? ColorFiltered(
              colorFilter: const ColorFilter.matrix([
                .299,
                .587,
                .114,
                0,
                0,
                .299,
                .587,
                .114,
                0,
                0,
                .299,
                .587,
                .114,
                0,
                0,
                0,
                0,
                0,
                1,
                0,
              ]),
              child: art,
            )
          : art,
    );
  }
}

SliverGridDelegate artworkLayout(String kind) =>
    SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: kind == 'video' ? 270 : 175,
      childAspectRatio: switch (kind) {
        'music' => 1,
        'video' => 1.6,
        _ => 1 / 1.43,
      },
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
    );

class StackedArtworkTile extends StatelessWidget {
  const StackedArtworkTile({
    super.key,
    required this.covers,
    required this.label,
    required this.onTap,
    this.selected,
    this.count,
  });
  final List<(String path, String kind, String label)> covers;
  final String label;
  final VoidCallback onTap;
  final bool? selected;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final shown = covers.length <= 3
        ? covers
        : covers.sublist(covers.length - 3);
    final layers = shown.length;
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        triggerMode: TooltipTriggerMode.manual,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (var i = layers - 1; i >= 0; i--)
                Positioned(
                  left: (layers - 1 - i) * 5.0,
                  top: (layers - 1 - i) * 5.0,
                  right: i * 5.0,
                  bottom: i * 5.0,
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final cover = shown[i];
                      return Artwork(
                        cover.$1,
                        cover.$2,
                        size: box.maxWidth,
                        placeholder: cover.$3,
                      );
                    },
                  ),
                ),
              if (count != null && count! > 1)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      child: Text(
                        '$count',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              if (selected != null)
                Positioned(
                  top: 6,
                  right: 6,
                  child: CircleAvatar(
                    radius: 13,
                    backgroundColor: selected!
                        ? display.palette.artInk
                        : display.palette.card,
                    child: Icon(
                      selected! ? Icons.check : Icons.circle_outlined,
                      color: selected!
                          ? display.palette.card
                          : display.palette.muted,
                      size: 19,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ArtworkTile extends StatelessWidget {
  const ArtworkTile(
    this.path,
    this.kind,
    this.label, {
    super.key,
    required this.onTap,
    this.selected,
  });
  final String path, kind, label;
  final VoidCallback onTap;
  final bool? selected;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    selected: selected,
    onTap: onTap,
    excludeSemantics: true,
    child: Tooltip(
      message: label,
      triggerMode: TooltipTriggerMode.manual,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (_, box) =>
                  Artwork(path, kind, size: box.maxWidth, placeholder: label),
            ),
            if (selected != null)
              Positioned(
                top: 6,
                right: 6,
                child: CircleAvatar(
                  radius: 13,
                  backgroundColor: selected!
                      ? display.palette.artInk
                      : display.palette.card,
                  child: Icon(
                    selected! ? Icons.check : Icons.circle_outlined,
                    color: selected!
                        ? display.palette.card
                        : display.palette.muted,
                    size: 19,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
