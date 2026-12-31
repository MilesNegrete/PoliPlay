import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:galley/galley.dart' as galley;
import 'package:html/parser.dart' as html;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'android_library.dart';
import 'artwork.dart';
import 'cbz_archive.dart';
import 'epub_scanner.dart';
import 'local_pdf.dart';
import 'mobi_reader.dart';

const _coverLimit = 12000000;
const _coverEdge = 800.0;

final bookCoversChanged = ValueNotifier<int>(0);

@visibleForTesting
Directory? coverDirectoryOverride;

class CoverCandidate {
  const CoverCandidate(this.label, this.load);
  final String label;
  final Future<Uint8List?> Function() load;
}

class CoverSource {
  CoverSource(this.candidates, [this._close]);
  final List<CoverCandidate> candidates;
  final Future<void> Function()? _close;
  Future<void> close() async => _close?.call();
}

Future<Directory> _coverDirectory() async {
  final override = coverDirectoryOverride;
  if (override != null) return override.create(recursive: true);
  final root = await getApplicationSupportDirectory();
  return Directory('${root.path}/poliplay/covers').create(recursive: true);
}

String _coverKey(String path) => sha256.convert(utf8.encode(path)).toString();

Future<File> _coverFile(String path) async =>
    File('${(await _coverDirectory()).path}/${_coverKey(path)}');

void _coversUpdated() {
  Artwork.clearCache();
  bookCoversChanged.value++;
}

Future<Uint8List?> loadBookCover(String path) async {
  try {
    final file = await _coverFile(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

Future<void> saveBookCover(String path, Uint8List bytes) async {
  if (bytes.isEmpty || bytes.length > _coverLimit) {
    throw const FormatException('This image cannot be used as a cover.');
  }
  final file = await _coverFile(path);
  await file.writeAsBytes(bytes, flush: true);
  _coversUpdated();
}

Future<void> clearBookCover(String path) async {
  try {
    final file = await _coverFile(path);
    if (await file.exists()) await file.delete();
  } catch (_) {}
  _coversUpdated();
}

Future<void> moveBookCovers(Map<String, String> paths) async {
  for (final entry in paths.entries) {
    try {
      final from = await _coverFile(entry.key);
      if (!await from.exists()) continue;
      final to = await _coverFile(entry.value);
      if (await to.exists()) await to.delete();
      await from.rename(to.path);
    } catch (_) {}
  }
  _coversUpdated();
}

Future<void> applyBookCover(
  BuildContext context,
  String path,
  Uint8List bytes,
) async {
  try {
    await saveBookCover(path, bytes);
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Cover updated.')));
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not set the cover. $error')));
    }
  }
}

Future<Uint8List?> pdfPageCover(PdfPage page) async {
  final longest = page.width > page.height ? page.width : page.height;
  final scale = longest <= 0 ? 1.0 : _coverEdge / longest;
  final rendered = await page.render(
    fullWidth: page.width * scale,
    fullHeight: page.height * scale,
  );
  if (rendered == null) return null;
  try {
    final image = await rendered.createImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    rendered.dispose();
  }
}

bool _imageName(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.png') ||
      lower.endsWith('.gif') ||
      lower.endsWith('.webp') ||
      lower.endsWith('.bmp');
}

bool _imageType(String mediaType) {
  final type = mediaType.toLowerCase();
  return type.startsWith('image/') && !type.contains('svg');
}

String _resolveHref(String chapter, String href) {
  final cleaned = href.split('#').first.split('?').first;
  if (cleaned.isEmpty) return '';
  return Uri(path: chapter).resolve(cleaned).pathSegments.join('/');
}

Future<List<CoverCandidate>> chapterCoverCandidates(
  galley.EpubBook book,
  int spine,
) async {
  if (spine < 0 || spine >= book.spine.items.length) return [];
  final chapter = book.spine.items[spine].item.path;
  final document = html.parse(await book.resourceText(chapter));
  final hrefs = <String>{};
  for (final image in document.querySelectorAll('img, image')) {
    final href =
        image.attributes['src'] ??
        image.attributes['href'] ??
        image.attributes['xlink:href'];
    if (href == null) continue;
    final path = _resolveHref(chapter, href);
    if (path.isNotEmpty) hrefs.add(path);
  }
  return [
    for (final path in hrefs)
      CoverCandidate(path.split('/').last, () async {
        try {
          final bytes = await book.resource(path);
          return bytes.isEmpty || bytes.length > _coverLimit ? null : bytes;
        } catch (_) {
          return null;
        }
      }),
  ];
}

List<CoverCandidate> manifestCoverCandidates(galley.EpubBook book) => [
  for (final item in book.manifest.values)
    if (_imageType(item.mediaType))
      CoverCandidate(item.path.split('/').last, () async {
        try {
          final bytes = await book.resource(item.path);
          return bytes.isEmpty || bytes.length > _coverLimit ? null : bytes;
        } catch (_) {
          return null;
        }
      }),
];

Future<CoverSource> openCoverSource(String path, String format) async {
  final local = await AndroidLibrary.localFile(path);
  return switch (format) {
    'pdf' => _pdfSource(local),
    'cbz' => _cbzSource(local),
    'mobi' => _epubSource(await _mobiEpub(local)),
    _ => _epubSource(local),
  };
}

Future<String> _mobiEpub(String path) async {
  final cached = await cachedMobiEpub(path);
  if (cached != null) return cached;
  throw const FileSystemException('This MOBI book could not be opened.');
}

Future<CoverSource> _pdfSource(String path) async {
  await pdfrxFlutterInitialize();
  final document = await LocalPdf(path).loadDocument((_, [total]) {});
  return CoverSource([
    for (final page in document.pages)
      CoverCandidate('Page ${page.pageNumber}', () => pdfPageCover(page)),
  ], document.dispose);
}

CoverSource _cbzSource(String path) {
  final archive = CbzArchive.open(path);
  return CoverSource([
    for (var i = 0; i < archive.pages.length; i++)
      CoverCandidate('Page ${i + 1}', () async {
        try {
          final bytes = archive.pageBytes(i);
          return bytes.isEmpty || bytes.length > _coverLimit ? null : bytes;
        } catch (_) {
          return null;
        }
      }),
  ], () async => archive.close());
}

CoverSource _epubSource(String path) {
  final input = InputFileStream(path);
  try {
    final archive = ZipDecoder().decodeStream(input);
    final names = [
      for (final file in archive.files)
        if (file.isFile && _imageName(file.name) && file.size < _coverLimit)
          file.name,
    ]..sort();
    return CoverSource([
      for (final name in names)
        CoverCandidate(name.split('/').last, () async {
          final bytes = archive.findFile(name)?.content;
          return bytes == null || bytes.isEmpty || bytes.length > _coverLimit
              ? null
              : bytes;
        }),
    ], () async => input.closeSync());
  } catch (_) {
    input.closeSync();
    rethrow;
  }
}

Future<void> chooseBookCover(BuildContext context, EpubBook book) async {
  CoverSource? source;
  try {
    source = await openCoverSource(book.path, book.format);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not read cover images. $error')),
      );
    }
    return;
  }
  try {
    if (!context.mounted) return;
    final custom = await loadBookCover(book.path);
    if (!context.mounted) return;
    final candidates = source.candidates;
    final chosen = await showDialog<Uint8List>(
      context: context,
      builder: (dialog) => _CoverPicker(
        title: book.title,
        candidates: candidates,
        canRestore: custom != null,
      ),
    );
    if (!context.mounted || chosen == null) return;
    if (chosen.isEmpty) {
      await clearBookCover(book.path);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Original cover restored.')),
        );
      }
      return;
    }
    await applyBookCover(context, book.path, chosen);
  } finally {
    await source.close();
  }
}

Future<void> offerCoverChoices(
  BuildContext context,
  String path,
  List<CoverCandidate> candidates,
) async {
  if (candidates.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('No image is available to use as the cover.'),
      ),
    );
    return;
  }
  if (candidates.length == 1) {
    final bytes = await candidates.single.load();
    if (bytes == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This image could not be used as the cover.'),
          ),
        );
      }
      return;
    }
    if (context.mounted) await applyBookCover(context, path, bytes);
    return;
  }
  final chosen = await showDialog<Uint8List>(
    context: context,
    builder: (dialog) => _CoverPicker(
      title: 'Set as cover',
      candidates: candidates,
      canRestore: false,
    ),
  );
  if (chosen != null && chosen.isNotEmpty && context.mounted) {
    await applyBookCover(context, path, chosen);
  }
}

class _CoverPicker extends StatefulWidget {
  const _CoverPicker({
    required this.title,
    required this.candidates,
    required this.canRestore,
  });
  final String title;
  final List<CoverCandidate> candidates;
  final bool canRestore;

  @override
  State<_CoverPicker> createState() => _CoverPickerState();
}

class _CoverPickerState extends State<_CoverPicker> {
  final _loaded = <int, Future<Uint8List?>>{};

  Future<Uint8List?> _load(int index) =>
      _loaded[index] ??= widget.candidates[index].load();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title, overflow: TextOverflow.ellipsis),
    content: SizedBox(
      width: 460,
      height: 420,
      child: widget.candidates.isEmpty
          ? const Center(child: Text('No cover images were found in this book.'))
          : GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 140,
                childAspectRatio: 0.7,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
              ),
              itemCount: widget.candidates.length,
              itemBuilder: (_, i) {
                final candidate = widget.candidates[i];
                return InkWell(
                  onTap: () async {
                    final bytes = await _load(i);
                    if (context.mounted && bytes != null) {
                      Navigator.pop(context, bytes);
                    }
                  },
                  child: Column(
                    children: [
                      Expanded(
                        child: FutureBuilder<Uint8List?>(
                          future: _load(i),
                          builder: (_, snapshot) {
                            final data = snapshot.data;
                            if (data == null) {
                              return const ColoredBox(color: Color(0x11000000));
                            }
                            return Image.memory(data, fit: BoxFit.cover);
                          },
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        candidate.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                );
              },
            ),
    ),
    actions: [
      if (widget.canRestore)
        TextButton(
          onPressed: () => Navigator.pop(context, Uint8List(0)),
          child: const Text('Use original cover'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}
