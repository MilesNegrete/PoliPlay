# PoliPlay

PoliPlay is a unified library for books, audiobooks, photos, videos, and music.

## Front end

The front end is built with Flutter. Home shows estimated words read for the selected week, month, or year, library photo count, and the last selected media. Music listening time tracking is planned. Use **More options → Scan folder for all media** to index a folder. Open **Books**, **Audiobooks**, **Pictures**, or **Music** to browse each collection. Supported files include EPUB, classic MOBI and PDF books, photos (JPEG, PNG, GIF, BMP, and WebP), common video formats (including MP4, MOV, MKV, AVI, and WebM), and audio formats (including MP3, M4A, WAV, FLAC, OGG, and Opus). The scanner reads book titles and authors from ebook metadata when available and falls back to the filename when metadata is missing or damaged. Select a book to open it in the built-in reader, or select a photo to view and zoom it. The reader restores your position and saves font size, font family, and light/dark mode. Links inside books navigate within the book; external links open in the system browser. Video files remain indexed for future support. The library index is saved in the user's application data directory and restored when PoliPlay starts; the media files stay in their original folders.

## Running locally

Use Flutter 3.50.3 (which includes Dart 3.14.3) to match the project's lockfile. Run `flutter pub get --enforce-lockfile` from the project root.

- On Linux, run `flutter run -d linux`.
- On Windows, install Visual Studio's **Desktop development with C++** workload and a Windows SDK. Run `flutter run -d windows` or build with `flutter build windows --release`.
- On macOS, install full Xcode, open it to complete setup, and check `flutter doctor -v`. Run `flutter run -d macos`. Use `flutter build macos --release` for a release build.
- For Android, install the Android SDK and accept its licenses with `flutter doctor --android-licenses`. Run `flutter build apk --debug` to build `build/app/outputs/flutter-apk/app-debug.apk`, or use `flutter run` with an Android device or emulator.

The macOS app uses Swift Package Manager and runs in the App Sandbox. Select a folder with **Scan folder for all media** to grant read-only access. PoliPlay saves a security-scoped bookmark with the index. If the folder moves or access is revoked, select it again to rescan.

On Android, choose a media folder in the system picker and tap **Use this folder**. Each new folder adds to the library. Rescanning refreshes the selected folder, and both the library and folder access persist across restarts. If Android revoked access or you scanned a folder in 0.1.0, select the folder again.

## Audiobooks on Android, macOS, and Windows

Rescan existing folders to find M4B recordings. Each M4B is a separate book. PoliPlay reads Nero and QuickTime chapters and falls back to a single chapter if the file has no readable chapter markers.

For a multi-file book, put its tracks together in a subfolder such as `Audiobooks/Novel/01.mp3` and `Audiobooks/Novel/02.mp3`. Tracks use embedded track numbers when available, then natural filename order. Use **Classify audio** to move files between Music and Audiobooks without moving them on disk. Use **File order** to rearrange a book.

Select a recording to resume it. **Chapters** jumps to a chapter or file. Tap the speed or skip chips to change them, or set **Sleep timer** to pause after a chosen interval. Whole-book time remaining adjusts to playback speed when all file durations are available. Positions are saved by file and media time, so changing speed or reordering files preserves your place. Starting a recording pauses music and preserves the queue.

## Music on Windows

In **Music**, search by title, filename, artist, or album. Open **Albums** or **Artists** to browse a collection. Windows supplies the file tags. PoliPlay reads missing tags in the background for existing libraries and uses the filename when a title is unavailable.

- Select a song to play the current list, including any search filter. On an album, tracks follow their embedded numbers when available.
- Use a song’s menu to **Play next** or **Add to playlist**. Create a playlist there or choose an existing one. Removing songs from a playlist or queue leaves the original files alone.
- Open **Queue** to jump to a song or remove another entry. **Shuffle** keeps the current track and randomizes the others. **Repeat** cycles through off, all songs, and the current song.
- The down arrow collapses the player. Expand it with the up arrow. The banner stays available while reading or viewing photos. The progress slider stops updating and hides while reading or collapsed. Track changes still work.
- The volume slider affects only PoliPlay. **Mute** preserves the volume level. Moving the slider unmutes playback. **Stop** dismisses the player.
- Windows media controls and compatible headset buttons support play, pause, previous, and next. Playback pauses when the default audio output changes or Windows reports a muted audio session. Press Play to resume.

Closing PoliPlay stops playback. The queue, active song, playlists, shuffle order, repeat mode, volume, mute, and collapsed state are saved in `%APPDATA%\poliplay\music.json`. The active song reopens paused at the beginning. Available formats depend on Windows codecs.

## Music on Android

On Android, music can continue with the screen locked or while another app is open. Use Android's media notification to pause or resume, or use **Stop** in PoliPlay to end playback.

The Rust server is still planned for other media types; local media scanning currently reads folders directly.

### Matching audiobooks to ebooks

Rescan your library to index EPUB, MOBI and PDF metadata. In Audiobooks, use **Match ebook** beside a recording. Expand **Recording details** to correct the title or author and add an identifier, language, series or edition. Select a suggestion and confirm **Link**. **Later** leaves the decision open. Rejecting a suggestion hides it for that recording. **Show all for manual linking** includes rejected and unrelated editions. Reopen the dialog to unlink or replace a match.

Links are local and keep reading and listening positions independent. Moving files can break links. Classic, DRM-free MOBI books with uncompressed or PalmDOC text open in the reflowable reader. KF8-only and Huff/CDIC editions are unsupported. MOBI formatting and internal links may differ from the original. PDFs retain their page layout and support zoom, page navigation and automatic page resume. Metadata extraction is best effort, with filename fallback for missing, encrypted or unsupported metadata. Language and abridgment warnings depend on available tags and wording.

### Page controls

In EPUB, MOBI and PDF readers, press Left for the previous page or Right for the next. Tap the outer 28% of either side of the page to turn it. Right-to-left EPUBs reverse the tap zones. The center stays available for normal reading gestures.

On Android, Volume Up goes back and Volume Down advances while reading. Open a reader dialog or leave the reader to adjust sound normally. On iOS, tap the speaker icon to enable page turns from system volume changes for the current session. This also changes the sound level. At the minimum or maximum, pressing farther in that direction produces no change and cannot turn a page.
