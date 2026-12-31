import 'media_notes.dart';

const missingMedia =
    'This media is unavailable. The timestamp is still in your notes.';

String formatMediaTime(int milliseconds) {
  final duration = Duration(milliseconds: milliseconds.clamp(0, 86400000 * 10));
  String two(int n) => n.toString().padLeft(2, '0');
  if (duration.inHours > 0) {
    return '${duration.inHours}:${two(duration.inMinutes % 60)}:${two(duration.inSeconds % 60)}';
  }
  return '${duration.inMinutes}:${two(duration.inSeconds % 60)}';
}

class MediaLink {
  const MediaLink({
    required this.kind,
    required this.source,
    required this.label,
    this.file,
    this.milliseconds,
  });

  final String kind, source, label;
  final String? file;
  final int? milliseconds;

  bool get isPhoto => kind == 'photo';

  String get href {
    if (isPhoto) return 'poliplay://photo/$source';
    if (kind == 'audiobook') {
      return 'poliplay://time/audiobook/$source/$file/$milliseconds';
    }
    return 'poliplay://time/$kind/$source/$milliseconds';
  }

  String get markdown {
    final safe = label.replaceAll(RegExp(r'[\[\]\r\n]'), ' ').trim();
    return '> [${safe.isEmpty ? kind : safe}]($href)';
  }

  static final _key = RegExp(r'^[0-9a-f]{16}$');
  static final _markdown = RegExp(
    r'\[([^\]\r\n]+)\]\((poliplay://(?:time|photo)/[^)\s]+)\)',
  );

  static MediaLink? fromHref(String href, {String label = ''}) {
    final value = href.trim();
    final photo = RegExp(r'^poliplay://photo/([0-9a-f]{16})$')
        .firstMatch(value);
    if (photo != null) {
      return MediaLink(
        kind: 'photo',
        source: photo[1]!,
        label: label.isEmpty ? 'Photo' : label,
      );
    }
    final timed = RegExp(
      r'^poliplay://time/(video|music)/([0-9a-f]{16})/(\d+)$',
    ).firstMatch(value);
    if (timed != null) {
      final ms = int.parse(timed[3]!);
      return MediaLink(
        kind: timed[1]!,
        source: timed[2]!,
        milliseconds: ms,
        label: label.isEmpty ? formatMediaTime(ms) : label,
      );
    }
    final book = RegExp(
      r'^poliplay://time/audiobook/([0-9a-f]{16})/([0-9a-f]{16})/(\d+)$',
    ).firstMatch(value);
    if (book == null) return null;
    final ms = int.parse(book[3]!);
    return MediaLink(
      kind: 'audiobook',
      source: book[1]!,
      file: book[2]!,
      milliseconds: ms,
      label: label.isEmpty ? formatMediaTime(ms) : label,
    );
  }

  static List<MediaLink> parse(String markdown) => [
    for (final match in _markdown.allMatches(markdown))
      ?fromHref(match[2]!, label: match[1]!),
  ];

  bool get valid {
    if (!_key.hasMatch(source) || label.trim().isEmpty) return false;
    if (isPhoto) return file == null && milliseconds == null;
    if (milliseconds == null || milliseconds! < 0) return false;
    if (kind == 'audiobook') return file != null && _key.hasMatch(file!);
    return kind == 'video' || kind == 'music';
  }

  factory MediaLink.moment({
    required String kind,
    required String path,
    required int milliseconds,
    String? filePath,
    String? label,
  }) {
    final time = formatMediaTime(milliseconds);
    return MediaLink(
      kind: kind,
      source: mediaSourceKey(path),
      file: filePath == null ? null : mediaSourceKey(filePath),
      milliseconds: milliseconds,
      label: label ?? time,
    );
  }

  factory MediaLink.photo({required String path, required String name}) =>
      MediaLink(kind: 'photo', source: mediaSourceKey(path), label: name);
}
