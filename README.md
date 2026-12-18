# PoliPlay

PoliPlay is a unified library for books, photos, videos, and music.

## Front end

The front end is built with Flutter. Home shows estimated words read for the selected week, month, or year, library photo count, and the last selected media. Listening and viewing statistics are planned. Open My library to scan folders and browse EPUB books, photos (JPEG, PNG, GIF, BMP, and WebP), common video formats (including MP4, MOV, MKV, AVI, and WebM), and audio formats (including MP3, M4A, WAV, FLAC, OGG, and Opus). The scanner reads book titles and authors from EPUB metadata when available and falls back to the filename when metadata is missing or damaged. Select a book to open it in the built-in EPUB reader, or select a photo to view and zoom it. The reader restores your position and saves font size, font family, and light/dark mode. Links inside books navigate within the book; external links open in the system browser. Videos and music appear in the library with their names and file paths. The library index is saved in the user's application data directory and restored when PoliPlay starts; the media files stay in their original folders.

## Playing music

Select a track in My library to play it and the following songs in library order. The mini-player stays on Home and Library and supports pause, resume, previous, next, seeking, mute and volume. Stop clears the current queue and closes the player. Music continues while you read or view photos. Return to the library to access the controls. File format support depends on the platform's decoder.

## Running locally

Use Flutter 3.47 or later with Dart 3.13 or later. Run `flutter pub get` from the project root.

- On Linux, install the libmpv shared library from your distribution, then run `flutter run -d linux`.
- On macOS, install CocoaPods and full Xcode, open Xcode to complete setup, and check `flutter doctor -v`. Run `flutter run -d macos`. Use `flutter build macos --release` for a release build.

The macOS app uses Swift Package Manager plus CocoaPods for native audio and runs in the App Sandbox. Select a folder in My library to grant read-only access. PoliPlay saves a security-scoped bookmark with the index. If the folder moves or access is revoked, select it again to rescan.

Run `flutter run -d macos -t tool/music_smoke.dart` (or use `-d linux`) to exercise playback with temporary silent WAV files. Check the console for `Music smoke test complete`.

The Rust server is still planned for other media types; local media scanning currently reads folders directly.
