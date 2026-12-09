# Monterey release acceptance

Run on the mid-2015 Intel MacBook Pro with macOS 12.7.6. Record results in
[current-state.md](current-state.md). A source inventory, synthetic test, resource probe, or helper
handshake does not accept a live feature. All live scenarios below remain pending until recorded.

## Build and package

Select full Xcode 14.2 with Swift 5.7, then run from the repository root:

```sh
./scripts/check-monterey.sh
python3 scripts/verify-app.py build/Olaz.app
```

The check runs the upstream test inventory, `swift build`, the complete XCTest target, debug
packaging, and release packaging. The final `build/Olaz.app` is a release build, ad-hoc signed
unless `OLAZ_SIGN_IDENTITY` was supplied. The resource-only probe reads no account storage.
For a distribution build, use the existing `scripts/release.sh` with a Developer ID identity and
notarization keychain profile, then run `python3 scripts/verify-app.py build/Olaz.app --distribution`.
Do not describe an ad-hoc release build as notarized or Gatekeeper-approved.

Optional integration tests, using a pinned official DMG or downloading it from VNG:

```sh
OLAZ_ZALO_DMG=pinned swift test --filter ZaloRuntimeTests
OLAZ_NETWORK_TESTS=1 swift test --filter ZaloRuntimeTests.testZaloMeOffersMacInstaller
```

The fingerprint-helper transport tests explicitly skip without a compatible built helper.
URLSession remains the default Monterey transport. Keep those skips visible in the test report.

## Installation, recovery, and storage

Use a separate macOS test user for clean-profile and destructive storage-switch scenarios, so the
existing signed-in profile stays available. Quit Olaz before copying the replacement app or
running an authenticated engine probe. Do not run two desktop sessions for the same test account.

| Scenario | Reproduction and expected result |
| --- | --- |
| Fresh installation | Copy the release app to Applications and double-click in Finder. With no Olaz profile, download and verify the pinned runtime; reach QR, scan and confirm on the phone. |
| Interrupted first download | Quit during download, reopen, and retry. No partial runtime should be used; successful retry reaches QR. |
| Interrupted update | In the test profile, interrupt runtime preparation and each promotion boundary. Reopen with complete `current.previous` but absent/incomplete `current`, then with both complete. Recover the old copy in the former case and retain the new copy in the latter; retry pending installation. Synthetic coverage is `UpgradeRecoveryTests`. |
| Existing session and data | Upgrade the app over an existing installation, reopen, and verify account, conversations, settings, readable imported history, and no new login prompt. |
| Existing IndexedDB | Start with an existing IndexedDB profile; confirm it keeps IndexedDB and history after relaunch. Run phone sync and verify imported history after another relaunch. |
| Fresh SQLite | Start a clean profile; confirm SQLite, send/receive, run phone sync, quit and reopen. Verify imported history and session. |
| Switch to SQLite | In the IndexedDB profile, Settings → Dữ liệu → Chuyển sang SQLite. Confirm the warning, relaunch, log in, re-sync from the phone and verify history. Do not expect automatic history migration. |
| Repeated launch | Quit/reopen three times after sync and again after an app upgrade. No duplicate messages or lost preferences. |

## Live feature matrix

Use a second participant and check both sessions for actions that change shared state.

| Area | Required checks |
| --- | --- |
| Messaging | Text both directions, incoming list/unread refresh, marked Vietnamese IME composition, failed-send draft recovery, pagination preserving the visible message. |
| Reconnect | Disconnect networking, send from the second participant, reconnect; messages arrive once and unread/read state converges. Repeat with Olaz in the background. |
| Chat actions | Reply/quote, mentions, reactions/details, typing/read state, forward, copy/protected copy, recall, delete/undo, pin/unpin, stars, polls, stickers, contact cards, reminders/invites. |
| Navigation/privacy | Conversation and loaded-history search, quick switcher, labels, favorites/pins, mute, hidden PIN unlock/relock, stranger folder; locked content stays out of previews, viewers and notifications. |
| People/groups | Incoming/outgoing friend requests, contact updates from another session, group creation with/without avatar, resulting group/member/invite flows. |
| Files/media | Photo/video/file pickers and drops, download/save/reveal/Quick Look, failure/retry/cancel, My Cloud, shared media and zCloud paging/filtering, image zoom, video playback/seeking. Record unsupported encrypted-file/JPEG XL paths separately. |
| Encryption | Encrypted test conversation: text and media both directions, encrypted video playback and seeking, no change to signed-runtime or encryption checks. |
| Calls/capture | Incoming/outgoing voice/video/group calls, add participant, accept/decline, mute/camera/hangup/helper failure; granted/denied mic/camera. Capture/select/annotate/cancel/send/My Cloud/share; granted/denied screen recording. |
| Notifications/preferences | Permission granted/denied, background delivery and click-through to the intended chat, hidden/muted suppression, appearance and notification preferences after relaunch. |

## Large account and failure records

On the release app, record account size (conversation count and approximate synced history), hardware,
build version, and storage backend. Measure launch-to-usable-list on three cold launches, and memory
after sync and after opening/closing several large conversations. Scroll and page long histories while
new messages arrive; record stalls, jumps, missing rows and CPU/memory growth. Repeat reconnect and
background notification checks. The synthetic 5,000-conversation delta test does not establish UI
scrolling or startup performance.

For each failure, record the first failing operation, exact steps, expected/actual behavior, backend,
runtime/build versions, and a log excerpt with account/message/token data removed. Mark it as an
upstream limitation, Monterey issue, or unresolved investigation only when the evidence supports that
classification. Keep full parity pending until the complete live matrix passes.
