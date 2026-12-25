import 'eink.dart';
import 'device.dart';

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';

import 'android_library.dart';
import 'media_scanner.dart';

Uint8List? epubCover(String path) {
  final input = InputFileStream(path);
  try {
    final archive = ZipDecoder().decodeStream(input);
    final images = archive.files
        .where(
          (f) =>
              f.size < 12000000 &&
              RegExp(
                r'\.(png|jpe?g|webp)$',
                caseSensitive: false,
              ).hasMatch(f.name),
        )
        .toList();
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
          for (final image in images) {
            if (image.name == name) return image.content;
          }
        }
      }
    }
    return images
        .where((f) => f.name.toLowerCase().contains('cover'))
        .firstOrNull
        ?.content;
  } finally {
    input.closeSync();
  }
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
  static Future<void> _pending = Future.value();
  Future<Uint8List?> _load() async {
    try {
      if (kind == 'epub' || kind == 'mobi') {
        final local = await AndroidLibrary.localFile(path);
        return await compute(kind == 'epub' ? epubCover : mobiCover, local);
      }
      if (Platform.isAndroid) {
        return await const MethodChannel('poliplay/android_library')
            .invokeMethod<Uint8List>('artwork', {'uri': path, 'kind': kind});
      }
      if (Platform.isMacOS || Platform.isWindows) {
        final data = await playbackChannel.invokeMapMethod<String, dynamic>(
          'artwork',
          {'path': path, 'kind': kind},
        );
        return data?['bytes'] as Uint8List?;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<Uint8List?> get image {
    final key = '$kind:$path';
    while (_cache.length >=
            (display.device.has(DeviceOption.lowMemory) ? 20 : 100) &&
        !_cache.containsKey(key)) {
      _cache.remove(_cache.keys.first);
    }
    return _cache.putIfAbsent(key, () {
      final result = _pending.then((_) => _load());
      _pending = result.then((_) {});
      return result;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: display, builder: (_, _) => _cover());
  }

  Widget _cover() {
    final video = kind == 'video', music = kind == 'music';
    final fallback = ColoredBox(
      color: const Color(0xffe5ebdc),
      child: Center(
        child: placeholder != null
            ? Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  placeholder!,
                  maxLines: 3,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xff38522a),
                  ),
                ),
              )
            : Icon(
                video
                    ? Icons.movie_outlined
                    : music
                    ? Icons.music_note
                    : Icons.menu_book,
                color: const Color(0xff527137),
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
                      : const ColoredBox(color: Color(0xffe5ebdc)))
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
                      ? const Color(0xff38522a)
                      : Colors.white,
                  child: Icon(
                    selected! ? Icons.check : Icons.circle_outlined,
                    color: selected! ? Colors.white : Colors.black54,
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
