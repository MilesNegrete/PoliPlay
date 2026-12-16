# PoliPlay

PoliPlay is a unified library for books, photos, videos, and music.

## Front end

The front end is built with Flutter. Home shows estimated words read for the selected week, month, or year, library photo count, and the last selected media. Music listening and movie viewing time will be available when playback is added. Open My library to scan folders and browse EPUB books, photos (JPEG, PNG, GIF, BMP, and WebP), common video formats (including MP4, MOV, MKV, AVI, and WebM), and audio formats (including MP3, M4A, WAV, FLAC, OGG, and Opus). The scanner reads book titles and authors from EPUB metadata when available and falls back to the filename when metadata is missing or damaged. Select a book to open it in the built-in EPUB reader, or select a photo to view and zoom it. The reader restores your position and saves font size, font family, and light/dark mode. Links inside books navigate within the book; external links open in the system browser. Videos and music appear in the library with their names and file paths. The library index is saved in the user's application data directory and restored when PoliPlay starts; the media files stay in their original folders.

```sh
flutter create .
flutter pub get
flutter run
```

The Rust server is still planned for other media types; local media scanning currently reads folders directly.
