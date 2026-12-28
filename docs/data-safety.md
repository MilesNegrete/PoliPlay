# PoliPlay Data safety declaration

Draft for Android 0.2.2 (7) · `io.github.milesnegrete.poliplay` · December 23, 2026

## Play Console answers

In **App content → Data safety**, choose **Start** or **Manage**. Import [data-safety.csv](data-safety.csv) or enter the answer manually. The CSV uses Google's sample format. If Console has newer questions, review them before submitting.

| Question | Recommended answer |
| --- | --- |
| Does your app collect or share any of the required user data types? | **No** |
| Data types, purposes, encryption in transit and deletion requests | Leave skipped when the form branches on No. |
| Account creation, if shown | Users cannot create accounts in PoliPlay. |
| Independent security review, if shown | Leave unclaimed. |

## Why No fits this build

[Google's guidance](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en) defines collection by transmission off-device. Sharing can include transfers to another app on the device. A specific user action with an expected transfer can qualify for the sharing exception.

- **Local files and activity.** Selected media and documents, notes, folder permissions, catalog metadata, playlists, reading counts and playback positions stay local during normal use. Android supplies playback controls and metadata. Device backup and storage provider behavior depend on user settings.
- **Diagnostics and exports.** Issue history, device details and scan counts are displayed locally. The user explicitly chooses to copy, save or share a report or export a catalog and selects the destination. PoliPlay has no automatic reporting endpoint. The sharing exception alone would not exempt a direct upload to the developer.
- **Support.** The contact link opens an external mail app with the recipient address. The user writes and sends the message there. PoliPlay does not attach a report or transmit an email address itself.
- **Release evidence.** The release manifest allows foreground media playback, wake locks, network state checks and an app-specific receiver permission. It lacks INTERNET. The Android plugins handle file selection, media playback, platform integration, package details, storage, link launching and wake locks. Review found no advertising, analytics or remote crash reporting SDK. This was a static review without a network capture.

## Before submitting

Check all active versions across Play tracks and regions for different behavior. Compare the preview with the [published privacy policy](https://milesnegrete.github.io/PoliPlay/privacy/). Expect no data collected and no data shared with third parties. Resolve any discrepancy before submitting. Reassess when adding remote features, SDKs, accounts or changes to exports and diagnostics.
