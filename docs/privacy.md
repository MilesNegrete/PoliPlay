# PoliPlay Privacy Policy

**Effective December 23, 2026**

Miles Negrete develops PoliPlay, an offline library, media player and note-taking app. You can use it without an account. PoliPlay does not send your library, notes or usage history to the developer automatically. It does not sell personal data, display ads or use advertising trackers.

## Files you choose

PoliPlay reads files you open and scans folders you select, including their subfolders. It uses filenames, folder locations, document identifiers, cover images and media information to organize and display your books, photos, audio and video. It may cache copies of documents or artwork on your device so it can open them again.

PoliPlay asks for ongoing read-only access to selected folders, including more than one folder on the same volume and folders on different volumes. On Android you can skip this step and write notes without granting access. To stop scanning a folder and release its saved permission, go to **More options → Library folders → Remove**. This leaves your original files and notes in place. A file can still be accessible through another folder you selected.

## Library and notes

PoliPlay saves settings, shelves, metadata edits, playlists, queues, reading and playback positions, and daily reading counts on your device. It uses these records to restore your library, show activity and resume where you left off. Notes, highlights, quotations and passage links are stored locally in Markdown files and a searchable index.

When you play audio, Android can show playback controls and media information such as the track title on the lock screen and connected devices. Your device settings control what others can see.

## Optional Wi-Fi progress sync

Choose **Host** to create a single-use QR code containing local addresses, a host certificate fingerprint and a random invitation valid for two minutes. Keep the code private. Scan it with the joining device’s camera or open a QR image. The app processes the QR image locally. The sync password stays on the host, which stores usernames and salted Argon2id password hashes.

Pairing enables automatic progress exchange while the apps are running. The host saves its TLS identity, a device label and a hash of each device credential. The joining device saves the host address, certificate fingerprint and its own credential. PoliPlay tries the saved address first and can broadcast a local discovery request if it changes. Discovery excludes credentials and library information. Authorized devices share the same library progress.

During sync, the devices exchange media serials (which can include ISBNs), file fingerprints, reading positions and video resume times. The exchange excludes file paths, titles, media files, notes and daily reading counts. No sync data goes to a developer service. Leaving Settings keeps automatic sync enabled. Turn off **Automatic sync** on the host to close its listener. You can forget a host, revoke a device or remove a sync user in Wi-Fi progress sync.

## Optional ISBN lookup

When you choose **Look up ISBN on Open Library**, PoliPlay sends the ISBN to Open Library over HTTPS. Open Library receives your IP address and an app identifier with the request. PoliPlay does not upload book files, notes or other library metadata for this lookup. Manual editing works offline.

## Diagnostics and support

PoliPlay keeps the most recent scan result and duration and up to ten recent issue categories with timestamps. **More options → Diagnostics** shows this history alongside the app version, device model and operating system where available, screen and display settings, and library counts. The report excludes filenames, paths, note text and unique device identifiers.

PoliPlay does not automatically upload reports. You decide whether to copy, save or share a report. If you email the developer, the developer receives your email address, message and any attachments you include and uses them to respond and investigate the issue. Send only what is necessary. You can ask the developer to delete your correspondence using the address below.

## Exports, links and other services

A library catalog export can include private titles, file locations, note titles, authors and other metadata. Review exports before sharing them. Copying a report puts it on your device clipboard. When you share or export information, the apps, storage providers and recipients you choose can receive it.

Opening an external link passes its address to your browser or another app. A file provider may download a file you select from cloud storage. Your operating system may back up or transfer app data according to your settings. These services handle information under their own privacy policies.

## Storage, security and deletion

On Android, PoliPlay uses app-specific storage and the operating system’s access controls. It does not add a separate password or encryption layer to notes or exports. Protect your device and any copies you make.

Local records generally remain until you delete them or clear the app’s storage. Removing a folder can leave cached files, preferences, notes and progress records. In **Diagnostics**, choose **Clear history** to erase the scan and issue history. Android’s **Clear cache** removes temporary app files.

To erase all local PoliPlay data on Android, open **Settings → Apps → PoliPlay → Storage** and choose **Clear storage** or **Clear data**. This also erases locally saved notes and progress. Save anything you want to keep first. Removing the app also removes its app-specific Android storage. Delete separate exports, backups and shared copies through the services or locations where you saved them.

## Privacy questions

Contact Miles Negrete at [milesnegrete@gmail.com](mailto:milesnegrete@gmail.com) about this policy or a privacy request. The developer cannot access or erase files stored only on your device.
