import 'library_actions.dart';
import 'media_serial.dart';
import 'isbn_lookup.dart';
import 'reader_metadata.dart';

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'epub_scanner.dart';
import 'media_scanner.dart';

class Organization {
  final data = <String, Map<String, String>>{};
  final quotePaths = <String, String>{};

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
    }
    quotePaths.removeWhere((key, path) => key == path);
    save();
  }

  final filters = <String, String>{};
  static const sorts = [
    'Title',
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
    'Series',
    'Folder',
    'Format',
  ];
  String videoSort = 'Title';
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
    Iterable<LibraryMediaFile> files,
  ) {
    final groups = <String, List<LibraryMediaFile>>{};
    final series = videoSort == 'Series';
    for (final f in files) {
      (groups[series ? videoSeries(f) : ''] ??= []).add(f);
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
    setupDismissed = json['setupDismissed'] == true;
    hiddenSections.addAll(
      List<String>.from(json['hiddenSections'] ?? const []),
    );
    artworkViews.addAll(List<String>.from(json['artworkViews'] ?? const []));
    if (videoSorts.contains(json['videoSort'])) videoSort = json['videoSort'];
    sort = sorts.contains(json['sort'])
        ? json['sort']
        : json['bySeries'] == true
        ? 'Series'
        : 'Title';
    for (final entry in (json['items'] as Map).entries) {
      data[entry.key] = Map<String, String>.from(entry.value);
    }
  }

  Future<void> _pending = Future.value();
  Future<void> get saved => _pending;
  void save() {
    changed();
    final contents = jsonEncode({
      'items': data,
      'quotePaths': quotePaths,
      'seriesCovers': seriesCovers,
      'sort': sort,
      'videoSort': videoSort,
      'setupDismissed': setupDismissed,
      'hiddenSections': hiddenSections.toList(),
      'artworkViews': artworkViews.toList(),
    });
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
    await temp.writeAsString(
      jsonEncode({
        'items': next,
        'quotePaths': quotePaths,
        'seriesCovers': seriesCovers,
        'sort': sort,
        'videoSort': videoSort,
        'setupDismissed': setupDismissed,
        'hiddenSections': hiddenSections.toList(),
        'artworkViews': artworkViews.toList(),
      }),
      flush: true,
    );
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
    String shared(String Function(EpubBook book) read) {
      final values = {for (final book in members) read(book)};
      return values.length == 1 ? values.single : '';
    }

    final initial = {
      'Series': series,
      'Author': shared((book) => book.author ?? ''),
      'Shelf': shared((book) => data['books:${book.path}']?['Shelf'] ?? ''),
    };
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _Editor(
        initial,
        choices('books', 'Shelf'),
        books,
        title: 'Edit Series Metadata',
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

  Future<void> edit(
    BuildContext context,
    String kind,
    String path,
    Map<String, String> initial, {
    List<EpubBook> books = const [],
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
      ),
    );
    if (result == null) return;
    final m = data[key] ??= {};
    for (final e in result.entries) {
      if (e.value != values[e.key]) m[e.key] = e.value;
    }
    if (kind == 'books' && result['Series'] != values['Series']) {
      m.remove('order');
      if (result['Series']!.isNotEmpty) {
        assign(books, {path}, result['Series']!);
        return;
      }
    }
    save();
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
  });
  final List<String> seriesNames;
  final Map<String, String> values;
  final List<String> shelves;
  final List<EpubBook> books;
  final String? bookPath;
  final String? title;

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
              if (widget.bookPath != null)
                SerialLabel(widget.bookPath!, bookPrefix(fields['ISBN']?.text)),
              for (final e in fields.entries) ...[
                if (e.key == 'Video type')
                  DropdownButtonFormField<String>(
                    initialValue: e.value.text,
                    decoration: const InputDecoration(labelText: 'Video type'),
                    items: [
                      for (final type in [
                        'Automatic',
                        'Movie',
                        'Series',
                        'Web video',
                      ])
                        DropdownMenuItem(value: type, child: Text(type)),
                    ],
                    onChanged: (v) => e.value.text = v!,
                  )
                else
                  TextField(
                    controller: e.value,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: e.key,
                      errorText:
                          (e.key == 'Season' || e.key == 'Episode') &&
                              invalidNumber(e.key)
                          ? 'Enter a whole number of 0 or more'
                          : null,
                      hintText: e.key == 'Shelf' ? 'Enter a shelf name' : null,
                      suffixIcon:
                          (e.key == 'Shelf'
                                  ? widget.shelves
                                  : e.key == 'Series'
                                  ? series
                                  : <String>[])
                              .isEmpty
                          ? null
                          : PopupMenuButton<String>(
                              icon: const Icon(Icons.expand_more),
                              tooltip: 'Choose ${e.key}',
                              onSelected: (v) =>
                                  setState(() => e.value.text = v),
                              itemBuilder: (_) => [
                                for (final name
                                    in e.key == 'Shelf'
                                        ? widget.shelves
                                        : series)
                                  PopupMenuItem(value: name, child: Text(name)),
                              ],
                            ),
                    ),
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
