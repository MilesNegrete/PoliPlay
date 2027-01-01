# PoliPlay

PoliPlay is a unified library for books, audiobooks, photos, videos, and music.

## Device setup

Fresh Android installations offer five optional steps. Choose the display type and device features, adjust reading controls, select library sections and a starting section, then add folders or finish later. **More options → Settings → Device and Appearance** lets you change these choices or run setup again on Android. Color mode offers Paper, Night, OLED, Sepia, Forest, and Slate. E Ink and High contrast keep their own black-and-white look. iOS uses the available window and supported hinge information automatically.

In the library, **Ctrl+1** through **Ctrl+8** open visible sections in order, **Ctrl+,** opens settings and **Ctrl+Space** toggles playback. On wide screens, select the info button in the Books list to preview details. Expand the music player to use it beside the library when space permits.

On Android, dropping supported media from another app copies it into PoliPlay's private Imports folder. Removing the folder from the library leaves those copies in place. Uninstalling PoliPlay removes private copies. Regular folder scans continue to read the original files in place.

## Privacy and support

Open **More options → About PoliPlay** to see your version and build number, read the [privacy policy](docs/privacy.md) offline, contact the developer or view registered open-source licenses. If you report a problem, include the steps to reproduce it. You can review a report in **More options → Settings → Diagnostics** and decide whether to share it. Avoid including private media, notes or a catalog export in a support request.

## Front end

The front end is built with Flutter. Home shows estimated words read for the selected week, month, or year, library photo count, and the last selected media. Music listening time tracking is planned. Use **Scan folder for all media** to add a folder. Scanning reads files in batches of five and adds each finished batch to the library, so you can browse while a large folder is still being scanned. PoliPlay keeps every saved folder, including separate folders on the same volume and folders on other volumes. Open **Books**, **Audiobooks**, **Pictures**, **Music**, or **Video** to browse each collection. Supported files include EPUB, classic MOBI, PDF, and CBZ books, photos (JPEG, PNG, GIF, BMP, and WebP), common video formats (including MP4, MOV, MKV, AVI, and WebM), and audio formats (including MP3, M4A, WAV, FLAC, OGG, and Opus). The scanner reads book titles and authors from ebook metadata when available and falls back to the filename when metadata is missing or damaged. Select a book to open it in the built-in reader, or select a photo to view and zoom it. The reader restores your position and saves font size, font family, and light/dark mode. Links inside books navigate within the book; external links open in the system browser. The library index is saved in the user's application data directory and restored when PoliPlay starts; the media files stay in their original folders.

## Shelves and book series

On Android, tap the menu icon or swipe in from the left to open the library drawer. Back dismisses the current view or selection, then returns to Home.

In Books, Music, and Video, tap the grid icon next to the shelf filter to browse artwork only. Tap the list icon to restore details. Each library remembers its view. Missing artwork uses a title tile. Long-press a song for playback and playlist options.

In Books, use the pencil for a single book. Long-press a book or choose **More options → Select** for a batch. Tap more books or use **Select all** for the current shelf. Tap the list with a plus sign, choose **Add to Series** or **Add to Shelf**, and enter or pick a name. Each item has one shelf. New series members follow existing books in selection order. Sort by title, author, series, file location, format, or word count (longest first).

Sort by **Series** to browse each series as one stacked tile. The front cover defaults to the furthest book you have started, or the first book in an unread series. Tap the tile to open that book. Right-click or long-press a series or one of its books and choose **View Series**. Tap a cover to read, use the number menu to reorder a volume, or pin a cover to keep it on top. Unpin it to follow reading progress again. **Edit Series Metadata** on the stack applies changes to every book in the series.

In Notes, Video, Music, and Pictures, long-press or right-click an item and choose **Edit Metadata**. Clear the shelf field to remove an item. Changes survive rescans at the same path. Book covers, embedded song artwork, and video previews are loaded locally when available.

Right-click a book and choose **Change Cover** to pick a page or image from that book. In a PDF, right-click a page and choose **Set as cover**. In an EPUB or MOBI, right-click the page or use **Set as cover** to use an image from the current chapter. **Use original cover** restores the cover stored in the file. Custom covers stay on this device and follow the book if you move the file.

## Organizing book files on desktop

In Books, choose **Organize book files** for the whole library, including other shelves. For a subset, select books and choose **Organize files** from the list-plus menu. Enter a destination such as `Books/Comics` relative to the scanned folder, or choose Series, Author, Author / Series, or Format. Preview the destinations and skipped items, then choose **Move**. On macOS, select the same library folder to authorize changes. The saved bookmark remains read-only.

These are one-time moves of original files. PoliPlay keeps filenames, skips missing tags and occupied destinations, and leaves empty folders in place. If you moved files in Finder, scan the library folder again before organizing. A rescan discovers the new paths but cannot reliably match old progress to those files.

## Wi-Fi progress sync

Open **More options → Settings → Wi-Fi progress sync** on both devices on the same trusted network.

1. On Linux, choose **Host**. Enter an existing sync user and password, or create a username and a unique password of 15–128 characters. Show the QR code.
2. On Android, choose **Join → Scan QR code** and point the camera at the Linux screen. The QR code expires in two minutes and works once. Only scan codes from your own trusted devices. You can also use **Open QR image** with a local PNG or JPEG.
3. The first sync starts immediately. You can leave Settings after pairing. Keep both apps running. The joining device syncs at startup, on resume, after closing a reader or video, and once a minute while running. Mobile operating systems can suspend background apps.
4. Turn off **Automatic sync** to pause, **Forget** to remove a saved host on the client, or **Revoke** on the host to block a device. Removing a sync user revokes all their devices. Each joining device remembers one host. A host can pair with multiple clients.

Sync is bidirectional. Each account grants access to the same library’s progress. PoliPlay matches the full serial and file fingerprint, so both copies need the same category and ISBN. It keeps the farther saved page or reading position and the larger video resume time. Rewinds, cleared history and completed videos without a resume time do not clear the other device. Audiobooks, podcasts, music, notes, reading statistics and media files are excluded.

Discovery uses local IPv4 UDP broadcasts on port 42836. Encrypted transfers use TCP on the same port. Allow local network access if prompted. The QR code includes local IPv4 addresses, so initial pairing works without discovery broadcasts. If a host changes address and discovery is blocked, forget the host and pair again. Guest Wi-Fi networks can prevent devices from reaching each other.

## Media serial numbers

Open **Details** for music, podcasts, photos and videos, **Edit Metadata** for books, or **File order** for audiobook files. Each serial ends in eight digits derived from the file size and samples from the beginning, middle and end. Identical copies share these digits. Editing or converting a file can change them.

Books use B followed by a valid ISBN when available. Audiobook files use B. Series use S, movies M, web videos W, podcasts P, music C and photos O. Use **Edit Metadata → Video type** to override automatic video classification. Changing the category or correcting an ISBN changes the prefix.

SQLite exports include read-only `Serial` and `Fingerprint` values for readable media. Eight digits can repeat, so imports use the longer fingerprint to match a moved file within the same media category. Ambiguous matches without a matching path are skipped. Older exports still match by path.

## Editing library metadata in SQLite

Choose **More options → Settings → Export SQLite Database**. Open the exported file with a SQLite editor or script. The `catalog` table has one row per item. Keep `kind`, `path`, and `original` unchanged so PoliPlay can match each item and detect conflicts. The file includes private titles and paths, so review it before sharing.

- Edit `Title` and `Shelf` for display names and organization. Notes use their edition ID as the path. Note text stays in Markdown.
- Books also have `Author`, `Series`, numeric `"order"`, and `fields` (a JSON object of string metadata). Use the dedicated columns for title, author, and series. Format and word count are informational.
- Songs and audiobook tracks include `Artist`, `Album`, and a nonnegative integer `track`.

For example, `UPDATE catalog SET Shelf = 'Favorites' WHERE kind = 'books' AND Author = 'Ursula K. Le Guin';` changes a group of books in one step.

Commit changes and close the database. Choose **More options → Settings → Import SQLite Database** and confirm the matching item count. Only edited fields on existing items are merged. If the same field changed locally, export a fresh copy and reconcile the edits. Adding or deleting rows does not add or remove files. The export contains metadata only and excludes media, reading history, and playback state.

## Video

Open **Video** and select a file. Use the timeline to seek, the fullscreen button to expand the player, and the settings menu to change speed or select embedded audio and subtitle tracks. Starting a video pauses music and keeps the queue.

**Continue Watching** lists unfinished videos in the current library, most recent first. PoliPlay saves the position every ten seconds during playback and when you pause, leave the player, or background the app. Finished videos remain available in **All videos**. Progress is stored locally by file path or Android document URI, so moving or renaming a file can break its resume link.

## Installing on Linux Mint 22 (x86-64)

After setting up Flutter as described below, build and install from the project root with GTK 3 and libmpv development files, desktop-file-utils and dpkg installed.

```sh
flutter build linux --release
./linux/build-deb.sh
sudo apt install ./build/poliplay_0.2.2+7_amd64.deb
```

The package installs a standalone copy under `/usr/lib/poliplay`. If you previously ran `linux/install-launcher.sh`, move the old launcher out of the menu so it cannot override the package.

```sh
mv -i ~/.local/share/applications/com.example.poliplay.desktop ~/poliplay-launcher.desktop.bak
update-desktop-database ~/.local/share/applications
```

In Files, right-click a supported file, choose **Properties → Open With**, select **PoliPlay** and click **Set as default**. Repeat for each file type you want. Each file opens in a new instance. Standalone M4B files play as audio. To uninstall, run `sudo apt remove poliplay`.

## Running locally

Use Flutter 3.50.3 (which includes Dart 3.14.3) to match the project's lockfile. Run `flutter pub get --enforce-lockfile` from the project root.

- On Linux, run `flutter run -d linux`. To add the x64 release to your desktop menu, run `flutter build linux --release` followed by `./linux/install-launcher.sh`. The launcher points to the build directory, so rebuild after cleaning it.
- On Windows, install Visual Studio's **Desktop development with C++** workload and a Windows SDK. Run `flutter run -d windows` or build with `flutter build windows --release`.
- On macOS, install full Xcode, open it to complete setup, and check `flutter doctor -v`. Run `flutter run -d macos`. Use `flutter build macos --release` for a release build.
- For Android, install the Android SDK and accept its licenses with `flutter doctor --android-licenses`. Run `flutter build apk --debug` to build `build/app/outputs/flutter-apk/app-debug.apk`, or use `flutter run` with an Android device or emulator.

The macOS app uses Swift Package Manager and runs in the App Sandbox. Select a folder with **Scan folder for all media** to grant read-only access. PoliPlay saves a security-scoped bookmark for each folder. macOS does not allow scanning an entire volume, so add each media folder separately, such as Books, Music, and Video. If a volume is disconnected, the saved entries stay in the library. Reconnect the volume, or choose **More options → Settings → Library Folders → Reconnect**.

## First launch on Android

Choose **Choose a folder**, open a media folder in the Android picker and tap **Use this folder → Allow**. If Android disables the button, open a subfolder. PoliPlay requests persistent read access to the selected folder and its subfolders. Local media stays in place and works offline. Choose **Skip for now** to use Notes without granting access. Cancelling the picker leaves setup available.

Use **More options → Settings → Library Folders** to add another location, rescan for new media or remove a folder. This works on Android and desktop. Removal releases that folder’s saved read permission and removes its entries from the library. Original files and notes stay in place. Overlapping folders can still provide access to the same files.

If Home reports missing access, reconnect removable storage or choose **Review folders → Reconnect** and select the original folder again. For moved or renamed folders, add the new location before removing the old one. Folder changes can affect path-based progress and playlist links.

## Audiobooks on Android, macOS, and Windows

Rescan existing folders to find M4B recordings. Each M4B is a separate book. PoliPlay reads Nero and QuickTime chapters and falls back to a single chapter if the file has no readable chapter markers.

For a multi-file book, put its tracks together in a subfolder such as `Audiobooks/Novel/01.mp3` and `Audiobooks/Novel/02.mp3`. Tracks use embedded track numbers when available, then natural filename order. Use **Classify audio** to move files between Music and Audiobooks without moving them on disk. Use **File order** to rearrange a book.

Select a recording to resume it. **Chapters** jumps to a chapter or file. Tap the speed or skip chips to change them, or set **Sleep timer** to pause after a chosen interval. Whole-book time remaining adjusts to playback speed when all file durations are available. Positions are saved by file and media time, so changing speed or reordering files preserves your place. Starting a recording pauses music and preserves the queue.

## Music playback

Tap the speed label in the player to choose 0.5× through 2×. The full-screen icon expands the current track. Use the down arrow or Android Back to return to the library without restarting playback. On a phone, Stop is the X in the full-screen player, and the volume slider sits at the top of that screen. The Play next banner shows the upcoming song; tap it to open the queue.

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

On Android, music can continue with the screen locked or while another app is open. Use Android's media notification to pause or resume, or expand the player and tap the X to end playback.

The Rust server is still planned for other media types; local media scanning currently reads folders directly.

### Matching audiobooks to ebooks

Rescan your library to index EPUB, MOBI, PDF and CBZ metadata. In Audiobooks, use **Match ebook** beside a recording. Expand **Recording details** to correct the title or author and add an identifier, language, series or edition. Select a suggestion and confirm **Link**. **Later** leaves the decision open. Rejecting a suggestion hides it for that recording. **Show all for manual linking** includes rejected and unrelated editions. Reopen the dialog to unlink or replace a match.

From Books, select one book and choose **Add selected books → Linked audiobooks**, or use **Linked audiobooks** in the desktop details panel. Search for a recording, select it and confirm **Link**. Use **Listen** to open the recording. From **Match ebook**, choose **Read linked book** to open the ebook. Each audiobook file retains its own serial, and the SQLite export lists its ebook under `LinkedBookSerial`.

Links are local and keep reading and listening positions independent. Moving files can break links. Classic, DRM-free MOBI books with uncompressed or PalmDOC text open in the reflowable reader. KF8-only and Huff/CDIC editions are unsupported. MOBI formatting and internal links may differ from the original. PDFs retain their page layout and support zoom, page navigation and automatic page resume. CBZ comics open as image pages with the same page turns, zoom, two-page spreads and resume. ComicInfo.xml supplies title, writer, series and number when present. Metadata extraction is best effort, with filename fallback for missing, encrypted or unsupported metadata. Language and abridgment warnings depend on available tags and wording.

### Page controls

In EPUB, MOBI, PDF and CBZ readers, press Left for the previous page or Right for the next. Tap the outer 28% of either side of the page to turn it. Right-to-left EPUBs and CBZ files marked as manga reverse the tap zones. The center stays available for normal reading gestures.

On Android, enable **Physical page-turn buttons** in Device & Appearance. Volume Up goes back and Volume Down advances while reading. Open a reader dialog or leave the reader to adjust sound normally. On iOS, tap the speaker icon to enable page turns from system volume changes for the current session. This also changes the sound level. At the minimum or maximum, pressing farther in that direction produces no change and cannot turn a page.

### Highlights and comments

Select text in an EPUB, MOBI or copy-enabled text PDF and use **Highlight selection** in the reader toolbar. Leave the comment empty for a plain highlight. Open **Book notes** with no selection to edit a comment, clear it while keeping the highlight, or remove the highlight. In EPUB and MOBI you can also tap a highlight.

Each edition has a Markdown file under the app’s documents directory in `PoliPlay/Notes`. Book notes shows the full path. You can edit comments between the Markdown markers and add your own sections outside the marked passages. Keep the HTML comment markers intact. Reopen Book notes to reload external edits. The reader checks for changes before saving and rebuilds the edition’s entries in `notes.sqlite` from Markdown when opened.

### Editing Markdown while reading

Use **Toggle Markdown editor** in the EPUB, MOBI, PDF or CBZ toolbar. Drag the divider to resize the panes. Below 720 logical pixels, the editor replaces the book view until you choose **Back to book**. Closing and reopening the pane within the same reading session restores the editor cursor, scroll position and split width.

Choose **Preview Markdown** (the eye icon) to render headings, lists, emphasis, code, blockquotes and links in the current draft. Tap or click a paragraph to edit its Markdown in place. Other paragraphs stay formatted. Select another paragraph or use the checkmark to render your changes. Use **＋ Add paragraph** to write at the end. Book passages stay protected while their comments remain editable. Choose **Edit Markdown** to return to the full source. Preview hides PoliPlay’s highlight markers and displays image descriptions without fetching images.

New highlights include a clickable **Chapter 3** or **Page 4** label beneath the passage. The Markdown link stores the exact location, including multiple pages for PDF selections. The chapter number follows the EPUB or converted MOBI spine order. Existing highlights remain intact.

Edits save after 600 ms of inactivity and when you close the pane. If the file changes on disk, the editor keeps your draft open. Copy any changes you want to keep before choosing **Reload from disk** and confirming **Discard and reload**.

### Media notes

Videos, photos, music, and audiobooks each have a Markdown notebook, stored beside book notes in `PoliPlay/Notes`. Use **Toggle Markdown editor** in the player or photo viewer. Drag the divider to keep the media and notes side by side. Below 720 logical pixels, the editor replaces the media until you go back.

Choose **Insert timestamp** while a video, song, or audiobook is playing. PoliPlay writes a Markdown link such as `> [12:34](poliplay://time/video/…/754000)` at the cursor. Audiobook links keep the file and in-file time, so a multi-file recording stays in one notebook. Choose **Insert photo link** to add a link that reopens that picture. From the collapsed music banner, Notes expands the player and opens the editor.

Tap a timestamp or photo label, or choose it from **Linked moments**, to jump back to that moment or photo. If the file has moved, the note stays readable and PoliPlay explains that the media cannot be opened.

### Notes library

Open **Notes** in the sidebar or bottom navigation to see book notebooks, media notebooks, and standalone notes, most recently edited first. Select a book or media notebook to edit the same Markdown file used beside that item. Choose **New note** to create a separate notebook without opening a book. The first Markdown heading provides the title. Use **Refresh notes** after editing files outside PoliPlay.

On macOS and Windows, use the folder icon beside a note or in its editor to select its Markdown file in Finder or File Explorer. The folder icon beside **Refresh notes** opens the entire Notes folder.

### Linked quotes and templates

Choose **Blank note** or **Cornell Notes** when creating a note. In an existing editor, **Templates** inserts a new section at the cursor, after any selected text. Cornell Notes includes cues or questions, main notes and a summary.

To quote a passage, place the cursor in the book’s Markdown editor, select text in the reader, then choose **Highlight selection** → **Insert linked quote**. You can also insert a quote from an existing highlight. If the editor is closed it opens automatically. Insertions inside a managed highlight move to the end of that block to keep its markers intact.

Tap the bracketed chapter or page label in the editor, or choose a passage from **Linked quotes**. PoliPlay checks the edition and selected text before navigating. The link uses a fingerprint of the library source and document positions. Moving or renaming the source may prevent the Notes library from locating it. The blockquote remains readable in any Markdown editor. Timestamp and photo links in media notebooks work the same way from the Notes library.

## Android beta releases

The release application ID is `io.github.milesnegrete.poliplay`. Debug builds retain `com.example.poliplay` so existing development installs can still open their libraries. Profile builds use `io.github.milesnegrete.poliplay.profile`. These are separate Android apps. Installing the beta does not transfer debug notes, settings, folder grants or playback data. Keep any old installation containing important data. The SQLite catalog export covers metadata only.

Release builds load `~/.android/poliplay/signing.properties`. To use an alternate secure location, set `POLIPLAY_SIGNING_PROPERTIES` to the absolute path of the properties file. It must specify `storeFile` (absolute or relative to the properties file), `keyAlias` and `storePassword`. Set `keyPassword` if it differs. Keep the keystore and credentials outside source control and maintain an encrypted backup. Never paste credentials into build logs or issue reports.

1. Increment the Android build number in `pubspec.yaml` for each new Play upload.
2. Run `flutter analyze` and `flutter test`. The upgrade tests cover legacy storage, overlapping saves and invalid reader state.
3. Run `flutter build appbundle --release` to create `build/app/outputs/bundle/release/app-release.aab`. Verify it with `jarsigner -verify` and compare the signing certificate with the expected upload certificate.
4. Use the Play internal track for testers who should receive subsequent Play updates. A directly installed APK signed by the upload key cannot be upgraded in place by Play if Play signs with a different app signing key.
5. For local upgrade checks, build two release APKs with the same application ID and signer and increasing version codes. On a disposable device install the first APK, scan media, create a note and change preferences. Use `adb -s SERIAL install -r NEW.apk` without clearing storage. Reopen the note and media, check selections and resume positions, then repeat after a cold start.
