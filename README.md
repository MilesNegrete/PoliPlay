# PoliPlay

PoliPlay is a unified library for books, photos, videos, and music.

## Front end

The front end is built with Flutter. Home shows estimated words read for the selected week, month, or year, library photo count, and the last selected media. Music listening and movie viewing time will be available when playback is added. Open My library to scan folders and browse EPUB books, photos (JPEG, PNG, GIF, BMP, and WebP), common video formats (including MP4, MOV, MKV, AVI, and WebM), and audio formats (including MP3, M4A, WAV, FLAC, OGG, and Opus). The scanner reads book titles and authors from EPUB metadata when available and falls back to the filename when metadata is missing or damaged. Select a book to open it in the built-in EPUB reader, or select a photo to view and zoom it. The reader restores your position and saves font size, font family, and light/dark mode. Links inside books navigate within the book; external links open in the system browser. Videos and music appear in the library with their names and file paths. The library index is saved in the user's application data directory and restored when PoliPlay starts; the media files stay in their original folders.

## Running locally

Use Flutter 3.50.3 (which includes Dart 3.14.3) to match the project's lockfile. Run `flutter pub get --enforce-lockfile` from the project root.

- On Linux, run `flutter run -d linux`.
- On Windows, install Visual Studio's **Desktop development with C++** workload and a Windows SDK. Run `flutter run -d windows` or build with `flutter build windows --release`.
- On macOS, install full Xcode, open it to complete setup, and check `flutter doctor -v`. Run `flutter run -d macos`. Use `flutter build macos --release` for a release build.
- For Android, install the Android SDK and accept its licenses with `flutter doctor --android-licenses`. Run `flutter build apk --debug` to build `build/app/outputs/flutter-apk/app-debug.apk`, or use `flutter run` with an Android device or emulator.

The macOS app uses Swift Package Manager and runs in the App Sandbox. Select a folder in My library to grant read-only access. PoliPlay saves a security-scoped bookmark with the index. If the folder moves or access is revoked, select it again to rescan.

On Android, choose a media folder in the system picker and tap **Use this folder**. Each new folder adds to My library. Rescanning refreshes the selected folder, and both the library and folder access persist across restarts. If Android revoked access or you scanned a folder in 0.1.0, select the folder again.

On Windows and Android, select a song to play it. You can pause, resume, seek, or stop from **Now playing**. Going back to the library keeps the music playing. On Windows, playback depends on the installed audio codecs and ends when you close PoliPlay.

On Android, music can continue with the screen locked or while another app is open. Use Android's media notification to pause or resume, or use **Stop** in PoliPlay to end playback.

The Rust server is still planned for other media types; local media scanning currently reads folders directly.
