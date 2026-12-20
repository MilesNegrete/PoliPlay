import 'android_library.dart';
import 'epub_scanner.dart';

String _clean(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();
String editionKey(EpubBook book) => AndroidLibrary.documentKey(book.path);

class BookMatch {
  BookMatch(this.book, Map<String, String> audio) {
    final text = {
      ...book.fields,
      'title': book.title,
      'author': book.author ?? '',
    };
    Set<String> ids(String? value) => (value ?? '')
        .toLowerCase()
        .split('|')
        .map(
          (s) => s
              .replaceFirst(RegExp(r'^(urn:)?isbn:?'), '')
              .replaceAll(RegExp(r'[-\s]'), ''),
        )
        .where((v) => v.isNotEmpty)
        .toSet();
    if (ids(text['identifier'])
        .intersection(ids(audio['identifier']))
        .isNotEmpty) {
      score += 100;
    }
    for (final entry in const {
      'title': 45,
      'author': 25,
      'language': 6,
      'series': 10,
      'edition': 10,
    }.entries) {
      final key = entry.key;
      var a = _clean(audio[key] ?? ''), b = _clean(text[key] ?? '');
      if (a.isEmpty || b.isEmpty) continue;
      if (key == 'language') {
        a = a.split(' ').first;
        b = b.split(' ').first;
        if (a != b) warnings.add('Different languages · possible translation');
      }
      if (a == b) {
        score += entry.value;
      } else if (key == 'title' || key == 'author') {
        final x = a.split(' ').toSet(), y = b.split(' ').toSet();
        score += (entry.value * x.intersection(y).length / x.union(y).length)
            .round();
      } else if (key == 'edition') {
        warnings.add('Different editions');
      }
    }
    final description = _clean(
      [audio['title'], audio['edition'], book.title, text['edition']].join(' '),
    );
    if (RegExp(r'\babridg(?:ed|ment)\b').hasMatch(description)) {
      warnings.add('Abridged edition');
    }
    if (RegExp(r'\btranslat(?:ed|ion)\b').hasMatch(description)) {
      warnings.add('Translation');
    }
  }
  final EpubBook book;
  int score = 0;
  final warnings = <String>[];
}

class BookLinks {
  final linked = <String, String>{};
  final rejected = <String, Set<String>>{};
  final details = <String, Map<String, String>>{};
  void link(String id, String key) {
    linked[id] = key;
    rejected[id]?.remove(key);
  }

  List<BookMatch> rank(
    String id,
    List<EpubBook> books,
    Map<String, String> audio, {
    bool manual = false,
  }) {
    final matches = [
      for (final b in books)
        if (manual || !(rejected[id]?.contains(editionKey(b)) ?? false))
          BookMatch(b, audio),
    ];
    if (!manual) matches.removeWhere((m) => m.score < 20);
    return matches..sort(
      (a, b) => b.score.compareTo(a.score) != 0
          ? b.score.compareTo(a.score)
          : a.book.title.compareTo(b.book.title),
    );
  }

  Map<String, dynamic> toJson() => {
    'linked': linked,
    'rejected': rejected.map((k, v) => MapEntry(k, v.toList())),
    'details': details,
  };
  void restore(Map data) {
    linked.addAll(Map<String, String>.from(data['linked'] ?? {}));
    for (final e in (data['rejected'] as Map? ?? {}).entries) {
      rejected[e.key] = Set<String>.from(e.value);
    }
    for (final e in (data['details'] as Map? ?? {}).entries) {
      details[e.key] = Map<String, String>.from(e.value);
    }
  }
}
