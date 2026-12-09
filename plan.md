# Port Olaz to macOS Monterey

## Goal

Build and run Olaz locally on the mid-2015 Intel MacBook Pro running macOS 12.7.6 with functional parity for the features implemented on `main`, including the group creation flow that still needs live verification. Core messaging is the first milestone. Monterey materials and controls can replace Liquid Glass while preserving the corresponding actions and workflows. [Features and current upstream status](README.md)

## Build and runtime

1. Create `port/monterey` from `main`. Use Xcode 14.2 and Swift 5.7 on the target Mac. Set the Swift package and app bundle minimum to macOS 12 and build for `x86_64`. Preserve the bundle identifier, resource layout, and signing entitlements. [Xcode 14.2 requirements](https://developer.apple.com/documentation/xcode-release-notes/xcode-14_2-release-notes)
2. Backport newer Swift syntax and unavailable SDK calls while preserving actor isolation and synchronization. Retain the signed Zalo runtime installer, `WKWebView` host, bridge, and storage paths.
3. As soon as the engine builds, use the existing engine probe on this Mac to verify that the pinned renderer reaches the QR screen and loads the main page after login. Use probe results to identify missing WebKit capabilities and add compatibility code where core messaging depends on them. During the same pass, inspect the signed `ZaloCall` and `ZaloCap` executables and their bundled libraries for an Intel slice and a Monterey-compatible deployment target, then smoke-test both helpers on the target Mac. Record any dependency failure early.
4. Start with the existing `URLSession` fallback. If it fails QR login or realtime delivery, backport the fingerprint helper and its dependencies to Go 1.26, build it for Intel, and verify it with the existing transport tests. The current helper requires Go 1.27, which requires macOS 13. If both transports fail on Monterey, record the failing operation before expanding UI work. [Go platform requirements](https://go.dev/wiki/MinimumRequirements)

## Monterey interface

- Replace Observation with `ObservableObject` and `@Published`. Own shared models with `@StateObject`, inject them with `@EnvironmentObject`, and observe child models where views depend on them. Verify that incoming messages, unread counts, and sync progress refresh.
- Start with a resizable two-pane conversation list and chat view using `HSplitView`. Replace Liquid Glass with Monterey materials and standard controls. Keep Vietnamese labels. Add the sidebar and inspector as resizable panes as their workflows are restored, including keyboard navigation and window sizing.
- Use `ScrollViewReader` and keyed row geometry for chat scrolling. Keep the visible message in place when older history loads and follow incoming messages when the user is already near the bottom.

## Milestones and acceptance checks

### 1. Core messaging

- Run `swift build`, `swift test`, and `./scripts/make-app.sh debug` on the target Mac. Port relevant Swift Testing cases to XCTest for QR state, session storage, bridge and SQLite behavior, message updates, and scroll restoration. Verify that the packaged app is Intel-native, includes the SwiftPM resources, and launches from Finder on Monterey.
- On a clean local profile, verify runtime installation, QR scan and phone confirmation, and session restore after quitting and reopening.
- With a test account and a second participant, verify text delivery in both directions, history pagination without a scroll jump, and reconnect without duplicated messages. Run phone sync and confirm that imported history is still readable after relaunch.
- Require live login, realtime delivery, and phone sync on the target Mac before marking core messaging complete.

### 2. Chat actions, contacts, and navigation

- Reconnect the existing engine actions to Monterey views for replies and quotes, mentions, reactions and reaction details, typing and read state, forward, copy, recall, delete with undo, pin bar, stars, polls, stickers, contact cards, and reminders. Verify the result in both the sending and receiving sessions where applicable. Include Vietnamese IME composition and failed-send draft recovery.
- Restore conversation and message search, the quick switcher, labels, favorites, mute settings, hidden chats, and the stranger folder. Verify keyboard navigation, PIN unlock and relock, and that locked chat content stays out of previews and notifications.
- Restore contacts, incoming and outgoing friend requests, and group creation and management supported by the current client. Confirm state updates from another session and verify group creation against a live test account.
- Restore the sidebar, chat inspector, native notification settings and click-through, and appearance preferences. Verify that notification clicks reopen the expected conversation and that preferences survive relaunch.

### 3. Files, media, and My Cloud

- Restore photo, video, and file uploads, downloads, drag and drop, previews, and retry behavior through the existing composer and download paths. Verify upload and download results with another account, open downloaded files in Finder, and exercise cancellation and retry on a failed transfer.
- Restore My Cloud and the shared-media browser for images, videos, links, and files. Verify paging, previewing, downloading, and search or filtering where supported. Check image zoom and video playback and seeking in the Monterey media viewer.
- Verify E2EE text and media in an encrypted test conversation, including encrypted video playback and seeking. Run the existing JavaScriptCore, libsignal, and media recovery tests. Keep the existing encryption and signed-runtime checks in place for compatibility work.

### 4. Calls and capture

- Validate the signed `ZaloCall` helper through the existing call bridge. Test inbound and outbound voice and video, group calls, accept and decline, mute and camera controls, and cleanup after hangup or helper failure. Test microphone and camera permissions when granted and denied.
- Validate `ZaloCap` through the composer. Test capture, cancellation, and sending the resulting image. If the signed helper cannot run on Monterey, use the system screenshot tool through the existing attachment flow and verify equivalent capture, cancel, and send behavior.
- If the pinned call helper cannot run, verify whether a VNG-signed Monterey-compatible helper works with the pinned renderer and its existing call transport. Require a successful live call before marking this milestone complete. Record an incompatible helper as a parity blocker and preserve signature validation.

### 5. Full parity and packaging

- Port the remaining upstream Swift Testing suites to XCTest and run the full compatible suite locally. Verify fresh install, first-launch runtime download, interrupted update recovery, relaunch, and upgrades with existing session and data. Exercise both the existing IndexedDB path and fresh SQLite storage, including the existing re-sync flow when switching storage.
- Validate a release-configuration Intel bundle with the existing signing path and run the feature checks on macOS 12.7.6. Test startup and chat scrolling with a large account and exercise realtime reconnect and background notifications.
- Track each milestone in [current-state.md](current-state.md). Require passing live checks for the full feature set before declaring Monterey parity. Record any upstream limitation or OS-specific blocker with the first failing operation and its reproduction steps.
