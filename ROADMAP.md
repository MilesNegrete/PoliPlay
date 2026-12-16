# PoliPlay roadmap

PoliPlay brings Books, Audiobooks, Music, Video and Photos together. Local files work offline. A home server is optional.

The current Flutter app reads EPUBs, displays photos and indexes local music and video. Only the Linux runner is checked in. The milestones below are planned work.

## Foundation

1. **Profile EPUB reading.** Decode the binary trace in `performance.json` or capture a fresh profile-mode trace. Measure frame scheduling, build, layout and paint separately during idle reading, control animations and page turns. Check Galley and surrounding widgets. Aim for no recurring reader frames on a settled static page. Isolate frequent paints and prepare adjacent pages only if measurements justify the memory cost. Cancel stale work after font, theme or viewport changes.
2. **Unify the library.** Preserve existing library entries, settings and reading positions during migration. Give each work, edition, recording and source item a stable identity. Store text anchors independently of screen pagination and audio offsets independently of playback speed. Keep position history, annotations and alignment maps for each applicable edition pair. Linking must preserve both original positions.
3. **Validate shared playback.** Add missing platform runners and test media_kit on Linux, Windows, macOS, Android and iOS. Verify codecs, licensing, file permissions, background audio and hardware decoding. Resolve local files or server streams through a shared source interface. Keep playback independent of screen lifetimes.

## Players and annotations

4. **Music.** Add albums, artists, playlists, search, shuffle, repeat and a persistent queue. Support headset and system controls, interruptions and a collapsible mini-player. Hide progress subscriptions during immersive reading so music does not repaint the book.
5. **Audiobooks.** Give recordings a separate library and playback state. Support M4B chapters and ordered multi-file books. Show whole-book and chapter progress together, speed-adjusted time remaining, chapter navigation, configurable skips, speed, sleep timer and automatic resume. Allow manual correction of classification and file order.
6. **Match books.** Scan accessible EPUB, MOBI and PDF metadata. Rank candidates by identifiers, title, author, language, series and edition. Ask before linking. Offer rejection, deferral, manual linking and unlinking. Remember rejected pairs and flag abridgments or translations.
7. **Save passages.** Add bookmarks, highlights, notes and clips. Let listeners mark a start and end, preview and adjust the interval, then save a reference to the original recording. Show corresponding text only when a reliable mapping exists.
8. **Video.** Add fullscreen playback, seeking, subtitles, audio tracks, speed and Continue Watching. Pause music and retain its queue. Save video progress on pause, exit, backgrounding and every ten seconds during playback. Release inactive decoders.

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
