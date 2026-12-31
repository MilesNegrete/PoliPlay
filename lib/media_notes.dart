import 'android_library.dart';
import 'audiobooks.dart';
import 'book_notes.dart';
import 'linked_quote.dart';
import 'media_serial.dart';

Future<String> mediaContentKey(String path) async {
  final fingerprint = await mediaFingerprint(path);
  if (fingerprint != null) return fingerprint;
  return 'path:${AndroidLibrary.documentKey(path)}';
}

String mediaSourceKey(String path) =>
    LinkedQuote.sourceKey(AndroidLibrary.documentKey(path));

Future<BookNotes> openFileNotebook({
  required String kind,
  required String path,
  required String title,
}) async => BookNotes.open(
  '$kind:${await mediaContentKey(path)}',
  title,
  prefix: '$kind-',
);

Future<BookNotes> openAudiobookNotebook(AudioBook book) async {
  final keys = [
    for (final file in book.files) await mediaContentKey(file.path),
  ];
  return BookNotes.open(
    'audiobook:${keys.join(',')}',
    book.title,
    prefix: 'audiobook-',
  );
}
