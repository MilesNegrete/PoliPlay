import 'library_actions.dart';
import 'media_serial.dart';
import 'isbn_lookup.dart';
import 'reader_metadata.dart';

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'epub_scanner.dart';
import 'media_scanner.dart';
import 'photo_scanner.dart';

class Organization {
  final data = <String, Map<String, String>>{};
  final quotePaths = <String, String>{};
  final lastOpened = <String, int>{};

  final seriesCovers = <String, String>{};

  EpubBook frontBook(List<EpubBook> members, Map<String, double> progress) {
    final pinned = seriesCovers[members.first.fields['series']];
    return members.firstWhere(
      (b) => b.path == pinned,
      orElse: () => seriesCover(members, progress),
    );
  }

  void setSeriesCover(String series, String? path) {
    if (path == null) {
      seriesCovers.remove(series);
    } else {
      seriesCovers[series] = path;
    }
    save();
  }

  void moveBooks(Map<String, String> paths) {
    seriesCovers.updateAll((_, path) => paths[path] ?? path);
    quotePaths.updateAll((key, path) => paths[path] ?? path);
    for (final entry in paths.entries) {
      quotePaths[entry.key] = entry.value;
      final fields = data.remove('books:${entry.key}');
      final key = 'books:${entry.value}';
      data.remove(key);
      if (fields != null) data[key] = fields;
      final opened = lastOpened.remove('books:${entry.key}');
      if (opened != null) lastOpened[key] = opened;
    }
    quotePaths.removeWhere((key, path) => key == path);
    save();
  }

  void recordOpened(String kind, String id, {DateTime? at}) {
    final now = (at ?? DateTime.now()).millisecondsSinceEpoch;
    final latest = lastOpened.values.fold<int>(0, (m, v) => v > m ? v : m);
    lastOpened['$kind:$id'] = now > latest ? now : latest + 1;
    save();
  }

  int openedAt(String kind, String id) => lastOpened['$kind:$id'] ?? 0;

  final filters = <String, String>{};
  static const sorts = [
    'Title',
    'Last read',
    'Series',
    'Author',
    'File location',
    'Format',
    'Word count',
  ];
  bool setupDismissed = false;
  final hiddenSections = <String>{};
  final artworkViews = <String>{};
  void toggleArtwork(String kind) {
    if (!artworkViews.add(kind)) artworkViews.remove(kind);
    save();
  }

  static const videoSorts = [
    'Title',
    'Title (Z–A)',
    'Last watched',
    'Series',
    'Folder',
    'Format',
  ];
  String videoSort = 'Title';
  static const musicSorts = [
    'Title',
    'Last listened to',
    'Artist',
    'Album',
  ];
  String musicSort = 'Title';
  static const audiobookSorts = [
    'Title',
    'Last listened to',
  ];
  String audiobookSort = 'Title';
  static const pictureSorts = [
    'Title',
    'Last viewed',
  ];
  String pictureSort = 'Title';

  int compareMusic(LibraryMediaFile a, LibraryMediaFile b) {
    int compareText(String x, String y) =>
        x.toLowerCase().compareTo(y.toLowerCase());
    if (musicSort == 'Last listened to') {
      final recency = openedAt(
        'music',
        b.path,
      ).compareTo(openedAt('music', a.path));
      if (recency != 0) return recency;
    } else if (musicSort == 'Artist') {
      final artist = compareText(a.artistName, b.artistName);
      if (artist != 0) return artist;
      final album = compareText(a.albumName, b.albumName);
      if (album != 0) return album;
      if (a.number != b.number) return a.number.compareTo(b.number);
    } else if (musicSort == 'Album') {
      final album = compareText(a.albumName, b.albumName);
      if (album != 0) return album;
      if (a.number != b.number) return a.number.compareTo(b.number);
    }
    final title = compareText(a.displayName, b.displayName);
    return title != 0 ? title : a.path.compareTo(b.path);
  }

  int comparePictures(LibraryPhoto a, LibraryPhoto b) {
    if (pictureSort == 'Last viewed') {
      final recency = openedAt(
        'pictures',
        b.path,
      ).compareTo(openedAt('pictures', a.path));
      if (recency != 0) return recency;
    }
    final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return name != 0 ? name : a.path.compareTo(b.path);
  }

  String videoSeries(LibraryMediaFile f) =>
      data['video:${f.path}']?['Series'] ?? '';

  String videoLabel(LibraryMediaFile f) {
    final fields = data['video:${f.path}'];
    return [
      if ((fields?['Season'] ?? '').isNotEmpty) 'S${fields!['Season']}',
      if ((fields?['Episode'] ?? '').isNotEmpty) 'E${fields!['Episode']}',
      f.displayName,
    ].join(' ');
  }

  Map<String, List<LibraryMediaFile>> videoGroups(
    Iterable<LibraryMediaFile> files, {
    Iterable<String> recent = const [],
  }) {
    final groups = <String, List<LibraryMediaFile>>{};
    final series = videoSort == 'Series';
    for (final f in files) {
      (groups[series ? videoSeries(f) : ''] ??= []).add(f);
    }
    final recentRank = <String, int>{};
    var rank = 0;
    for (final path in recent) {
      recentRank.putIfAbsent(path, () => rank++);
    }
    int compareText(String a, String b) =>
        a.toLowerCase().compareTo(b.toLowerCase());
    int number(LibraryMediaFile f, String field) =>
        int.tryParse(data['video:${f.path}']?[field] ?? '') ?? 0x7fffffff;
    for (final group in groups.values) {
      group.sort((a, b) {
        if (series && videoSeries(a).isNotEmpty) {
          for (final field in ['Season', 'Episode']) {
            final order = number(a, field).compareTo(number(b, field));
            if (order != 0) return order;
          }
        }
        if (videoSort == 'Last watched') {
          final recency = openedAt(
            'video',
            b.path,
          ).compareTo(openedAt('video', a.path));
          if (recency != 0) return recency;
          final aRank = recentRank[a.path];
          final bRank = recentRank[b.path];
          if (aRank != null || bRank != null) {
            if (aRank == null) return 1;
            if (bRank == null) return -1;
            final fallback = aRank.compareTo(bRank);
            if (fallback != 0) return fallback;
          }
        }
        final order = switch (videoSort) {
          'Folder' => compareText(a.folder ?? '', b.folder ?? ''),
          'Format' => compareText(
            a.name.split('.').last,
            b.name.split('.').last,
          ),
          _ => 0,
        };
        if (order != 0) return order;
        final title = compareText(a.displayName, b.displayName);
        if (title == 0) return a.path.compareTo(b.path);
        return videoSort == 'Title (Z–A)' ? -title : title;
      });
    }
    final names = groups.keys.where((name) => name.isNotEmpty).toList()
      ..sort(compareText);
    return {
      for (final name in names) name: groups[name]!,
      if (groups.containsKey('')) '': groups['']!,
    };
  }

  String sort = 'Title';
  bool get bySeries => sort == 'Series';
  int compareBooks(EpubBook a, EpubBook b) {
    if (bySeries) return compare(a, b);
    if (sort == 'Last read') {
      final recency = openedAt(
        'books',
        b.path,
      ).compareTo(openedAt('books', a.path));
      if (recency != 0) return recency;
    }
    String key(EpubBook book) => switch (sort) {
      'Author' => book.author ?? '\uffff',
      'File location' =>
        book.path.startsWith('content://')
            ? Uri.tryParse(book.path)?.pathSegments.lastOrNull ?? book.path
            : book.path,
      'Format' => book.format,
      _ => book.title,
    };
    final result = sort == 'Word count'
        ? b.wordCount.compareTo(a.wordCount)
        : key(a).toLowerCase().compareTo(key(b).toLowerCase());
    if (result != 0) return result;
    final title = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return title != 0 ? title : a.path.compareTo(b.path);
  }

  final Future<File> Function() storage;
  final VoidCallback changed;
  final ValueChanged<Object> failed;
  Organization(this.storage, this.changed, this.failed);

  Future<void> load() async {
    final file = await storage();
    if (!await file.exists()) return;
    final json = jsonDecode(await file.readAsString()) as Map;
    seriesCovers.addAll(Map<String, String>.from(json['seriesCovers'] ?? {}));
    quotePaths.addAll(Map<String, String>.from(json['quotePaths'] ?? {}));
    if (json['lastOpened'] is Map) {
      for (final entry in (json['lastOpened'] as Map).entries) {
        if (entry.key is String && entry.value is num) {
          lastOpened[entry.key as String] = (entry.value as num).toInt();
        }
      }
    }
    setupDismissed = json['setupDismissed'] == true;
    hiddenSections.addAll(
      List<String>.from(json['hiddenSections'] ?? const []),
    );
    artworkViews.addAll(List<String>.from(json['artworkViews'] ?? const []));
    if (videoSorts.contains(json['videoSort'])) videoSort = json['videoSort'];
    if (musicSorts.contains(json['musicSort'])) musicSort = json['musicSort'];
    if (audiobookSorts.contains(json['audiobookSort'])) {
      audiobookSort = json['audiobookSort'];
    }
    if (pictureSorts.contains(json['pictureSort'])) {
      pictureSort = json['pictureSort'];
    }
    sort = sorts.contains(json['sort'])
        ? json['sort']
        : json['bySeries'] == true
        ? 'Series'
        : 'Title';
    for (final entry in (json['items'] as Map).entries) {
      data[entry.key] = Map<String, String>.from(entry.value);
    }
  }

  String _encode(Map<String, Map<String, String>> items) => jsonEncode({
    'items': items,
    'quotePaths': quotePaths,
    'seriesCovers': seriesCovers,
    'lastOpened': lastOpened,
    'sort': sort,
    'videoSort': videoSort,
    'musicSort': musicSort,
    'audiobookSort': audiobookSort,
    'pictureSort': pictureSort,
    'setupDismissed': setupDismissed,
    'hiddenSections': hiddenSections.toList(),
    'artworkViews': artworkViews.toList(),
  });

  Future<void> _pending = Future.value();
  Future<void> get saved => _pending;
  void save() {
    changed();
    final contents = _encode(data);
    _pending = _pending
        .then((_) async {
          final file = await storage();
          final temp = File('${file.path}.tmp');
          await temp.writeAsString(contents, flush: true);
          await temp.rename(file.path);
        })
        .catchError(failed);
  }

  Future<void> importChanges(Map<String, Map<String, String>> changes) async {
    await saved;
    final next = {
      ...data,
      for (final e in changes.entries) e.key: {...?data[e.key], ...e.value},
    };
    final file = await storage();
    final temp = File('${file.path}.import');
    await temp.writeAsString(_encode(next), flush: true);
    await temp.rename(file.path);
    data.addAll(next);
    changed();
  }

  List<String> choices(String kind, String field) => {
    for (final e in data.entries)
      if (e.key.startsWith('$kind:') && (e.value[field] ?? '').isNotEmpty)
        e.value[field]!,
  }.toList()..sort();

  bool visible(String kind, String path) =>
      filters[kind] == null || data['$kind:$path']?['Shelf'] == filters[kind];
  String title(String kind, String path, String fallback) =>
      data['$kind:$path']?['Title'] ?? fallback;

  LibraryMediaFile song(LibraryMediaFile f, {String kind = 'music'}) {
    final m = data['$kind:${f.path}'];
    if (m == null) return f;
    String? tag(String key, String? original) =>
        m[key] == '' ? null : m[key] ?? original;
    return LibraryMediaFile(
      path: f.path,
      name: f.name,
      kind: f.kind,
      folder: f.folder,
      indexed: f.indexed,
      number: int.tryParse(m['track'] ?? '') ?? f.number,
      title: tag('Title', f.title),
      artist: tag('Artist', f.artist),
      album: tag('Album', f.album),
    );
  }

  EpubBook book(EpubBook b) {
    final m = data['books:${b.path}'];
    if (m == null) return b;
    final fields = m['fields'] == null
        ? {...b.fields}
        : Map<String, String>.from(jsonDecode(m['fields']!));
    for (final key in bookFields.keys) {
      if (m[key] == null) continue;
      if (m[key] == '') {
        fields.remove(bookFields[key]);
      } else {
        fields[bookFields[key]!] = m[key]!;
      }
    }
    return EpubBook(
      path: b.path,
      title: m['Title'] ?? b.title,
      author: m['Author'] == '' ? null : m['Author'] ?? b.author,
      format: b.format,
      wordCount: b.wordCount,
      fields: fields,
      size: b.size,
      modified: b.modified,
    );
  }

  int compare(EpubBook a, EpubBook b) {
    final x = a.fields['series'] ?? '', y = b.fields['series'] ?? '';
    if (x.isEmpty != y.isEmpty) return x.isEmpty ? 1 : -1;
    if (x != y) return x.compareTo(y);
    num rank(EpubBook b) =>
        num.tryParse(
          data['books:${b.path}']?['order'] ?? b.fields['seriesIndex'] ?? '',
        ) ??
        double.infinity;
    final diff = rank(a).compareTo(rank(b));
    return diff != 0 ? diff : a.title.compareTo(b.title);
  }

  void assign(List<EpubBook> books, Set<String> paths, String series) {
    final members = books.where((b) => b.fields['series'] == series).toList()
      ..sort(compare);
    final order = {for (final b in members) b.path, ...paths};
    var i = 0;
    for (final path in order) {
      final m = data['books:$path'] ??= {};
      m['Series'] = series;
      m['order'] = '${++i}';
    }
    sort = 'Series';
    save();
  }

  void move(List<EpubBook> members, int from, int to) {
    if (from == to) return;
    final reordered = [...members];
    reordered.insert(to, reordered.removeAt(from));
    for (final (i, b) in reordered.indexed) {
      (data['books:${b.path}'] ??= {})['order'] = '${i + 1}';
    }
    save();
  }

  Future<void> editSeries(
    BuildContext context,
    List<EpubBook> books,
    String series,
  ) async {
    final members = [
      for (final book in books)
        if (book.fields['series'] == series) book,
    ];
    if (members.isEmpty) return;
    final initial = <String, String>{};
    final mixed = <String>{};
    void addField(String field, String Function(EpubBook book) read) {
      final values = {for (final book in members) read(book)};
      if (values.length == 1) {
        initial[field] = values.single;
      } else {
        initial[field] = '';
        mixed.add(field);
      }
    }

    initial['Series'] = series;
    addField('Author', (book) => book.author ?? '');
    addField('Shelf', (book) => data['books:${book.path}']?['Shelf'] ?? '');
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _Editor(
        initial,
        choices('books', 'Shelf'),
        books,
        title: 'Edit Series Metadata',
        options: _bookOptions(books),
        mixed: mixed,
        note: mixed.isEmpty ? null : 'Only changed fields will be updated.',
      ),
    );
    if (result == null) return;
    final next = result['Series']!;
    if (next != series) {
      final cover = seriesCovers.remove(series);
      if (cover != null && next.isNotEmpty) seriesCovers[next] ??= cover;
      if (next.isEmpty) {
        for (final book in members) {
          final fields = data['books:${book.path}'] ??= {};
          fields['Series'] = '';
          fields.remove('order');
        }
      } else if (books.any((book) => book.fields['series'] == next)) {
        assign(books, {for (final book in members) book.path}, next);
      } else {
        for (final book in members) {
          (data['books:${book.path}'] ??= {})['Series'] = next;
        }
      }
    }
    if (result['Author'] != initial['Author']) {
      for (final book in members) {
        (data['books:${book.path}'] ??= {})['Author'] = result['Author']!;
      }
    }
    if (result['Shelf'] != initial['Shelf']) {
      for (final book in members) {
        (data['books:${book.path}'] ??= {})['Shelf'] = result['Shelf']!;
      }
    }
    save();
  }

  void updateBook(
    EpubBook current,
    List<EpubBook> books,
    Map<String, String> changes,
  ) {
    final m = data['books:${current.path}'] ??= {};
    m.addAll(changes);
    final series = changes['Series'];
    if (series != null && series != current.fields['series']) {
      m.remove('order');
      assign(books, {current.path}, series);
    } else {
      save();
    }
  }

  Map<String, List<String>> _musicOptions(List<LibraryMediaFile> media) => {
    'Artist': {
      ...choices('music', 'Artist'),
      for (final f in media)
        if ((f.artist ?? '').isNotEmpty) f.artist!,
    }.toList()..sort(),
    'Album': {
      ...choices('music', 'Album'),
      for (final f in media)
        if ((f.album ?? '').isNotEmpty) f.album!,
    }.toList()..sort(),
  };

  Map<String, List<String>> _bookOptions(List<EpubBook> books) => {
    'Author': {
      for (final b in books)
        if ((b.author ?? '').isNotEmpty) b.author!,
    }.toList()..sort(),
  };

  Future<bool> edit(
    BuildContext context,
    String kind,
    String path,
    Map<String, String> initial, {
    List<EpubBook> books = const [],
    List<LibraryMediaFile> media = const [],
  }) async {
    final key = '$kind:$path';
    final values = {
      ...initial,
      if (kind == 'books')
        for (final entry in bookFields.entries)
          if (!initial.containsKey(entry.key))
            entry.key:
                data[key]?[entry.key] ??
                books
                    .where((b) => b.path == path)
                    .firstOrNull
                    ?.fields[entry.value] ??
                '',
      if (kind == 'video')
        'Video type': data[key]?['Video type'] ?? 'Automatic',
      if (kind == 'video')
        for (final field in ['Series', 'Season', 'Episode'])
          field: data[key]?[field] ?? '',
      'Shelf': data[key]?['Shelf'] ?? '',
    };
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _Editor(
        values,
        choices(kind, 'Shelf'),
        books,
        bookPath: kind == 'books' ? path : null,
        seriesNames: kind == 'video' ? choices(kind, 'Series') : const [],
        options: kind == 'music'
            ? _musicOptions(media)
            : kind == 'books'
            ? _bookOptions(books)
            : const {},
      ),
    );
    if (result == null) return false;
    final m = data[key] ??= {};
    for (final e in result.entries) {
      if (e.value != values[e.key]) m[e.key] = e.value;
    }
    if (kind == 'books' && result['Series'] != values['Series']) {
      m.remove('order');
      if (result['Series']!.isNotEmpty) {
        assign(books, {path}, result['Series']!);
        return true;
      }
    }
    save();
    return true;
  }

  Future<bool> editBatch(
    BuildContext context,
    String kind,
    Set<String> paths, {
    List<EpubBook> books = const [],
    List<LibraryMediaFile> media = const [],
  }) async {
    if (paths.isEmpty) return false;
    final initial = <String, String>{};
    final mixed = <String>{};
    void addField(String field, String Function(String path) read) {
      final values = {for (final path in paths) read(path)};
      if (values.length == 1) {
        initial[field] = values.single;
      } else {
        initial[field] = '';
        mixed.add(field);
      }
    }

    if (kind == 'music') {
      final songs = {for (final f in media) f.path: song(f)};
      addField(
        'Artist',
        (p) => songs[p]?.artist ?? data['music:$p']?['Artist'] ?? '',
      );
      addField(
        'Album',
        (p) => songs[p]?.album ?? data['music:$p']?['Album'] ?? '',
      );
      addField('Shelf', (p) => data['music:$p']?['Shelf'] ?? '');
    } else if (kind == 'video') {
      addField(
        'Video type',
        (p) => data['video:$p']?['Video type'] ?? 'Automatic',
      );
      addField('Series', (p) => data['video:$p']?['Series'] ?? '');
      addField('Season', (p) => data['video:$p']?['Season'] ?? '');
      addField('Shelf', (p) => data['video:$p']?['Shelf'] ?? '');
    } else if (kind == 'books') {
      final editions = {for (final b in books) b.path: book(b)};
      addField(
        'Author',
        (p) => editions[p]?.author ?? data['books:$p']?['Author'] ?? '',
      );
      addField(
        'Series',
        (p) =>
            editions[p]?.fields['series'] ?? data['books:$p']?['Series'] ?? '',
      );
      for (final entry in bookFields.entries) {
        if (entry.key == 'Title' ||
            entry.key == 'Author' ||
            entry.key == 'Series' ||
            entry.key == 'ISBN') {
          continue;
        }
        addField(
          entry.key,
          (p) =>
              editions[p]?.fields[entry.value] ??
              data['books:$p']?[entry.key] ??
              '',
        );
      }
      addField('Shelf', (p) => data['books:$p']?['Shelf'] ?? '');
    } else {
      addField('Shelf', (p) => data['$kind:$p']?['Shelf'] ?? '');
    }

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _Editor(
        initial,
        choices(kind, 'Shelf'),
        books,
        title: paths.length == 1
            ? 'Edit Metadata'
            : 'Edit Metadata (${paths.length} items)',
        seriesNames: kind == 'video' ? choices(kind, 'Series') : const [],
        options: kind == 'music'
            ? _musicOptions(media)
            : kind == 'books'
            ? _bookOptions(books)
            : const {},
        mixed: mixed,
        note: mixed.isEmpty ? null : 'Only changed fields will be updated.',
      ),
    );
    if (result == null) return false;
    var updated = false;
    for (final e in result.entries) {
      if (e.value == initial[e.key]) continue;
      if (kind == 'books' && e.key == 'Series') continue;
      updated = true;
      for (final path in paths) {
        (data['$kind:$path'] ??= {})[e.key] = e.value;
      }
    }
    if (kind == 'books' && result['Series'] != initial['Series']) {
      final nextSeries = result['Series']!;
      if (nextSeries.isEmpty) {
        for (final path in paths) {
          final m = data['books:$path'] ??= {};
          m['Series'] = '';
          m.remove('order');
        }
        save();
      } else {
        assign(books.map(book).toList(), paths, nextSeries);
      }
      return true;
    }
    if (kind == 'video' &&
        result['Series'] != initial['Series'] &&
        result['Series']!.isNotEmpty) {
      videoSort = 'Series';
    }
    if (updated) save();
    return true;
  }

  Future<bool> batch(
    BuildContext context,
    List<EpubBook> books,
    Set<String> paths,
    String field, {
    String kind = 'books',
  }) async {
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _Editor(
        {field: ''},
        choices(kind, 'Shelf'),
        books,
        seriesNames: kind == 'video' ? choices(kind, 'Series') : const [],
      ),
    );
    if (result == null) return false;
    if (field == 'Series' && kind == 'books') {
      assign(books, paths, result[field]!);
    } else {
      for (final path in paths) {
        (data['$kind:$path'] ??= {})[field] = result[field]!;
      }
      if (kind == 'video' && field == 'Series') videoSort = 'Series';
      save();
    }
    return true;
  }
}

class _Editor extends StatefulWidget {
  const _Editor(
    this.values,
    this.shelves,
    this.books, {
    this.bookPath,
    this.title,
    this.seriesNames = const [],
    this.options = const {},
    this.mixed = const {},
    this.note,
  });
  final List<String> seriesNames;
  final Map<String, String> values;
  final List<String> shelves;
  final List<EpubBook> books;
  final String? bookPath;
  final String? title;
  final Map<String, List<String>> options;
  final Set<String> mixed;
  final String? note;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final fields = widget.values.map(
    (k, v) => MapEntry(k, TextEditingController(text: v)),
  );
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final batch = fields.length == 1;
    final series = {
      ...widget.seriesNames,
      for (final b in widget.books)
        if (b.fields['series'] != null) b.fields['series']!,
    }.toList()..sort();
    List<String> choicesFor(String key) => switch (key) {
      'Shelf' => widget.shelves,
      'Series' => series,
      _ => widget.options[key] ?? const [],
    };
    bool invalidNumber(String field) {
      final text = fields[field]?.text.trim() ?? '';
      return text.isNotEmpty && (int.tryParse(text, radix: 10) ?? -1) < 0;
    }

    return AlertDialog(
      title: Text(
        widget.title ??
            (batch ? 'Add to ${fields.keys.single}' : 'Edit Metadata'),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.note != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.note!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              if (widget.bookPath != null)
                SerialLabel(widget.bookPath!, bookPrefix(fields['ISBN']?.text)),
              for (final e in fields.entries) ...[
                if (e.key == 'Video type')
                  DropdownButtonFormField<String>(
                    initialValue: e.value.text,
                    decoration: const InputDecoration(labelText: 'Video type'),
                    items: [
                      if (widget.mixed.contains('Video type'))
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Multiple values'),
                        ),
                      for (final type in [
                        'Automatic',
                        'Movie',
                        'Series',
                        'Web video',
                      ])
                        DropdownMenuItem(value: type, child: Text(type)),
                    ],
                    onChanged: (v) => setState(() => e.value.text = v!),
                  )
                else
                  Builder(
                    builder: (_) {
                      final fieldChoices = choicesFor(e.key);
                      return TextField(
                        controller: e.value,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: e.key,
                          errorText:
                              (e.key == 'Season' || e.key == 'Episode') &&
                                  invalidNumber(e.key)
                              ? 'Enter a whole number of 0 or more'
                              : null,
                          hintText: widget.mixed.contains(e.key)
                              ? 'Multiple values'
                              : e.key == 'Shelf'
                              ? 'Enter a shelf name'
                              : null,
                          suffixIcon: fieldChoices.isEmpty
                              ? null
                              : PopupMenuButton<String>(
                                  icon: const Icon(Icons.expand_more),
                                  tooltip: 'Choose ${e.key}',
                                  onSelected: (v) =>
                                      setState(() => e.value.text = v),
                                  itemBuilder: (_) => [
                                    for (final name in fieldChoices)
                                      PopupMenuItem(
                                        value: name,
                                        child: Text(name),
                                      ),
                                  ],
                                ),
                        ),
                      );
                    },
                  ),
                if (e.key == 'ISBN')
                  IsbnLookup(
                    input: e.value.text,
                    apply: (data) => setState(() {
                      for (final entry in data.entries) {
                        fields[entry.key]?.text = entry.value;
                      }
                    }),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              (fields['Title'] != null &&
                      fields['Title']!.text.trim().isEmpty) ||
                  invalidNumber('Season') ||
                  invalidNumber('Episode') ||
                  (batch && fields.values.first.text.trim().isEmpty)
              ? null
              : () => Navigator.pop(
                  context,
                  fields.map((k, c) => MapEntry(k, c.text.trim())),
                ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class MediaMenu extends StatelessWidget {
  const MediaMenu({
    super.key,
    this.select,
    required this.child,
    this.edit,
    this.actions,
    this.menu,
    this.paths,
  });
  final Widget child;
  final VoidCallback? select;
  final VoidCallback? edit;
  final List<(String, VoidCallback)>? actions;
  final Set<String>? paths;
  final List<(String, VoidCallback)>? menu;
  @override
  Widget build(BuildContext context) {
    Future<void> open(Offset point) async {
      final overlay =
          Overlay.of(context).context.findRenderObject()! as RenderBox;
      final items = [
        ...(menu ?? actions ?? [if (edit != null) ('Edit Metadata', edit!)]),
        if (paths != null) ...LibraryActions.items(context, paths!),
      ];
      if (items.isEmpty) return;
      final action = await showMenu<int>(
        context: context,
        position: RelativeRect.fromRect(
          overlay.globalToLocal(point) & Size.zero,
          Offset.zero & overlay.size,
        ),
        items: [
          for (final (i, item) in items.indexed)
            PopupMenuItem(value: i, child: Text(item.$1)),
        ],
      );
      if (action != null && context.mounted) items[action].$2();
    }

    return GestureDetector(
      onSecondaryTapUp: (d) => open(d.globalPosition),
      onLongPressStart: (d) => actions != null || select == null
          ? open(d.globalPosition)
          : select!(),
      child: child,
    );
  }
}

EpubBook? nextSeriesBook(
  EpubBook current,
  Iterable<EpubBook> books,
  Organization org,
) {
  final series = current.fields['series'];
  if (series == null || series.trim().isEmpty) return null;
  final members = books.where((b) => b.fields['series'] == series).toList()
    ..sort(org.compare);
  final i = members.indexWhere((b) => b.path == current.path);
  return i < 0 || i + 1 >= members.length ? null : members[i + 1];
}

List<List<EpubBook>> seriesGroups(List<EpubBook> visible, Organization org) {
  if (!org.bySeries) {
    return [
      for (final book in visible) [book],
    ];
  }
  final groups = <List<EpubBook>>[];
  for (final book in visible) {
    final series = book.fields['series'];
    if (series == null || series.isEmpty) {
      groups.add([book]);
    } else if (groups.isNotEmpty &&
        groups.last.first.fields['series'] == series) {
      groups.last.add(book);
    } else {
      groups.add([book]);
    }
  }
  return groups;
}

EpubBook seriesCover(List<EpubBook> members, Map<String, double> progress) {
  var current = members.first;
  for (final book in members) {
    if ((progress[book.path] ?? 0) > 0) current = book;
  }
  return current;
}

Map<String, String> mediaFields(LibraryMediaFile file) => {
  'Title': file.displayName,
  if (file.kind == MediaKind.music) ...{
    'Artist': file.artist ?? '',
    'Album': file.album ?? '',
  },
};
