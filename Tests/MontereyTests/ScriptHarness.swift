import XCTest
import Foundation
import JavaScriptCore
@testable import Olaz

/// Runs the real `poll-adapter.js` / `card-actions-adapter.js` in JavaScriptCore against fake official modules, with a fake clock
/// (`__pump` advances it and fires due timers) so the waits in the adapters run instantly. Nothing here touches a network or the app.
final class ScriptHarness {
    let ctx: JSContext
    var failures: [String] = []

    init(prelude: String) {
        ctx = JSContext()!
        ctx.exceptionHandler = { [unowned self] _, e in failures.append(String(describing: e)) }
        ctx.evaluateScript("""
        var window = this; var location = { pathname: '/index.html' };
        var __now = 1.7e12, __timers = [];
        Date.now = function () { return __now; };
        var setTimeout = function (f, ms) { __timers.push({ f: f, at: __now + (ms || 0) }); return __timers.length; };
        var clearTimeout = function () {}; var setInterval = function () { return 0; }; var clearInterval = function () {};
        function __pump(step) {
          __now += step;
          var due = __timers.filter(function (t) { return t.at <= __now; });
          __timers = __timers.filter(function (t) { return t.at > __now; });
          due.sort(function (a, b) { return a.at - b.at; }).forEach(function (t) { t.f(); });
        }
        var __results = {};
        """)
        ctx.evaluateScript(prelude)
    }

    func load(_ name: String, file: StaticString = #filePath) {
        let url = URL(fileURLWithPath: "\(file)").deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Olaz/HostScripts/\(name)")
        guard let source = try? String(contentsOf: url, encoding: .utf8) else { failures.append("missing \(name)"); return }
        ctx.evaluateScript(source)
    }

    /// Starts `expression` (a promise) under `slot` and runs the fake clock until it settles or `steps` pumps passed.
    @discardableResult
    func start(_ slot: String, _ expression: String) -> Self {
        ctx.evaluateScript("__results['\(slot)'] = undefined; Promise.resolve(\(expression)).then(function (r) { __results['\(slot)'] = JSON.stringify(r === undefined ? null : r); }, function (e) { __results['\(slot)'] = 'REJECTED ' + e; });")
        return self
    }

    func pump(steps: Int = 80, step: Int = 400) {
        for _ in 0..<steps { ctx.evaluateScript("__pump(\(step))") }
    }

    func result(_ slot: String) -> [String: Any]? {
        guard let text = ctx.evaluateScript("__results['\(slot)']")?.toString(), text != "undefined", text != "null" else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }

    func isSettled(_ slot: String) -> Bool { ctx.evaluateScript("__results['\(slot)'] !== undefined")?.toBool() ?? false }

    func run(_ slot: String, _ expression: String, steps: Int = 80, step: Int = 400) -> [String: Any]? {
        start(slot, expression).pump(steps: steps, step: step)
        return result(slot)
    }

    /// Like `run`, but stops pumping the moment the promise settles (so the fake clock does not run past what the test is about).
    func runUntilSettled(_ slot: String, _ expression: String, step: Int = 400, limit: Int = 400) -> [String: Any]? {
        start(slot, expression)
        for _ in 0..<limit where !isSettled(slot) { ctx.evaluateScript("__pump(\(step))") }
        return result(slot)
    }

    func number(_ expression: String) -> Int { Int(ctx.evaluateScript(expression)?.toInt32() ?? -1) }
    func text(_ expression: String) -> String { ctx.evaluateScript(expression)?.toString() ?? "" }
}

