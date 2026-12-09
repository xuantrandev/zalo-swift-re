# Monterey port status

## Target and scope

- Branch: `port/monterey`, created from `main` at `c81437e`.
- Target verified locally: mid-2015 Intel MacBook Pro (`MacBookPro11,4`), macOS 12.7.6, `x86_64`.
- Core messaging is implemented and undergoing live acceptance. **The milestone is not complete.** Milestones two, three and four have restored Monterey interfaces and remain under implementation/acceptance as detailed below. Milestone five now includes a complete test inventory, full supplemental XCTest execution and packaging validation; native Xcode verification, distribution signing and full live parity remain pending.

## Implemented core messaging

- Swift tools minimum 5.7; package and bundle minimum macOS 12; bundler explicitly builds Intel.
- `ObservableObject` / `@Published` runtime state, `@StateObject` app ownership, and `@EnvironmentObject` views. Incoming messages, conversation/unread changes, and sync progress publish updates.
- Monterey install/QR screens, resizable `HSplitView` conversation list/chat, text composer with failed-send draft recovery, older-history loading with keyed row geometry and `ScrollViewReader`, following new messages near the bottom, and phone-sync offer/progress/retry controls. Vietnamese labels remain.
- Swift 5.7 / Monterey runtime backports cover syntax, timers, reference lock storage, WebKit delegates, URL calls, and process inspection. Main-thread synchronous callback boundaries assert isolation. Existing runtime signatures, encryption, SQLite, storage paths, bundle identifier, and signing entitlements remain in use. Sign-out clears account-scoped chat/history/typing state.
- Upstream `App`, `Shell`, `Views`, `Theme.swift`, and `Models.swift` are preserved but excluded from the milestone-one package target; the active interface lives in `Sources/Olaz/Monterey`. The existing engine actions are compiled; milestone-two views now reconnect the actions described below.
- URLSession is the default Monterey transport. The Go 1.27 fingerprint helper is disabled in packaging; opt in with `OLAZ_BUILD_FINGERPRINT_HELPER=1` only after verifying a compatible helper. Authenticated realtime delivery remains under acceptance.

## Build and tests — 2026-12-09

Selected tools: `/Library/Developer/CommandLineTools`, SDK 13.1, Apple Swift 5.7.2, SwiftPM 5.7.1. Full Xcode 14.2 is absent, and `xcodebuild` cannot run. The CLT installation also lacks SwiftPM's `PackageDescription` module and XCTest.

For this session only, the manifest module was rebuilt from upstream SwiftPM `swift-5.7.2-RELEASE` sources into `/tmp/olaz-swiftpm-libs/ManifestAPI`, with a copy of the installed manifest dylib. No installed toolchain files were changed. The following build commands used `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs`:

| Check | Verified result |
| --- | --- |
| `swift build -j 4` | Passed on this Monterey Mac. |
| `swift test -j 4` | Blocked before compiling tests: `error: XCTest not available`. Native Xcode verification remains pending. |
| `./scripts/make-app.sh debug` | Passed; produced `build/Olaz.app`. |
| `file` / `otool -l` / Info.plist | `x86_64` executable, minimum macOS 12.0, SDK 13.1; bundle minimum 12.0. |
| `codesign --verify --deep --strict build/Olaz.app` | Passed. |
| Packaged resources | `HostScripts`, `JSModules`, and `Resources` included. `--engine-probe resources` passed with the original `.build/.../Olaz_Olaz.bundle` temporarily hidden and restored, proving bundled lookup works independently. |
| `open build/Olaz.app` | Packaged process launched on Monterey. Finder double-click remains a manual check. |

Ported relevant Swift Testing cases to XCTest in `Tests/MontereyTests`: crypto/bridge, QR, session cookies, SQLite, runtime installation/upgrades, message parsing/merges, observable updates, failed drafts, resource discovery, and scroll restoration.

Supplemental execution used matching upstream `swift-corelibs-xctest` built under `/tmp`, the compiled app objects, and a temporary `XCTMain` runner. Latest run with `OLAZ_ZALO_DMG=/tmp/olaz-ZaloSetup-universal-26.10.20.dmg` and `XCTestConfigurationFilePath=standalone`: **48 tests, 46 passed, 2 explicitly skipped, 0 failures**. Installation from the downloaded DMG passed, including checksum/signature/staging checks. The skipped scenarios require `/Applications/Zalo.app` and an opt-in current-release network check. This supplemental runner does **not** replace native `swift test` under Xcode 14.2.

## Chat actions, contacts, and navigation — 2026-12-09

Milestone two is in progress. The following workflows are implemented in the active `Sources/Olaz/Monterey` interface, with live acceptance still pending. Existing upstream views remain preserved in their excluded directories. Shared action dialogs were adapted to Swift 5.7, `ObservableObject` observation, Monterey materials, and standard buttons.

- Chat: replies and quote display, group mention suggestions with keyboard selection, reactions and reactor details, incoming typing and delivery/read state, forward picker, protected copy, recall, delete confirmation/undo, message pin bar/unpin, stars and a starred-message filter, poll cards/voting/creation, sticker browsing/search/send, contact profiles/cards, reminder creation/details/RSVP, and native group-invite previews. Action availability comes from the existing official adapters.
- Composer: restored the upstream `NSTextView` field. Return waits for marked Vietnamese IME composition; Shift/Option-Return inserts a newline. Mention tokens use UTF-16 offsets. Per-conversation drafts and failed-send recovery now retain mentions and reply targets when switching chats.
- Navigation: resizable sidebar/list/chat/inspector panes; conversation-name search, loaded-message search (`⌘F`, explicitly labeled as loaded history), quick switcher (`⌘K`) covering visible chats/friends/groups, list search focus (`⌥⌘F`), inspector (`⌥⌘I`), unread/Other/stranger folders, label filters/manager, conversation pin/unpin, archive, unread marks, mute durations, hide/unhide and PIN settings.
- Privacy: ordinary lists, contacts and quick-switch results use the engine's visible collections. Opening a notification/contact waits until hidden state is known. Hidden-folder results require the PIN, omit message previews and unlock only the selected conversation. Changing conversations drops the previous bypass; leaving the folder, explicitly locking, or returning after at least 60 seconds of inactivity relocks it. A generation guard prevents a late PIN lookup from restoring results after relock/logout or a newer search. Conversation-specific card dialogs clear when their chat closes; composer confirmations are scoped to the open conversation.
- Contacts: friend/group directories, incoming accept/decline, outgoing request cancellation, phone lookup and friend-request greeting, profile/message actions, and group creation with the official member/name limits, blocked-member handling, optional avatar, confirmation, pending/error states, and navigation to the resulting group. The inspector shows members through the existing official suggestion service. Group-invite actions use the existing preview/join flow. Other group administration is not implemented by the current upstream native client and has not been added here.
- Preferences: native Settings window for the existing notification controls and permission request/system-settings link, muted conversations, hidden-chat PIN settings, accent, chat text size, wallpaper and Dock icon. Appearance uses the upstream UserDefaults keys and bundled assets. Notification click-through consumes the existing engine navigation request.

Verified on this Mac with the same CLT/SDK and temporary manifest-library workaround described above:

| Check | Result |
| --- | --- |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift build -j 4` | Passed. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift test -j 4` | Still blocked: `error: XCTest not available`. Full Xcode 14.2 remains required. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs ./scripts/make-app.sh debug` | Passed; rebuilt `build/Olaz.app`. |
| Supplemental XCTest runner | 156 tests: 154 passed, 2 explicitly skipped, 0 failures. Includes the ported message-action adapters, conversation menus/PIN flows, group-create adapter/models/avatar processing, polls, reaction details, mention tokens, IME composition and deferred draft recovery, mailbox filtering, contacts updates and relock invalidation, plus the previous core tests. |
| Bundle validation | Intel `x86_64`; `codesign --verify --deep --strict build/Olaz.app` and packaged `--engine-probe resources` passed. |

The supplemental run used `python3 /tmp/run-core-tests.py`, followed by `OLAZ_ZALO_DMG=/tmp/olaz-ZaloSetup-universal-26.10.20.dmg XCTestConfigurationFilePath=standalone /tmp/olaz-xctest-build/OlazCoreTests`. The two skips still require an installed `/Applications/Zalo.app` and the opt-in latest-release network check. The temporary runner is supplemental and does not replace native `swift test`.

Pending: exercise every restored action in sending/receiving sessions, Vietnamese IME and failed-send behavior in the live app, notification permission/click-through, keyboard navigation, hidden-chat unlock/relock and preview suppression, friend/group updates from another session, live group creation, and preferences after relaunch. Message search currently covers loaded history; account-wide indexed message search remains unimplemented. Pinned conversations and starred messages provide the restored favorite/marking actions. Group administration beyond the upstream create/invite/member-profile flows remains an upstream limitation. Neither milestone one nor two is accepted from compilation or adapter tests alone. The running signed-in session was not stopped for an engine probe or replaced during this work.

## Files, media, and My Cloud — 2026-12-09

Milestone three is in progress. The Monterey interface now reconnects the existing composer, media resolver, downloader, shared-media service, and zCloud adapter. **Live acceptance remains pending.**

- Composer: photo/video and file pickers, file-URL drag and drop, selected-file previews/removal, per-conversation attachment drafts, submission state, and retained selections after a failed submission. Submissions with an uncertain/pending outcome are removed from the picks with the existing pending wording to avoid encouraging duplicate sends. Upload processing and completion continue in the official renderer after submission.
- Chat: real image/video thumbnails and photo captions, expired/unavailable/retry states, official resolver fallback even when a message has no direct URL, an independent media viewer with image zoom/pan and keyboard controls, and video playback, scrubbing, seeking, volume/mute and full screen. E2EE photos, video thumbnails, and video playback use the existing official decrypting download path.
- Files: cancellable downloads through the existing streaming/atomic loader, retry, named/quarantined preview copies, Quick Look, reveal in Finder, and Save panels. Photos and videos also have Save controls; image saving retains the existing conversion choices.
- Navigation/storage: Cloud của tôi opens the official self conversation with the same composer; the inspector opens Kho lưu trữ for images/videos, files and links. Shared-media pages use the upstream merging/paging model and explicitly filter loaded content. zCloud shows quota/key status, conversation/type/date/size filters, paging, loaded-name filtering, thumbnails, previews and saving through the existing official cloud paths.
- Monterey video compatibility: extension-less video caches and video data stored at thumbnail `.jpg` paths get correctly named local links/copies for AVFoundation, preserving the official cache. Native file drops are handled inside the AppKit text editor as well as on the surrounding composer, so they stage attachments without inserting a path into the message.
- Privacy: media viewers observe hidden-chat unlock changes and close on relock or logout. Account reset clears media resolver verdicts and staged preview copies. Late resolver, cloud-page and thumbnail results cannot restore data after invalidation/reset. Existing signed-runtime and cryptography checks remain in place.

Verified on this Mac with the selected CLT/SDK and temporary manifest-library workaround described above:

| Check | Result |
| --- | --- |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift build -j 4` | Passed. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift test -j 4` | Still blocked: `error: XCTest not available`. Full Xcode 14.2 remains required. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs ./scripts/make-app.sh debug` | Passed; rebuilt `build/Olaz.app`. |
| Supplemental XCTest runner | **285 tests: 283 passed, 2 explicitly skipped, 0 failures.** Includes JavaScriptCore shims, libsignal round trips/safety numbers/tamper rejection, media recovery and authenticated streaming decryption, shared-media adapters/paging/merges, viewer zoom/playback/seeking, composer adapters, attachment selection/editor drops, video cache aliases, cloud paging/retry, and account-reset invalidation. |
| Bundle validation | Intel `x86_64`, minimum macOS 12.0; `codesign --verify --deep --strict build/Olaz.app` and packaged `--engine-probe resources` passed. |

The supplemental run used `python3 /tmp/run-core-tests.py`, followed by `OLAZ_ZALO_DMG=/tmp/olaz-ZaloSetup-universal-26.10.20.dmg XCTestConfigurationFilePath=standalone /tmp/olaz-xctest-build/OlazCoreTests`. The two skips require `/Applications/Zalo.app` and the opt-in latest-release network check. The ported resolver cancellation/LIFO test now holds the active request behind a continuation and waits for queue state, rather than assuming requests enter/cancel within fixed sleeps. This runner remains supplemental and does not replace native `swift test` under Xcode 14.2.

Remaining implementation limitations: cancelling an upload after the official renderer accepted it and retrying a renderer-level failed upload need adapter support; the native controls currently cancel/remove picks before submission and retry known submission failures. Encrypted file attachments are explicitly unavailable in the native file card until an official file-decryption adapter path is implemented; encrypted photo/video handling is restored. A local `CGImageSourceCopyTypeIdentifiers()` probe advertises no JPEG XL decoder on this Mac (`[]` for JPEG XL identifiers); the existing `$zFeatures.libjxl` bridge also reports unavailable. JPEG XL-only previews and conversion need a compatible decoder; they have not been verified from real cloud media. zCloud delete/offload management is outside this browsing pass. No live sending/receiving, transfer cancellation, Finder opening, cloud paging, image zoom, video playback/seeking, or E2EE conversation acceptance has been marked passed from compilation or synthetic tests. The running signed-in session has not been stopped or replaced for testing.

## Calls and capture — 2026-12-09

Milestone four is in progress. The active Monterey interface now reconnects the existing signed call bridge and screenshot composer paths. **A successful live call is still required; this milestone is not complete.**

- Calls: restored voice/video header controls with official availability reasons, friend-profile call buttons, call-log rendering/call-back, the incoming-call banner and error notices, a control to reopen the helper window, and group-call participant selection/add-participant requests with the renderer's member limits and Vietnamese search. Accept/decline, mute, camera and hangup remain in the signed helper's own window.
- Cleanup: native helper failure/exit clears the incoming banner, picker, PID and active call state; an unexpected exit explains that the user can retry; normal restart/termination signals stay quiet. Logout resets call UI state and continues to stop the helper through the existing main-process reset.
- Capture: the composer + menu offers capture with Olaz visible or hidden, using the existing signed ZaloCap selection/annotation tool and official send/My Cloud/share paths. The Monterey screen-recording notice opens the existing privacy settings link. No screenshot is taken automatically.
- Capture safety: validate both the VNG-signed helper bundle and ZaloCap executable before launch. Logout shuts down the helper, cancels delayed requests and invalidates queued submissions. Replies from a stopped process and duplicate completed results are ignored; helper exit/write failure restores Olaz and reports failure. Locked-origin captures cannot be submitted or opened in the screenshot-share prompt.
- Tests: ported the upstream call crypto/framing, Unix-socket bridge, signature/orphan handling, availability and group-picker suites to XCTest. Added fake capture-helper process coverage for accept/ack, original conversation targeting, duplicates, cancellation, permission denial, missing clipboard, signature rejection, helper exit and logout before a delayed capture. Screen permission and clipboard access are injected in the capture tests; they do not change TCC state or record the screen. Microphone/camera behavior remains a live check.

Verified on this Mac with the same selected CLT/SDK and temporary manifest-library workaround described above:

| Check | Result |
| --- | --- |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift build -j 4` | Passed. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift test -j 4` | Still blocked: `error: XCTest not available`. Full Xcode 14.2 remains required. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs ./scripts/make-app.sh debug` | Passed; rebuilt `build/Olaz.app`. |
| Supplemental XCTest runner | **341 tests: 339 passed, 2 explicitly skipped, 0 failures.** Includes the installed VNG-signed call helper reaching `native-ready` through the real bridge and ZaloCap signature validation. |
| Bundle validation | Intel `x86_64`, minimum macOS 12.0; `codesign --verify --deep --strict build/Olaz.app` and packaged `--engine-probe resources` passed. Existing microphone/camera usage descriptions remain present. |

The supplemental run used `python3 /tmp/run-core-tests.py`, followed by `OLAZ_ZALO_DMG=/tmp/olaz-ZaloSetup-universal-26.10.20.dmg XCTestConfigurationFilePath=standalone /tmp/olaz-xctest-build/OlazCoreTests`. The two skips require `/Applications/Zalo.app` and the opt-in latest-release network check. This runner remains supplemental and does not replace native `swift test` under Xcode 14.2.

Remaining live acceptance: inbound/outbound voice and video, group calling/add participants, accept/decline, mute/camera, hangup/helper-failure recovery, granted/denied microphone and camera permissions, actual ZaloCap selection/cancel/send/My Cloud/share, and granted/denied screen-recording permission. The pinned helpers passed the earlier Monterey startup checks, so a substitute helper or system screenshot fallback has not been introduced. Preserve signature checks if a compatibility replacement becomes necessary. The running signed-in app session has not been stopped, replaced or used to place a live call during this work.

## Full parity and packaging — 2026-12-09

Milestone five is in progress. The implementation and verification below do **not** establish full feature parity; the live matrix in [monterey-acceptance.md](monterey-acceptance.md) remains pending.

- Audited all 30 upstream test files against the active XCTest target. Every one of the **454 upstream test entry points** has a counterpart, including the Monterey WebKit alternative to native SVG QR decoding. Added `scripts/check-test-parity.py` so missing counterparts fail the inventory check. The active target now contains **506 cases in 77 XCTest classes**, including port-specific coverage and a new 5,000-conversation delta test. Message-kind guards now fail on an unexpected case instead of silently returning; the installed-renderer patch test explicitly skips when its runtime is absent.
- Executed **every active XCTest case** through a temporary standalone runner, built against matching `swift-corelibs-xctest` `swift-5.7.2-RELEASE`. This supersedes the earlier partial supplemental counts. It includes interrupted runtime replacement at both rename boundaries, prepared-update recovery, preservation of session/data fixtures, existing IndexedDB backend selection, fresh SQLite selection, storage-switch flag reset/error handling, and actual SQLite history persistence after closing/reopening the host. These fixtures do not establish live IndexedDB readability or phone re-sync.
- Added `scripts/check-monterey.sh` as the required native verification command. It checks for Xcode 14.2 / Swift 5.7, runs the test inventory, build, full XCTest target, debug packaging and release packaging. It stops explicitly when full Xcode is unavailable.
- Packaging now copies/signs/probes a staging app before replacing `build/Olaz.app`, retains a recoverable previous bundle during promotion, and restores an interrupted promotion before the next build. A failed build/sign/resource validation leaves the previous app available. The bundle ID, minimum OS, official runtime download path and existing JIT/camera/microphone entitlements remain in use.
- Added `scripts/verify-app.py`: checks Intel-only architecture and deployment target for the app and optional native helper/libraries, portable dylib dependencies, bundle metadata, all 20 host scripts and essential resources, strict signature verification and all three existing entitlements. Its resource-only engine probe checks that resolved paths are inside the app, so a development `.build` fallback cannot pass packaging validation. `--distribution` additionally requires Developer ID, hardened runtime and a timestamp; `scripts/release.sh` runs it before notarization. Temporary DMG staging is cleaned on failure.
- Added [monterey-acceptance.md](monterey-acceptance.md) with native commands and concrete fresh-install, interrupted-download/update, relaunch/upgrade, IndexedDB/SQLite/re-sync, live feature and large-account performance scenarios. Live results and first-failure reproduction records must still be supplied before acceptance.

Verified on this Mac: macOS 12.7.6, `MacBookPro11,4`, selected `/Library/Developer/CommandLineTools`, SDK 13.1, Swift 5.7.2, SwiftPM 5.7.1. As before, the incomplete CLT manifest module was rebuilt into `/tmp/olaz-swiftpm-libs` from SwiftPM `swift-5.7.2-RELEASE`, without modifying installed toolchain files.

| Check | Result |
| --- | --- |
| `python3 scripts/check-test-parity.py` | Passed: 454 upstream entries covered, 506 active XCTest cases. A synthetic missing-counterpart fixture correctly fails. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift build -j 4` | Passed. Plain `swift build` remains blocked by CLT's missing `PackageDescription` module. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift test -j 4` | Blocked: `error: XCTest not available`. |
| `./scripts/check-monterey.sh` | Correctly stops: full Xcode 14.2 is absent. |
| Full supplemental XCTest runner | **506 executed, 501 passed, 5 explicitly skipped, 0 failures**, in 134.15 seconds. |
| Pinned runtime network installation | Passed in the full suite: download, pinned SHA-256, DMG mount, VNG signature, staging, renderer readability, signed helper and cleanup. Installation targets a temporary profile. |
| Optional latest-installer redirect test | Passed with `OLAZ_NETWORK_TESTS=1`; no runtime pin changed. |
| Large-account adapter fixture | Passed with 5,000 conversations: initial publication, ten quiet ticks without remapping/posting, then a single unread delta without reformatting previews. This is not a UI performance measurement. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs ./scripts/make-app.sh debug` | Passed with staged signature/resource validation. |
| `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs ./scripts/make-app.sh release` | Passed in 315.17 seconds; `build/Olaz.app` is the optimized, ad-hoc signed Intel release bundle. Strict signature, deployment, entitlement and packaged-resource checks passed. |
| Packaging recovery and failed validation | Renamed the existing bundle to `.previous` to simulate interruption, then deliberately packaged with invalid version metadata. The script restored the previous app before building, rejected the staged replacement and retained the original executable SHA-256. |
| Bundle rejection scenarios | Correctly rejected a higher bundle minimum OS, a native helper requiring macOS 13, an arm64-only helper, missing host script, tampered signed asset, missing camera/microphone entitlements and an ad-hoc signature requested as a distribution build. |
| Local release ZIP round trip | `build/Olaz-Monterey-x86_64-local.zip` created with `ditto`; extracted into a separate temporary directory and passed bundle validation, including resource paths inside the extracted app. SHA-256 is in the adjacent `.sha256` file. This is an ad-hoc local artifact, not a notarized distribution. |
| `./scripts/release.sh` | Blocked at signing preflight: no `Developer ID Application` identity in the keychain (`security find-identity` reports zero valid identities). No notarization submission was made. |

The full supplemental run used `python3 /tmp/run-olaz-full-tests.py`, then `XCTestConfigurationFilePath=standalone OLAZ_ZALO_DMG=pinned OLAZ_NETWORK_TESTS=1 /tmp/olaz-xctest-build/OlazFullTests`. Runner, inventory and output are retained in `build/verification/`. The five skips are the four fingerprint-helper transport cases (compatible helper not built) and the separate signature check for `/Applications/Zalo.app` (not installed). The pinned runtime's real call-helper handshake and ZaloCap signature tests passed. This runner remains supplemental and does not replace native `swift test` under Xcode 14.2.

Remaining acceptance: native Xcode build/test; Developer ID/notarized distribution; Finder first launch and interrupted first download; live upgrades with existing account history/session; real IndexedDB and SQLite phone-sync/re-sync; release startup/scrolling with a large account, realtime reconnect and background notifications; and all unaccepted live scenarios from milestones one through four. Existing implementation limitations remain as documented above: account-wide message search, renderer-level upload cancellation/retry, encrypted-file attachments and JPEG XL decoding. Broader group administration remains an upstream limitation. No live account messages, calls or screen captures were initiated by the automated checks.

## Runtime checks and resolved compatibility failures

- Clean first launch downloaded and installed VNG-signed runtime **26.10.20**. A separate download matched the pinned SHA-256 `a45d30b7f7b060f76b87722ef419b8f41d23a2913cdef084dcb0955dde8d85a0`.
- First `--engine-probe login 25` reached `login.html` but stopped before QR: `Can't find variable: $zwindow`. Monterey Foundation resolved the flat SwiftPM bundle's `resourceURL` into its asset `Resources/` directory, leaving sibling scripts undiscovered. Resource lookup now searches both layouts; regression tests pass.
- Re-probe `build/Olaz.app/Contents/MacOS/Olaz --engine-probe login 30`: **passed QR startup**. Bridge/local/network markers were present; React drew the login root; `getServerInfo` and `reqqr` returned HTTP 200; the official adapter posted a PNG QR through URLSession. HTTP 408 on an unscanned QR long-poll is expected.
- Supplemental QR testing found that Monterey `NSImage` cannot decode trusted-device SVG QR. Added a local nonpersistent WebKit fallback with content JavaScript disabled; PNG stays on the native image path. SVG decode/fallback-selection tests pass; a live second-QR scan remains pending.
- User scanned and confirmed login: engine reported `loginSucceeded`, loaded `index.html` and the shared worker, received user/conversation/contact snapshots, and opened the realtime WebSocket with incoming frames. This verifies login and connection establishment; message delivery and sync completion are not yet accepted.
- Startup renderer logs include IndexedDB open errors, three early `SecureLocalStorage instance hasn't been initialized yet!` errors, `ENOTSUP`, and one `Object.entries` null/undefined rejection. The main client continued publishing state. Effects on messaging, phone sync, and persisted history are under investigation through live checks; do not mark these scenarios passed from connection establishment alone.

## Saved multiple accounts — 2026-12-09

- Added sequential saved-account support in the Monterey app. Users can add an account, switch accounts from the **Tài khoản** command menu or Settings ▸ Dữ liệu, and remove an inactive saved account after confirmation.
- The existing installation remains the `legacy` account and continues using its existing data directory and WebKit origin. New accounts get separate Application Support data roots, a stable account-specific `zalo-app://` origin (which partitions WebKit IndexedDB/local storage on Monterey), and per-account Zalo cookie snapshots. The selected account is restored at launch; account removal deletes its native files and matching WebKit origin data.
- Account switching saves the current cookies, closes the current renderer/worker and account-scoped UI state, then boots the selected account’s renderer in the same window. App-wide appearance preferences remain shared.
- Verified `SWIFTPM_CUSTOM_LIBS_DIR=/tmp/olaz-swiftpm-libs swift build -j 4` passed and `./scripts/make-app.sh debug` produced and validated an Intel macOS 12 bundle. Native `swift test -j 4` remains blocked because this Command Line Tools installation has no XCTest. The retained supplemental XCTest runner compiled and ran **511 tests: 504 passed, 7 skipped, 0 failures**; after final registry-ID validation, all five account-store tests passed again.
- Live acceptance remains pending: add a second QR account, switch in both directions, confirm chat/history separation and session restore after relaunch, and remove an account. The supplemental runner does not verify WebKit origin partitioning or live login behavior.

## Signed helper checks

- `ZaloCall` and `ZaloCap` contain Intel and arm64 slices; their Intel minimum OS is 10.13.
- Inspected 45 bundled Mach-O libraries/framework binaries: Intel deployment minimums were 10.13 or 10.15.
- Started each helper using its existing argument convention for three seconds, then terminated only those spawned processes. `ZaloCall` stayed alive and connected to both temporary Unix socket listeners. `ZaloCap` stayed alive and printed `SUCCESS_INIT`.
- The milestone-four supplemental `SignedCallHelperTests.testPinnedHelperReachesNativeReadyThroughBridge` passed with the installed pinned helper: full VNG signature validation, helper spawn, and the real encrypted `native-ready` handshake through `CallBridge`. The bridge was shut down afterward, terminating only its own spawned helper. No account init or call request was supplied. ZaloCap's bundle and separate executable signature checks also passed.
- No live call or screen capture was initiated. Voice/video/group calls, device permissions, actual capture/cancel/send, and milestone-four live acceptance remain pending.

## Remaining acceptance and blockers

- Required toolchain: install/select full Xcode 14.2, then run `swift build`, `swift test`, and `./scripts/make-app.sh debug` natively from the repository root.
- Live checks pending with the signed-in account: visible conversation list/unread refresh, text delivery both directions, history pagination without a scroll jump, reconnect without duplicates, phone-sync completion, imported history after relaunch, and session restore.
- An authenticated `--engine-probe main` pass is pending until the active app session can be stopped for the probe without interfering with the user's test.
- Runtime install passed; QR login and main startup passed. Do not declare core messaging complete before realtime delivery and phone sync pass on this Mac.
- Milestone-two chat actions, contacts/group creation and navigation/preferences are implemented above and await live acceptance; account-wide message search remains unimplemented and broader group administration remains an upstream limitation. Milestone-three transfers/media/E2EE UI is implemented in part above and awaits the remaining adapter work and live acceptance. Calls/capture has the restored Monterey interface described above and still requires live acceptance. Milestone five has full supplemental test execution and packaging validation above; native Xcode, distribution signing, large-account UI performance and the complete live matrix remain pending.
