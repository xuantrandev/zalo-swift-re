import XCTest
import Foundation
@testable import Olaz

@MainActor final class ConversationActionTests: XCTestCase {
    private func state(_ flags: [String: ConversationActionFlags] = [:], left: [String: ConversationLeaveType] = [:],
                       hidden: Bool = true, markUnread: Bool = true) -> ConversationActionsState {
        var s = ConversationActionsState()
        s.loaded = true
        s.hiddenKnown = true
        s.flags = flags
        s.left = left
        s.hiddenEnabled = hidden
        s.markUnreadEnabled = markUnread
        return s
    }

    private func plan(_ id: String = "c1", _ preset: ConversationMenuPreset = .thread, state s: ConversationActionsState,
                      unread: Int = 0, muted: Bool = false) -> ConversationMenuPlan {
        ConversationMenuPlan.make(id: id, preset: preset, state: s, unread: unread, muted: muted)
    }

    // MARK: snapshot parsing

    func testParsesSnapshot() {
        var s = ConversationActionsState()
        s.apply(json: [
            "flags": ["a": 1 | 2, "b": 8 | 16, "c": 0],
            "left": ["g9": "disband"],
            "hidden": ["enabled": true, "hasPin": true, "ids": ["h1"]],
            "markUnread": true,
        ])
        XCTAssertTrue(s.loaded && s.hiddenKnown)
        XCTAssertTrue(s.flags(for: "a") == [.pinned, .archived])
        XCTAssertTrue(s.flags(for: "b") == [.cannotPin, .cannotArchive])
        XCTAssertTrue(s.flags(for: "c").isEmpty && s.flags(for: "zzz").isEmpty)
        XCTAssertTrue(s.left["g9"] == .disband)
        XCTAssertTrue(s.hiddenEnabled && s.hasHiddenPIN && s.markUnreadEnabled)
        XCTAssertTrue(s.isHidden("h1") && s.isPinned("a"))
    }

    // MARK: hidden state published before the rest (item: fail closed)

    func testHiddenPartArrivesBeforeTheFullSnapshot() {
        var s = ConversationActionsState()
        XCTAssertTrue(!s.hiddenKnown && !s.loaded)
        // Nothing is known: not even a "hidden" id.
        XCTAssertTrue(!s.isHidden("h1"))
        s.apply(json: ["hidden": ["enabled": true, "hasPin": false, "ids": ["h1", "g2"]]])
        XCTAssertTrue(s.hiddenKnown && !s.loaded)
        XCTAssertTrue(s.isHidden("h1") && s.isHidden("g2") && !s.isHidden("c1"))
        // The full snapshot later keeps what the early part said.
        s.apply(json: ["flags": ["c1": 8], "left": [String: Any](), "hidden": ["enabled": true, "hasPin": true, "ids": ["h1"]]])
        XCTAssertTrue(s.loaded && s.hasHiddenPIN && !s.isHidden("g2"))
    }

    func testHiddenFlagAloneHidesAConversation() {
        var s = ConversationActionsState()
        s.apply(json: ["flags": ["x": 4], "hidden": ["enabled": true, "hasPin": true, "ids": [String]()]])
        XCTAssertTrue(s.isHidden("x"))
    }

    // MARK: menu plan (official `ae.render`)

    func testPlainConversationOffersEverythingInOrder() {
        let p = plan(state: state())
        XCTAssertTrue(p.pin == .pin && p.archive == .moveToOther && p.read == .markUnread && p.mute == .mute && p.hide == .hide)
        XCTAssertTrue(p.canDelete && p.showsLabel)
    }

    func testPinStates() {
        XCTAssertTrue(plan(state: state(["c1": .pinned])).pin == .unpin)
        // Unpin stays offered when "cannot pin" is set (e.g. its last message is gone).
        XCTAssertTrue(plan(state: state(["c1": [.pinned, .cannotPin]])).pin == .unpin)
        XCTAssertTrue(plan(state: state(["c1": .cannotPin])).pin == nil)
        // "Khác" while pinning there is off: neither item.
        XCTAssertTrue(plan(state: state(["c1": [.archived, .noPinMenu, .pinned]])).pin == nil)
    }

    func testArchiveItem() {
        XCTAssertTrue(plan(state: state(["c1": .archived])).archive == .moveToFocus)
        XCTAssertTrue(plan(state: state(["c1": .cannotArchive])).archive == nil)
    }

    func testReadItem() {
        let s = state()
        XCTAssertTrue(plan(state: s, unread: 3).read == .markRead)
        XCTAssertTrue(plan(state: state(["c1": .unreadMark])).read == .markRead)
        XCTAssertTrue(plan(state: s).read == .markUnread)
        XCTAssertTrue(plan(state: state(markUnread: false)).read == nil)
        // Not for hidden chats and not for My Cloud.
        XCTAssertTrue(plan(state: state(["c1": .hidden]), unread: 2).read == nil)
        XCTAssertTrue(plan("me", state: state(["me": .cannotDelete]), unread: 2).read == nil)
    }

    func testMuteItem() {
        XCTAssertTrue(plan(state: state(["c1": .cannotMute])).mute == nil)
        // A muted conversation can always be un-muted.
        XCTAssertTrue(plan(state: state(["c1": .cannotMute]), muted: true).mute == .unmute)
        XCTAssertTrue(plan(state: state(), muted: true).mute == .unmute)
    }

    func testHideItem() {
        XCTAssertTrue(plan(state: state(["c1": .cannotHide])).hide == nil)
        XCTAssertTrue(plan(state: state(["c1": .hidden])).hide == .unhide)
        // Official: an OA / My Cloud gets no hide item, a hidden one still gets unhide.
        XCTAssertTrue(plan(state: state(["c1": [.hidden, .cannotHide]])).hide == .unhide)
        XCTAssertTrue(plan(state: state(hidden: false)).hide == nil)
    }

    func testMyCloudCannotBeDeleted() {
        let p = plan("me", state: state(["me": [.cannotDelete, .cannotMute, .cannotHide]]))
        XCTAssertTrue(!p.canDelete && p.mute == nil && p.hide == nil)
    }

    func testLeftGroupOffersOnlyDelete() {
        let s = state(["g1": []], left: ["g1": .kick])
        let thread = plan("g1", state: s)
        XCTAssertTrue(thread.canDelete && thread.pin == nil && thread.archive == nil && thread.mute == nil && thread.hide == nil && !thread.showsLabel)
        XCTAssertTrue(plan("g1", .chatBox, state: s).isEmpty)
    }

    func testChatBoxPresetHasNoArchiveReadOrDelete() {
        let p = plan("c1", .chatBox, state: state(), unread: 4)
        XCTAssertTrue(p.archive == nil && p.read == nil && !p.canDelete)
        XCTAssertTrue(p.pin == .pin && p.mute == .mute && p.hide == .hide && p.showsLabel)
    }

    // MARK: hidden-chat lock (the bypass belongs to the one conversation opened with the PIN)

    func testUnlockIsScopedToOneConversation() {
        let engine = ZaloEngine()
        engine.conversationActions.apply(json: ["hidden": ["enabled": true, "hasPin": true, "ids": ["h1", "h2"]]])
        XCTAssertTrue(engine.isConversationLocked("h1") && engine.isConversationLocked("h2") && !engine.isConversationLocked("c1"))
        // A PIN search lists the hidden chats but opens none of them.
        engine.conversationUI.setPinSearch(["h1", "h2"])
        XCTAssertTrue(engine.isConversationLocked("h1") && engine.isConversationLocked("h2"))
        // Opening one result unlocks that one only.
        XCTAssertTrue(engine.unlockFromPINSearch("h1"))
        XCTAssertTrue(!engine.isConversationLocked("h1") && engine.isConversationLocked("h2"))
        // A conversation that was not in the search results can't be unlocked this way.
        XCTAssertTrue(!engine.unlockFromPINSearch("h3"))
        // Moving on to another conversation drops it.
        engine.conversationUI.dropUnlock()
        XCTAssertTrue(engine.isConversationLocked("h1"))
    }

    func testNewUnlockReplacesTheOldOne() {
        let engine = ZaloEngine()
        engine.conversationActions.apply(json: ["hidden": ["enabled": true, "hasPin": true, "ids": ["h1", "h2"]]])
        engine.unlockHiddenConversation("h1")
        engine.unlockHiddenConversation("h2")
        XCTAssertTrue(engine.isConversationLocked("h1") && !engine.isConversationLocked("h2"))
    }

    func testRelockClearsUnlockAndSearch() {
        let engine = ZaloEngine()
        engine.conversationActions.apply(json: ["hidden": ["enabled": true, "hasPin": true, "ids": ["h1"]]])
        engine.conversationUI.setPinSearch(["h1"])
        _ = engine.unlockFromPINSearch("h1")
        engine.conversationUI.relock()
        XCTAssertTrue(engine.isConversationLocked("h1") && engine.conversationUI.pinSearchIds.isEmpty)
    }

    func testHidingRemovesTheUnlock() {
        let ui = ConversationActionUI()
        ui.unlock("c1")
        ui.remove(["c1"])
        XCTAssertTrue(!ui.isUnlocked("c1") && ui.removal?.ids == ["c1"])
    }

    func testLogoutResetsEverything() {
        let engine = ZaloEngine()
        engine.conversationActions.apply(json: ["flags": ["a": 1], "hidden": ["enabled": true, "hasPin": true, "ids": ["h1"]]])
        engine.conversationPrompt = .hide(id: "a")
        engine.unlockHiddenConversation("h1")
        engine.conversationUI.show(.success, "x")
        engine.conversationUI.remove(["h1"])
        engine.resetConversationActions()
        XCTAssertTrue(engine.conversationActions == ConversationActionsState())
        XCTAssertTrue(engine.conversationPrompt == nil)
        XCTAssertTrue(engine.conversationUI.unlockedId == nil && engine.conversationUI.toast == nil && engine.conversationUI.removal == nil)
    }

    func testResettingThePINRemovesEveryFormerlyHiddenChat() {
        let ui = ConversationActionUI()
        ui.unlock("h1")
        // What `resetHiddenChatPIN` does after the page confirmed: remove all former hidden ids, relock.
        ui.remove(["h1", "h2", "g3"])
        ui.relock()
        XCTAssertTrue(ui.removal?.ids == ["h1", "h2", "g3"] && ui.unlockedId == nil)
    }

    func testLateOutcomeIsReportedOnce() {
        let engine = ZaloEngine()
        let late: [String: Any] = ["seq": 1, "ok": true, "text": "Đã chuyển sang mục Khác", "neutral": true, "removedId": ""]
        engine.handleConversationActions(state: ["convActions": ["hidden": ["enabled": false, "hasPin": false, "ids": [String]()], "late": late]])
        XCTAssertTrue(engine.conversationUI.toast?.kind == .neutral && engine.conversationActions.lateSeq == 1)
        let seq = engine.conversationUI.toast?.seq
        engine.handleConversationActions(state: ["convActions": ["late": late]])
        XCTAssertTrue(engine.conversationUI.toast?.seq == seq)
        let deleted: [String: Any] = ["seq": 2, "ok": true, "text": "", "removedId": "c9"]
        engine.handleConversationActions(state: ["convActions": ["late": deleted]])
        XCTAssertTrue(engine.conversationUI.removal?.ids == ["c9"])
    }

    func testContactsAndMutesHideHiddenChats() {
        let engine = ZaloEngine()
        XCTAssertTrue(engine.visibleFriends.isEmpty)   // unknown hidden state: nothing leaks
        engine.conversationActions.apply(json: ["hidden": ["enabled": true, "hasPin": true, "ids": ["h1"]]])
        XCTAssertTrue(engine.visibleFriends.isEmpty && engine.visibleGroups.isEmpty)
    }

    // MARK: results

    func testActionResultParsing() {
        let ok = ConversationActionResult(json: ["ok": true, "text": "Ghim hội thoại thành công"])
        XCTAssertTrue(ok.ok && ok.text == "Ghim hội thoại thành công" && !ok.full)
        let full = ConversationActionResult(json: ["ok": false, "full": true, "text": ""])
        XCTAssertTrue(!full.ok && full.full)
        let bad = ConversationActionResult(json: ["ok": false, "badPin": true, "text": "x"])
        XCTAssertTrue(bad.badPIN)
        let stale = ConversationActionResult(json: ["ok": false, "pinExists": true, "text": ""])
        XCTAssertTrue(stale.pinExists && !stale.ok)
        XCTAssertTrue(ConversationActionResult(json: ["ok": true, "neutral": true, "text": "x"]).neutral)
        XCTAssertTrue(!ConversationActionResult(json: nil).ok)
        XCTAssertTrue(!ConversationActionResult(json: ["text": "no ok field"]).ok)
    }

    func testPinBoardParsing() {
        let board = PinBoard(json: ["tab": 0, "limit": 5, "total": 5, "need": 1, "items": ["a", "b", "c", "d", "e"]])
        XCTAssertTrue(board != nil)
        XCTAssertTrue(board?.items.count == 5)
        // Confirm needs at least one removal (official `isChanged`).
        XCTAssertTrue(board?.freesSlot(removing: 0) == false)
        XCTAssertTrue(board?.freesSlot(removing: 1) == true)
        XCTAssertTrue(PinBoard(json: ["limit": 0]) == nil && PinBoard(json: nil) == nil)
    }

    // MARK: mute status line

    func testMuteStatusText() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let now = Date(timeIntervalSince1970: 1_792_000_000)
        let soon = MuteInfo(startTime: now.timeIntervalSince1970, duration: 1800)
        XCTAssertTrue(soon.statusText(now: now, calendar: cal).hasPrefix("Đang tắt đến "))
        XCTAssertTrue(!soon.statusText(now: now, calendar: cal).contains("Cho đến"))
        XCTAssertTrue(MuteInfo(startTime: 0, duration: -1).statusText(now: now, calendar: cal) == "Đang tắt cho đến khi được mở lại")
        XCTAssertTrue(MuteDuration.until8AM.title == "Cho đến 8:00 AM")
    }

    // MARK: hidden-chat flow (official SCREEN_POPUP_HIDDEN_CHAT)

    func testHideWithoutPINStartsWithIntroduction() {
        var flow = HiddenChatFlow(kind: .hide("c1"), hasPIN: false)
        XCTAssertTrue(flow.screen == .introduce && flow.title == "Ẩn trò chuyện")
        flow.startSettingPIN()
        XCTAssertTrue(flow.screen == .createPIN && flow.takesPIN)
        XCTAssertTrue(flow.submit(pin: "1234") == .none)
        XCTAssertTrue(flow.screen == .confirmPIN)
        // Mismatch stays on the confirmation with the official error.
        XCTAssertTrue(flow.submit(pin: "4321") == .none)
        XCTAssertTrue(flow.screen == .confirmPIN && flow.error == "Mã PIN không đúng. Vui lòng thử lại.")
        XCTAssertTrue(flow.submit(pin: "1234") == .hideWithNewPIN(pin: "1234"))
        XCTAssertTrue(flow.succeeded() && flow.screen == .hideSuccess)
    }

    func testHideWithPINAsksForIt() {
        var flow = HiddenChatFlow(kind: .hide("c1"), hasPIN: true)
        XCTAssertTrue(flow.screen == .enterPIN && flow.title == "Nhập mã PIN để ẩn trò chuyện")
        XCTAssertTrue(flow.submit(pin: "0000") == .hide(pin: "0000"))
        flow.fail(HiddenChatFlow.wrongPIN)
        XCTAssertTrue(flow.error == HiddenChatFlow.wrongPIN)
    }

    func testStalePINNeverOverwritesTheExistingOne() {
        // Hide flow built while the app believed there was no PIN, but the page says one exists: ask for it.
        var flow = HiddenChatFlow(kind: .hide("c1"), hasPIN: false)
        flow.startSettingPIN()
        _ = flow.submit(pin: "1234")
        XCTAssertTrue(flow.submit(pin: "1234") == .hideWithNewPIN(pin: "1234"))
        flow.pinAlreadyExists()
        XCTAssertTrue(flow.screen == .enterPIN && flow.error == nil)
        // From Settings there is no hide: it says to use "Đổi mã PIN".
        var settings = HiddenChatFlow(kind: .setPIN, hasPIN: false)
        _ = settings.submit(pin: "1234")
        _ = settings.submit(pin: "1234")
        settings.pinAlreadyExists()
        XCTAssertTrue(settings.error == HiddenChatFlow.pinAlreadySet)
    }

    func testUnhideRespectsBypass() {
        XCTAssertTrue(HiddenChatFlow(kind: .unhide("c1", requiresPIN: true), hasPIN: true).screen == .enterPIN)
        XCTAssertTrue(HiddenChatFlow(kind: .unhide("c1", requiresPIN: false), hasPIN: true).screen == .unhideConfirm)
        var flow = HiddenChatFlow(kind: .unhide("c1", requiresPIN: true), hasPIN: true)
        XCTAssertTrue(flow.submit(pin: "1111") == .unhide(pin: "1111"))
    }

    func testOpeningAHiddenChatVerifiesThePIN() {
        var flow = HiddenChatFlow(kind: .open("c1"), hasPIN: true)
        XCTAssertTrue(flow.title == "Nhập mã PIN để mở trò chuyện")
        XCTAssertTrue(flow.submit(pin: "2222") == .verifyToOpen(pin: "2222"))
    }

    func testChangePINFlow() {
        var flow = HiddenChatFlow(kind: .changePIN, hasPIN: true)
        XCTAssertTrue(flow.screen == .oldPIN)
        XCTAssertTrue(flow.submit(pin: "1234") == .verifyOld(pin: "1234"))
        flow.oldPINVerified()
        XCTAssertTrue(flow.screen == .newPIN)
        XCTAssertTrue(flow.submit(pin: "5678") == .none && flow.screen == .repeatPIN)
        XCTAssertTrue(flow.submit(pin: "0000") == .none && flow.error != nil)
        flow.back()
        XCTAssertTrue(flow.screen == .newPIN && flow.error == nil)
        _ = flow.submit(pin: "5678")
        XCTAssertTrue(flow.submit(pin: "5678") == .setPIN(pin: "5678", changed: true))
        XCTAssertTrue(flow.succeeded() && flow.screen == .changeSuccess)
    }

    func testSettingFirstPINFromSettings() {
        var flow = HiddenChatFlow(kind: .setPIN, hasPIN: false)
        XCTAssertTrue(flow.screen == .createPIN)
        _ = flow.submit(pin: "9999")
        XCTAssertTrue(flow.submit(pin: "9999") == .setPIN(pin: "9999", changed: false))
        XCTAssertTrue(flow.succeeded() && flow.screen == .setPINSuccess)
        XCTAssertTrue(HiddenChatFlow(kind: .resetPIN, hasPIN: true).screen == .resetConfirm)
    }
}

// MARK: - Hidden-state gating in the real adapter (JavaScriptCore, fake official modules)

import JavaScriptCore

final class ConversationActionsAdapterTests: XCTestCase {
    /// Fake page: only the hidden-chat manager and the config exist, so the adapter can only post the early `{hidden}` shape.
    private func harness(store: Bool, cfg: String, stored: Bool) -> JSContext {
        let ctx = JSContext()!
        ctx.exceptionHandler = { _, e in XCTFail("JS: \(String(describing: e))") }
        ctx.evaluateScript("""
        var window = this; var location = { pathname: '/index.html' };
        var __now = 1.7e12, __timers = [], posts = [], fetchAsked = 0;
        Date.now = function () { return __now; };
        var setTimeout = function (f, ms) { __timers.push({ f: f, at: __now + (ms || 0) }); return __timers.length; };
        var clearTimeout = function () {}; var setInterval = function () { return 0; };
        function __pump(step) { __now += step; var due = __timers.filter(function (t) { return t.at <= __now; }); __timers = __timers.filter(function (t) { return t.at > __now; }); due.forEach(function (t) { t.f(); }); }
        var localStorage = { _k: \(stored ? "['u_data_config_hidden_chat']" : "[]"), get length() { return this._k.length; }, key: function (i) { return this._k[i]; } };
        window.webkit = { messageHandlers: { zstate: { postMessage: function (m) { posts.push(m); } }, zlog: { postMessage: function () {} } } };
        var manager = {
          _handleSucess: function () {},
          getUidsHiddenChat: function () { return \(store ? "['g77']" : "null"); },
          getPIN: function () { return ''; },
          enableHiddenChat: function () { return \(cfg) ? true : false; },
          isKeyPIN: function () { return false; }, changePIN: function () {}, isThreadHidden: function () { return false; },
          forceGetListHiddenChat: function () { fetchAsked++; }
        };
        var config = { pin_setting: {}, sendToMeId: 'me', enable_hidden_chat: \(cfg) };
        window.__zaloRequire = {};
        window.__zaloDI = function () { return []; };
        window.__zaloEachExport = function (req, cb) { cb(manager); cb(config); };
        """)
        return ctx
    }

    private func load(_ ctx: JSContext, file: StaticString = #filePath) {
        let url = URL(fileURLWithPath: "\(file)").deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Olaz/HostScripts/conversation-actions-adapter.js")
        ctx.evaluateScript(try! String(contentsOf: url, encoding: .utf8))
    }

    private func posts(_ ctx: JSContext) -> Int { Int(ctx.evaluateScript("posts.length")!.toInt32()) }

    func testNothingIsPostedWithoutAStore() {
        let ctx = harness(store: false, cfg: "true", stored: true)
        load(ctx)
        ctx.evaluateScript("__pump(1000); window.__zaloConvActions.republish();")
        XCTAssertTrue(posts(ctx) == 0)
    }

    func testNothingIsPostedUntilTheRemoteConfigIsDecided() {
        let ctx = harness(store: true, cfg: "-1", stored: false)
        load(ctx)
        ctx.evaluateScript("__pump(1000); window.__zaloConvActions.republish();")
        XCTAssertTrue(posts(ctx) == 0)
    }

    func testEnabledWithoutAFetchedListStaysUnknownAndAsksOnce() {
        let ctx = harness(store: true, cfg: "true", stored: false)
        load(ctx)
        ctx.evaluateScript("__pump(1000); window.__zaloConvActions.republish(); window.__zaloConvActions.republish();")
        XCTAssertTrue(posts(ctx) == 0)
        XCTAssertTrue(ctx.evaluateScript("fetchAsked")!.toInt32() == 1)
        // The official list arrives (`_handleSucess` runs): now the state is known.
        ctx.evaluateScript("manager._handleSucess({}); __pump(1000);")
        XCTAssertTrue(posts(ctx) == 1)
        let ids = ctx.evaluateScript("JSON.stringify(posts[0].convActions.hidden.ids)")!.toString()
        XCTAssertTrue(ids == "[\"g77\"]")
    }

    func testASavedConfigMakesThePersistedListAuthoritative() {
        let ctx = harness(store: true, cfg: "true", stored: true)
        load(ctx)
        ctx.evaluateScript("__pump(1000); window.__zaloConvActions.republish();")
        XCTAssertTrue(posts(ctx) >= 1)
        XCTAssertTrue(ctx.evaluateScript("fetchAsked")!.toInt32() == 0)
        XCTAssertTrue(ctx.evaluateScript("typeof posts[0].convActions.epoch")!.toString() == "number")
    }

    func testFeatureOffIsKnownImmediately() {
        let ctx = harness(store: true, cfg: "false", stored: false)
        load(ctx)
        ctx.evaluateScript("__pump(1000); window.__zaloConvActions.republish();")
        XCTAssertTrue(posts(ctx) >= 1)
        XCTAssertTrue(ctx.evaluateScript("posts[0].convActions.hidden.enabled")!.toBool() == false)
    }

    func testRepublishPostsTheSameStateAgain() {
        let ctx = harness(store: true, cfg: "false", stored: false)
        load(ctx)
        ctx.evaluateScript("window.__zaloConvActions.republish();")
        let first = posts(ctx)
        ctx.evaluateScript("window.__zaloConvActions.republish();")
        XCTAssertTrue(posts(ctx) == first + 1)
    }
}

@MainActor final class HiddenLockTimingTests: XCTestCase {
    func testStallIsDeclaredAfterTheLimit() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(!HiddenStateGuard.isStalled(waitingSince: nil, now: start))
        XCTAssertTrue(!HiddenStateGuard.isStalled(waitingSince: start, now: start.addingTimeInterval(HiddenStateGuard.stallLimit - 1)))
        XCTAssertTrue(HiddenStateGuard.isStalled(waitingSince: start, now: start.addingTimeInterval(HiddenStateGuard.stallLimit)))
        XCTAssertTrue(HiddenStateGuard.stalledMessage == "Không đọc được trạng thái trò chuyện ẩn — đang thử lại")
    }

    func testStalledStateKeepsEverythingLocked() {
        let engine = ZaloEngine()
        // Never published: nothing is known, nothing is visible, nothing is counted.
        XCTAssertTrue(!engine.conversationActions.hiddenKnown)
        XCTAssertTrue(engine.visibleFriends.isEmpty && engine.visibleGroups.isEmpty && engine.visibleConversations.isEmpty)
    }

    func testRelockOnlyAfterARealAbsence() {
        // The ZaloCall helper taking focus is a short focus loss.
        XCTAssertTrue(!HiddenStateGuard.shouldRelock(inactiveFor: 5))
        XCTAssertTrue(!HiddenStateGuard.shouldRelock(inactiveFor: 59.9))
        XCTAssertTrue(HiddenStateGuard.shouldRelock(inactiveFor: 60))
    }

    func testNewPageEpochRestartsTheLateSequence() {
        let engine = ZaloEngine()
        func late(epoch: Int, seq: Int, text: String) -> [String: Any] {
            ["convActions": ["epoch": epoch, "hidden": ["enabled": false, "hasPin": false, "ids": [String]()],
                             "late": ["seq": seq, "ok": true, "text": text, "removedId": ""]]]
        }
        engine.handleConversationActions(state: late(epoch: 100, seq: 1, text: "một"))
        XCTAssertTrue(engine.conversationUI.toast?.text == "một")
        // The same epoch and seq again (a replay): ignored.
        engine.handleConversationActions(state: late(epoch: 100, seq: 1, text: "lặp"))
        XCTAssertTrue(engine.conversationUI.toast?.text == "một")
        // The page reloaded: its seq starts at 1 again but the epoch differs.
        engine.handleConversationActions(state: late(epoch: 200, seq: 1, text: "hai"))
        XCTAssertTrue(engine.conversationUI.toast?.text == "hai")
    }

    func testLockedChatRefusesBannerReplies() {
        XCTAssertTrue(NotificationPolicy.refusesReply(hiddenStateKnown: false, conversationLocked: false))
        XCTAssertTrue(NotificationPolicy.refusesReply(hiddenStateKnown: true, conversationLocked: true))
        XCTAssertTrue(!NotificationPolicy.refusesReply(hiddenStateKnown: true, conversationLocked: false))
    }

    func testNewlyHiddenChatsLoseTheirBanners() {
        XCTAssertTrue(NotificationPolicy.newlyHidden(old: ["a"], new: ["a", "b", "g1"]) == ["b", "g1"])
        XCTAssertTrue(NotificationPolicy.newlyHidden(old: ["a"], new: []).isEmpty)
    }
}
