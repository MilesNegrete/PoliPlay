# PoliPlay

PoliPlay is a unified library for books, audiobooks, photos, videos, and music.

## Front end

The front end is built with Flutter. Home shows estimated words read for the selected week, month, or year, library photo count, and the last selected media. Music listening and movie viewing time will be available when playback is added. Open My library to scan folders and browse EPUB books, photos (JPEG, PNG, GIF, BMP, and WebP), common video formats (including MP4, MOV, MKV, AVI, and WebM), and audio formats (including MP3, M4A, WAV, FLAC, OGG, and Opus). The scanner reads book titles and authors from EPUB metadata when available and falls back to the filename when metadata is missing or damaged. Select a book to open it in the built-in EPUB reader, or select a photo to view and zoom it. The reader restores your position and saves font size, font family, and light/dark mode. Links inside books navigate within the book; external links open in the system browser. M4B audiobooks, videos, and music appear in the library with their names and file paths. The library index is saved in the user's application data directory and restored when PoliPlay starts; the media files stay in their original folders.

```sh
flutter create .
flutter pub get
flutter run
```

The Rust server is still planned for other media types; local media scanning currently reads folders directly.

## Library storage

On first use, PoliPlay imports the existing version 1 library.json and
reader_state.json into poliplay.sqlite in the application support directory.
The two legacy files can live in different directories. Both imports commit
together. If either file cannot be decoded, fix the reported file and restart
to retry. The original JSON files remain unchanged and do not receive new
updates. Back up the SQLite database with the app closed before downgrading.

Rescanning replaces the visible folder. Inactive entries retain their IDs
and annotations for a future rescan. Local item identity uses the file path,
so moving a file creates a new item. EPUB reading positions use Galley's
content fingerprint and document anchor and can follow an unchanged file
across moves. The scanner treats M4B as an audiobook and leaves other audio
in Music.

The ContinuityStore API groups editions and recordings under a work. It
keeps reading history and audio offsets in milliseconds separate, stores
annotations per variant and retrieves alignments only for a linked pair
with matching content versions. Player controls, matching prompts and
automatic alignment are future milestones.

Run `flutter test` to check migration, concurrent updates, failed-import
recovery, indexing, linking and reader performance.
