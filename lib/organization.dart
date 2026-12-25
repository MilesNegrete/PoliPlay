import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'epub_scanner.dart';
import 'media_scanner.dart';

class Organization {
  final data = <String, Map<String, String>>{};
  final quotePaths = <String, String>{};

  void moveBooks(Map<String, String> paths) {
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
    quotePaths.addAll(Map<String, String>.from(json['quotePaths'] ?? {}));
    setupDismissed = json['setupDismissed'] == true;
    hiddenSections.addAll(
      List<String>.from(json['hiddenSections'] ?? const []),
    );
    artworkViews.addAll(List<String>.from(json['artworkViews'] ?? const []));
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
      'sort': sort,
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
        'sort': sort,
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
    for (final key in ['Title', 'Author', 'Series']) {
      if (m[key] == null) continue;
      if (m[key] == '') {
        fields.remove(key.toLowerCase());
      } else {
        fields[key.toLowerCase()] = m[key]!;
      }
    }
    return EpubBook(
      path: b.path,
      title: m['Title'] ?? b.title,
      author: m['Author'] == '' ? null : m['Author'] ?? b.author,
      format: b.format,
      wordCount: b.wordCount,
      fields: fields,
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

  void move(List<EpubBook> members, int index, int delta) {
    final reordered = [...members];
    reordered.insert(index + delta, reordered.removeAt(index));
    for (final (i, b) in reordered.indexed) {
      (data['books:${b.path}'] ??= {})['order'] = '${i + 1}';
    }
    save();
  }

  Future<void> edit(
    BuildContext context,
    String kind,
    String path,
    Map<String, String> initial, {
    List<EpubBook> books = const [],
  }) async {
    final key = '$kind:$path';
    final values = {...initial, 'Shelf': data[key]?['Shelf'] ?? ''};
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _Editor(values, choices(kind, 'Shelf'), books),
    );
    if (result == null) return;
    final m = data[key] ??= {};
    for (final e in result.entries) {
      if (e.value != values[e.key]) m[e.key] = e.value;
    }
    if (result['Series'] != values['Series']) {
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
      builder: (_) => _Editor({field: ''}, choices(kind, 'Shelf'), books),
    );
    if (result == null) return false;
    if (field == 'Series') {
      assign(books, paths, result[field]!);
    } else {
      for (final path in paths) {
        (data['$kind:$path'] ??= {})['Shelf'] = result[field]!;
      }
      save();
    }
    return true;
  }
}

class _Editor extends StatefulWidget {
  const _Editor(this.values, this.shelves, this.books);
  final Map<String, String> values;
  final List<String> shelves;
  final List<EpubBook> books;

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
      for (final b in widget.books)
        if (b.fields['series'] != null) b.fields['series']!,
    }.toList()..sort();
    return AlertDialog(
      title: Text(batch ? 'Add to ${fields.keys.single}' : 'Edit Metadata'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in fields.entries)
                TextField(
                  controller: e.value,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: e.key,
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
                            onSelected: (v) => setState(() => e.value.text = v),
                            itemBuilder: (_) => [
                              for (final name
                                  in e.key == 'Shelf' ? widget.shelves : series)
                                PopupMenuItem(value: name, child: Text(name)),
                            ],
                          ),
                  ),
                ),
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
              (fields['Title'] ?? fields.values.first).text.trim().isEmpty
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
    required this.edit,
  });
  final Widget child;
  final VoidCallback? select;
  final VoidCallback edit;
  @override
  Widget build(BuildContext context) {
    Future<void> open(Offset point) async {
      final overlay =
          Overlay.of(context).context.findRenderObject()! as RenderBox;
      final action = await showMenu<bool>(
        context: context,
        position: RelativeRect.fromRect(
          overlay.globalToLocal(point) & Size.zero,
          Offset.zero & overlay.size,
        ),
        items: const [PopupMenuItem(value: true, child: Text('Edit Metadata'))],
      );
      if (action == true && context.mounted) edit();
    }

    return GestureDetector(
      onSecondaryTapUp: (d) => open(d.globalPosition),
      onLongPressStart: (d) =>
          select == null ? open(d.globalPosition) : select!(),
      child: child,
    );
  }
}

Map<String, String> mediaFields(LibraryMediaFile file) => {
  'Title': file.displayName,
  if (file.kind == MediaKind.music) ...{
    'Artist': file.artist ?? '',
    'Album': file.album ?? '',
  },
};
