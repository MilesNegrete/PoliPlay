# PoliPlay roadmap

PoliPlay brings Books, Audiobooks, Music, Video and Photos together. Local files work offline. A home server is optional.

The Flutter app reads EPUBs, displays photos, indexes local music and plays video, and plays music on Windows and Android. The repository includes Android, Linux, macOS, and Windows runners.

## Beta Readiness

**0.2.0 · Private Android beta** — Start with foldable support and diagnostics. Keep streaming and synchronization outside this milestone.

- [x] **Adaptive navigation.** Show a collapsible sidebar at 760 dp of usable width and a drawer on narrower Android windows. Keep the library mounted across layout changes.
- [x] **Reader and notes.** Place the two panes on opposite sides of a vertical hinge when both fit. Exercise draft, text selection and media selection continuity in automated resize tests.
- [x] **Local diagnostics.** Open More options → Diagnostics to review the build, Android model and OS, window metrics, library counts, last scan and up to ten recent issues. Copy, export, share or clear the history. Exclude filenames, paths, note text and stable device identifiers.
- [ ] **Physical foldable verification.** Confirm continuity of the reading position, scroll offsets, playback, keyboard and drafts on an actual Samsung foldable. Check diagnostics after a failed scan and a playback error.
- [x] **Release identity.** Android release builds use `io.github.milesnegrete.poliplay` and a dedicated upload key. Built and validated the signed 0.2.0+5 APK and AAB. Checked 64-bit library alignment and launched on a 16 KB emulator.
- [x] **Upgrade regression tests.** Upgraded signed build 4 to 5 on the emulator and confirmed Markdown and the activity period after relaunch. Automated storage tests cover legacy library migration, concurrent reader saves, damaged or future reader state, highlights, shelves, playlists, hidden sections and progress.
- [ ] **Play-delivered upgrade.** On a physical device, upgrade a populated library through the Play internal track. Confirm folder grants, reading and playback positions, notes, highlights, playlists and shelves. Exercise moved files, duplicate scans, revoked access and interrupted writes.
- [x] **Android first launch and folder access.** Offer skippable setup, explain offline access, identify unavailable folders and support adding, rescanning, reconnecting and removing read-only grants.
- [ ] **First-run field test.** Check Samsung My Files, external storage, permission loss and reauthorization on physical hardware. Confirm the steps make sense to a first-time user.
- [x] **Tester feedback.** Offer email contact and explain how to review a diagnostic report from the About screen.
- [ ] **Branding and crash handling.** Finalize branding. Review privacy before adding any remote crash reporting.

**0.2.1 · Samsung validation** — Test cover and inner screens, half-open posture, split screen, floating windows, large text and Samsung Keyboard. Switch screens while editing notes, selecting media, reading and watching video. Run locked-screen playback for 30 minutes, interrupt with a call, disconnect Bluetooth and verify resume after relaunch. Record the build, steps, expected result and actual result with a reviewed diagnostic report.

**0.3.0 · Closed beta** — Test additional devices, accessibility, large libraries and release-mode performance. Resolve reproducible crashes and data loss before expanding the test group. Confirm Play Console testing eligibility.

**1.0 · Play Store** — Complete privacy and Data Safety disclosures, content rating, foreground service declarations, third-party licensing review, screenshots and store listing. Verify installation and upgrades through Play.

## Play Store Compliance

**0.2.2 · Privacy and About**

- [x] Bundle the privacy policy for offline reading. Explain folder access, cached documents, notes, progress, diagnostics, exports, security, retention and deletion. Include a developer contact for privacy requests.
- [x] Add **More options → About PoliPlay** with the installed version, build number, privacy policy, contact and registered open-source licenses.
- [x] Publish the [privacy policy](https://milesnegrete.github.io/PoliPlay/privacy/) on GitHub Pages. Verified anonymous HTTPS access and matched the live text to the signed 0.2.2 bundle.
- [ ] Confirm support practices and add the public URL to Play Console. When updating `docs/privacy.md`, also update `privacy/index.html` on the separate `gh-pages` branch and verify both copies match.

**Before wider distribution**

- [x] Review Android 0.2.2 (7) permissions, SDKs and data flows and prepare [Data safety answers](docs/data-safety.md).
- [ ] Verify all active Play builds, review the Data safety preview and submit in Play Console.
- [ ] Complete target audience, ads, content rating and app access declarations in Play Console.
- [ ] Declare background media playback and record a short demonstration of starting playback, leaving the app and using system playback controls.
- [ ] Audit native media, codec, document and Flutter dependencies for license obligations. Review US export requirements, including encryption in bundled libraries.
- [ ] Prepare accurate listing copy, icon, screenshots using cleared media, and support details. Verify Play App Signing enrollment, internal-track installation, upgrades and pre-launch reports before closed testing.

## Foundation

1. **Profile EPUB reading.** Decode the binary trace in `performance.json` or capture a fresh profile-mode trace. Measure frame scheduling, build, layout and paint separately during idle reading, control animations and page turns. Check Galley and surrounding widgets. Aim for no recurring reader frames on a settled static page. Isolate frequent paints and prepare adjacent pages only if measurements justify the memory cost. Cancel stale work after font, theme or viewport changes.
2. **Unify the library.** Preserve existing library entries, settings and reading positions during migration. Give each work, edition, recording and source item a stable identity. Store text anchors independently of screen pagination and audio offsets independently of playback speed. Keep position history, annotations and alignment maps for each applicable edition pair. Linking must preserve both original positions.
3. **Validate shared playback.** Add missing platform runners and test media_kit on Linux, Windows, macOS, Android and iOS. Verify codecs, licensing, file permissions, background audio and hardware decoding. Resolve local files or server streams through a shared source interface. Keep playback independent of screen lifetimes.

## Players and annotations

4. **Music.** Implemented on Windows with albums, artists, playlists, search, shuffle, repeat, a persistent queue and a collapsible mini-player. System media commands support compatible headset controls. Output changes and audio interruptions pause playback. The reader and collapsed player use playback events without polling for progress. Remaining validation includes physical headset and interruption tests, plus feature parity on other platforms.
5. **Audiobooks.** Give recordings a separate library and playback state. Support M4B chapters and ordered multi-file books. Show whole-book and chapter progress together, speed-adjusted time remaining, chapter navigation, configurable skips, speed, sleep timer and automatic resume. Allow manual correction of classification and file order.
6. **Match books.** Scan accessible EPUB, MOBI and PDF metadata. Rank candidates by identifiers, title, author, language, series and edition. Ask before linking. Offer rejection, deferral, manual linking and unlinking. Remember rejected pairs and flag abridgments or translations.
7. **Book notes and audio clips.** Deliver the Markdown notebook in stages 7a–7d below. Keep bookmarks and audio clips available independently. Let listeners mark a start and end, preview and adjust the interval, then save a reference to the original recording. Show corresponding text only when a reliable mapping exists.
8. **Video.** Implemented local playback with fullscreen, seeking, embedded subtitles, audio track selection, speed controls and Continue Watching. Opening video pauses music and preserves the queue. Progress saves every ten seconds during playback and on pause, exit and backgrounding. Closing the player releases its decoder. Device validation remains for codecs, track switching and lifecycle events.

## Pre-Streaming Housekeeping

- **Mobile Menu Bar** Rather than having the menu bar for all the different libraries at the bottom, have it be a hideable sidebar.
- **More Sort Options** for books. Sort by author and file location. 
- **Export/import SQLite Database** export/import the SQLite Database so that users can modify it with scripts or AI or themselves.
- **batching** enable the user to select multiple books and add them as a series or shelf. Replace the "add book to series" button in the menu and have instead a "select" option with long press with a select all
- **playback speed for music**
- **Full screen music player**
- **Hitting the back button on android closes the app**
- **Playback speed video on Android does not works.** Always reverts to 1x speed.
- **DONE!!!!**

## Phase 7 — Reading and note-taking

- **7a. Highlight and annotate.** Select a passage, highlight it and add, edit or remove a comment. Save highlights and annotations in a readable Markdown (`.md`) file per book edition. Include stable passage anchors so highlights survive font and window changes. Use SQLite as a rebuildable index for these notes. Preserve external edits and flag conflicting changes before overwriting a file.
- **7b. Split-screen editing.** Show the book on one side and its editable Markdown file on the other. Allow resizing and independent scrolling. Autosave edits and preserve both positions when closing the pane. On narrow screens, offer a toggle between reading and notes. Typing should leave the book pane idle.
- **7c. Linked quotes.** Let readers insert selected text at the cursor as a Markdown blockquote with a chapter label and a link back to the exact passage. Keep the quote readable outside PoliPlay. If the edition is missing or the anchor no longer resolves, retain the quote and explain why the link cannot open.
- **7d. Note templates.** Offer a blank note and a Cornell Notes template with cues or questions, main notes and a summary. Insert templates without replacing existing writing.

**Acceptance test.** Annotate a passage, add a linked quote to Cornell notes in split view, then resize the pane and change the font. Restart PoliPlay and follow the link back to the highlighted text. Edit the Markdown file externally and confirm the change survives reopening and rebuilding the index.

## Home streaming and reading continuity

9. **Home sources.** Pilot Jellyfin for music and video and Audiobookshelf for spoken audio and books over LAN or an existing VPN. Support manual server entry, secure token storage, library selection, cached metadata and clear offline status. Prefer direct play, then remuxing or server transcoding when available. Keep local playback independent of server availability.
10. **Chapter alignment.** Match chapter titles and order, allowing manual corrections for introductions, omissions and split files. Label approximate jumps. Preserve independent positions when no match is reliable.
11. **Read Along.** Map timestamped narration to text anchors per edition and recording. Highlight the active sentence, turn pages automatically and allow tap-to-listen. Pause following on manual scroll and offer a return-to-narration control.
12. **Seamless Reading Continuity.** Switch from reading to narration at a selected sentence or the first visible passage, and from listening to the matching text. Offer optional context rewind. Show the nearest verified chapter when alignment is approximate. Keep the prior position recoverable and never infer an exact sentence from percentage alone.
13. **Cross-device resume.** Save progress locally first and retry synchronization after reconnecting. Retain competing offline positions and let the reader choose when they conflict. Test reading on one device, listening on another and returning to the ebook.
14. **Optional server processing.** Evaluate the planned Rust server for reusable speech alignment and synchronization. Make processing opt-in and cache maps by content version. Invalidate maps when files change.
15. **Release validation.** Run the full workflow on all five platforms. Test denied permissions, missing files, unsupported codecs, network loss, interruptions, app restarts and edition mismatches. Compare frame traces, memory and battery use with the baseline, including reading with background music and synchronized narration.

## First continuity acceptance test

Link an ebook and recording, start listening from a selected passage, stop mid-chapter and reopen the ebook. Verify that the matching passage is visible after a font change. Repeat offline with local files, with a missing chapter and with an unrelated recording. Confirm that uncertain matches never overwrite a saved position and that unlinking preserves annotations.

## Post-release features

### Reading and knowledge management

- **Live Markdown rendering.** Update formatting as the user types, keeping the cursor and selection in place.
- **Obsidian vault linking.** Let users choose a folder inside an existing Obsidian vault. Save standalone notes and media notebooks directly there as Markdown files. Both apps edit the same files. Detect conflicting edits before saving and preserve passage links.
- **Backlinks.** Connect notes and media with `[[WikiLinks]]` and show incoming references.
- **Highlight colors.** Let readers assign colors and labels such as Question or Research to passages.
- **Flashcards.** Turn highlights into cards for spaced repetition and link each card to its source.
- **Dictionary integration.** Look up selected words and save them to a personal vocabulary list.
- **Reading journal.** Organize reading sessions, highlights and reflections by date.

### Media organization

- **Smart shelves.** Populate shelves automatically using rules such as genre, progress or date added.
- **Universal search.** Search media metadata, book text, notes and highlights together. Open a result at the matching passage.
- **Custom cover art.** Replace book covers, movie posters, album artwork and thumbnails.
- **Metadata fetching.** Look up missing descriptions, creators, genres and artwork in online databases.
- **Custom tags.** Assign multiple searchable tags to items across media types.
- **Duplicate detection.** Flag possible duplicate files and alternate editions for review.
- **Cross-media collections.** Group related items such as a book, its film adaptation, the soundtrack and a notebook.
- **Library cleanup.** Find missing files, broken links and incomplete metadata.

### Playback and entertainment

- **Sleep timer.** Stop playback after a set duration or at the end of a chapter. ✓
- **Video annotations.** Attach Markdown notes to timestamps and jump back to the scene. ✓ 
- **Audio annotations.** Bookmark and annotate moments in audiobooks and songs. ✓
- **Picture-in-picture.** Keep video visible while browsing the library.
- **Synchronized lyrics.** Follow lyrics in time with music playback.
- **Text-to-speech.** Read ebooks aloud without a separate audiobook recording.
- **Custom equalizer.** Save sound profiles for music, dialogue and narration.
- **Ambient reading.** Play background music or environmental sounds while reading.
- **Photo memories.** Create slideshows from dates, folders or albums.
- **Migrate Playlist** add playlists from media apps like VLC.

### Personalization and productivity

- **Themes.** Let users choose an app-wide theme and remember their preference across sessions. 1/2 ✓
- **Customizable dashboard.** Rearrange widgets and choose which statistics appear on Home.
- **Reading goals.** Set targets for books, words, pages or reading time.
- **Media statistics.** Explore reading, listening and viewing habits over time.
- **Year in review.** Summarize personal media activity and milestones each year.
- **Focus mode.** Hide navigation and playback controls to reduce distractions.
- **Custom keyboard shortcuts.** Remap common actions.
- **Multiple profiles.** Keep each person's library, preferences, progress and notes separate.

### Privacy and ownership

- **Local network synchronization.** Sync devices over the local network without a cloud account.
- **Encrypted backups.** Back up and restore notes, metadata, preferences and reading history.
- **Portable library.** Store the library database and settings alongside media on an external drive.
- **Automatic folder monitoring.** Detect added, renamed and removed files and preserve links when files move.
- **Plugin support.** Allow community-developed extensions and integrations.

### Cross-media experiences

- **Study mode.** Bring an ebook, narration, a Markdown notebook and flashcards into one workspace.
- **Universal annotations.** Give every media item a notebook. Reference book passages, scenes and audio timestamps in the same note and surface the connection from each source.
- **Media universes.** Connect collections around a subject, fictional world, historical event or research project.
- **Personal research assistant.** Offer an optional local-first AI assistant that answers questions about the library and cites exact passages or timestamps.
- **Personal media timeline.** Show reading, viewing, listening, photography and writing activity in chronological order.
