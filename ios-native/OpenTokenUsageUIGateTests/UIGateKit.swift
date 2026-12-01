// UIGateKit.swift — iOS half of the UI Acceptance Gate (validate-app-ui skill, spec 2026-11-27-04).
// Written by `ui-gate.mjs --init-project --platform ios`. Do not edit this copy: the gate refuses
// a copy that differs from the skill's template (rule G0 uigatekit-modified).
//
// What it does inside XCUITest, only when the gate runs (env UI_GATE_CONFIG set by ios-gate.py):
//   G1  launch(): the app reaches its ready element within 30 s
//   G2  every check: the app is still running in the foreground and no system alert is open
//   G3  check(): layout rules L2/L4/L6/L8 on the accessibility tree (tolerance 0.5 pt)
//   G4  check() on visual combos: screenshot vs baseline, time/date labels masked, ≤ 0.1 % pixels
// Records go to <out>/records.jsonl; ios-gate.py and ui-gate.mjs turn them into gate results.
import UIKit
import XCTest

// MARK: - Runtime configuration (written by ios-gate.py)

struct UIGateCombo: Codable {
    let name: String          // portrait-light-default, …
    let appearance: String    // light | dark
    let landscape: Bool
    let largeText: Bool
    let visual: Bool          // G4 screenshot for this combo
}

struct UIGateRuntime: Codable {
    let outDir: String
    let baselineDir: String
    let bundleId: String
    let launchArguments: [String]
    let ready: String               // "type:tabBar" or "id:<accessibilityIdentifier>"
    let combos: [UIGateCombo]
    let screens: [String]           // names the screens test must reach
    let maskIdentifiers: [String]   // extra masks by accessibility identifier
    let maskTypes: [String]         // extra masks by element type name, e.g. "other:chart"
    let maxDiffRatio: Double
    let channelThreshold: Int       // 0–255, a pixel differs when any channel differs by more
    let minTarget: Double
    let dump: Bool
}

enum UIGate {
    static let runtime: UIGateRuntime? = {
        guard let path = ProcessInfo.processInfo.environment["UI_GATE_CONFIG"],
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? JSONDecoder().decode(UIGateRuntime.self, from: data)
    }()
    static var active: Bool { runtime != nil }
    static let tolerance: CGFloat = 0.5
    static var currentTest = ""

    /// Change appearance or orientation only when it differs: setting the value the simulator
    /// already has can leave XCUITest waiting for SpringBoard to go idle forever (seen 2026-11-30).
    static func setDevice(dark: Bool, landscape: Bool) {
        let device = XCUIDevice.shared
        let appearance: XCUIDevice.Appearance = dark ? .dark : .light
        if device.appearance != appearance { device.appearance = appearance }
        let orientation: UIDeviceOrientation = landscape ? .landscapeLeft : .portrait
        if device.orientation != orientation { device.orientation = orientation }
    }
    static var currentCombo = "portrait-light-default"

    static func record(_ kind: String, _ fields: [String: Any]) {
        guard let rt = runtime else { return }
        var line = fields
        line["kind"] = kind
        line["test"] = currentTest
        line["combo"] = line["combo"] ?? currentCombo
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        let url = URL(fileURLWithPath: rt.outDir).appendingPathComponent("records.jsonl")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data + Data("\n".utf8))
            try? handle.close()
        } else {
            try? (data + Data("\n".utf8)).write(to: url)
        }
    }
}

// MARK: - Base test case for flows and the screens test

class UIGateTestCase: XCTestCase {
    var app: XCUIApplication!
    /// Set inside forEachCombo (the screens test): violations are recorded for the gate instead
    /// of failing the test, so every screen in every combo is still judged.
    private(set) var recordOnly = false

    override func setUpWithError() throws {
        continueAfterFailure = false
        // name is "-[Module.Class testMethod]"; record "Class/testMethod" like xcodebuild -only-testing.
        let method = name.split(separator: " ").last.map { String($0.dropLast()) } ?? name
        UIGate.currentTest = "\(type(of: self))/\(method)"
        UIGate.currentCombo = "portrait-light-default"
        UIGate.setDevice(dark: false, landscape: false)
        app = XCUIApplication()
    }

    override func tearDownWithError() throws {
        if let app, app.state != .notRunning, app.state != .runningForeground {
            UIGate.record("runtime", ["rule": "crash", "detail": "app state \(app.state.rawValue) at end of test"])
        }
        UIGate.setDevice(dark: false, landscape: false)
    }

    /// Launch with the gate's arguments (sample data etc.) and wait for the ready element (G1).
    @discardableResult
    func launch(largeText: Bool = false, extra: [String] = [], file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let rt = UIGate.runtime
        app.launchArguments = (rt?.launchArguments ?? []) + extra
            + ["-UIPreferredContentSizeCategoryName", largeText ? "UICTContentSizeCategoryAccessibilityXL" : "UICTContentSizeCategoryL"]
        let start = Date()
        app.launch()
        let ready = readyElement(rt?.ready ?? "type:tabBar")
        let ok = ready.waitForExistence(timeout: 30)
        UIGate.record("ready", ["ok": ok, "seconds": Date().timeIntervalSince(start)])
        if !ok { UIGateLayout(app: app, modal: false).dump("ready-failure") }
        XCTAssertTrue(ok, "G1: app did not show its ready element (\(rt?.ready ?? "type:tabBar")) within 30 s", file: file, line: line)
        return app
    }

    /// Terminate and launch again: the way a person reopens the app (used by `persists` flows).
    @discardableResult
    func relaunch(file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        app.terminate()
        return launch(file: file, line: line)
    }

    private func readyElement(_ spec: String) -> XCUIElement {
        if spec.hasPrefix("id:") { return app.descendants(matching: .any)[String(spec.dropFirst(3))].firstMatch }
        if spec.hasPrefix("button:") { return app.buttons[String(spec.dropFirst(7))].firstMatch }
        switch spec {
        case "type:navigationBar": return app.navigationBars.firstMatch
        case "type:collectionView": return app.collectionViews.firstMatch
        default: return app.tabBars.firstMatch
        }
    }

    /// G2: the app is alive and no unexpected system alert is open. Called by every check().
    func assertAlive(_ where_: String, file: StaticString = #filePath, line: UInt = #line) {
        if app.state != .runningForeground {
            UIGate.record("runtime", ["rule": "crash", "screen": where_, "detail": "app is not running in the foreground (state \(app.state.rawValue))"])
            XCTFail("G2 crash: app not in foreground at \(where_)", file: file, line: line)
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.alerts.count > 0 {
            let label = springboard.alerts.firstMatch.label
            UIGate.record("runtime", ["rule": "system-alert", "screen": where_, "detail": "system alert open: \(label)"])
            XCTFail("G2 system alert at \(where_): \(label)", file: file, line: line)
        }
    }

    /// The gate check for one screen in the current combo: G2, G3 (layout) and G4 (visual).
    /// `modal`: a sheet is open; bars of the page behind it are not judged (L8).
    /// `strict`: fail the test on a layout violation (flows); the screens test records and goes on.
    func check(_ screen: String, modal: Bool = false, scrollToEnd: Bool = true, strict: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        assertAlive(screen, file: file, line: line)
        settle()
        guard UIGate.active else { return }
        let first = UIGateLayout(app: app, modal: modal)
        var violations = first.firstView()
        if UIGate.runtime?.dump == true { first.dump(screen) }
        let combo = UIGate.runtime?.combos.first { $0.name == UIGate.currentCombo }
        if combo?.visual == true { UIGateVisual.compare(app: app, layout: first, screen: screen) }
        // Sheets are judged on their first view: a swipe there can land on the page behind or
        // drag the sheet away (seen 2026-11-30), so only full pages are scrolled to their end.
        if scrollToEnd, !modal, let end = UIGateLayout.scrolledToEnd(app: app, modal: modal) {
            violations += end.atEnd()
            UIGateLayout.scrollBackToTop(app: app)
        }
        let found = dedupe(violations)
        UIGate.record("layout", ["screen": screen, "violations": found.map(\.dict)])
        if strict, !recordOnly, let first = found.first {
            XCTFail("G3 \(first.rule) on \(screen): \(first.target) — \(first.detail)\(found.count > 1 ? " (+\(found.count - 1) more)" : "")", file: file, line: line)
        }
        assertAlive(screen, file: file, line: line)
    }

    /// Run `body` once per layout combo (appearance × orientation × text size), relaunching
    /// the app for each. The screens test calls this; flows usually do not need it.
    func forEachCombo(_ body: (UIGateCombo) throws -> Void) rethrows {
        let combos = UIGate.runtime?.combos ?? [UIGateCombo(name: "portrait-light-default", appearance: "light", landscape: false, largeText: false, visual: false)]
        recordOnly = true
        defer { recordOnly = false }
        executionTimeAllowance = 3600 // six relaunches; the gate's default allowance is 10 min
        var launchedLarge: Bool?
        for combo in combos {
            UIGate.currentCombo = combo.name
            UIGate.setDevice(dark: combo.appearance == "dark", landscape: combo.landscape)
            // Text size needs a relaunch; appearance and orientation switch live.
            if launchedLarge != combo.largeText || app.state != .runningForeground {
                app.terminate()
                launch(largeText: combo.largeText)
                launchedLarge = combo.largeText
            }
            try body(combo)
            UIGate.record("combo-done", ["combo": combo.name])
        }
        UIGate.currentCombo = "portrait-light-default"
        UIGate.setDevice(dark: false, landscape: false)
    }

    /// Wait until the tree stops changing (animations, async loads), at most ~3 s.
    func settle() {
        var last = ""
        for _ in 0..<6 {
            let now = (try? app.snapshot()).map { UIGateLayout.signature($0) } ?? ""
            if now == last { return }
            last = now
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    private func dedupe(_ list: [UIGateViolation]) -> [UIGateViolation] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.rule + "|" + $0.target).inserted }
    }
}

// MARK: - Layout rules on the accessibility tree

struct UIGateViolation {
    let rule: String
    let target: String
    let detail: String
    var dict: [String: Any] { ["rule": rule, "target": target, "detail": detail] }
}

struct UIGateNode {
    let type: XCUIElement.ElementType
    let frame: CGRect
    let label: String
    let identifier: String
    let index: Int
    let ancestors: [Int]           // indexes of ancestor nodes, nearest last
    var inScroll: Bool = false
    var bar: XCUIElement.ElementType? // nearest tabBar / toolbar / navigationBar ancestor
    var scrollClip: CGRect? = nil      // nearest scroll container frame
    var scrollType: XCUIElement.ElementType? = nil

    var name: String {
        let text = label.isEmpty ? identifier : label
        return "\(UIGateLayout.typeName(type))\(text.isEmpty ? "" : " \"\(text.prefix(40))\"")"
    }
}

final class UIGateLayout {
    let nodes: [UIGateNode]
    let window: CGRect
    let modal: Bool
    let tol = UIGate.tolerance

    static let controlTypes: Set<XCUIElement.ElementType> = [.button, .link, .switch, .toggle, .textField, .secureTextField,
                                                            .slider, .stepper, .segmentedControl, .searchField, .textView]
    static let systemSized: Set<XCUIElement.ElementType> = [.switch, .toggle, .slider, .stepper, .segmentedControl]
    static let leafTypes: Set<XCUIElement.ElementType> = controlTypes.union([.staticText, .image])
    static let scrollTypes: Set<XCUIElement.ElementType> = [.scrollView, .collectionView, .table, .webView, .picker, .pickerWheel]
    static let barTypes: Set<XCUIElement.ElementType> = [.tabBar, .toolbar, .navigationBar]

    init(app: XCUIApplication, modal: Bool) {
        self.modal = modal
        var list: [UIGateNode] = []
        var win = CGRect.zero
        if let root = try? app.snapshot() {
            win = root.children.first(where: { $0.elementType == .window })?.frame ?? root.frame
            UIGateLayout.walk(root, ancestors: [], into: &list)
        }
        window = win
        nodes = list
    }

    private static func walk(_ s: XCUIElementSnapshot, ancestors: [Int], into list: inout [UIGateNode]) {
        var node = UIGateNode(type: s.elementType, frame: s.frame, label: s.label, identifier: s.identifier,
                              index: list.count, ancestors: ancestors)
        for a in ancestors.reversed() {
            let up = list[a]
            if node.bar == nil, barTypes.contains(up.type) { node.bar = up.type }
            if node.scrollClip == nil, scrollTypes.contains(up.type) { node.scrollClip = up.frame; node.inScroll = true; node.scrollType = up.type }
        }
        list.append(node)
        let me = node.index
        for child in s.children { walk(child, ancestors: ancestors + [me], into: &list) }
    }

    static func signature(_ s: XCUIElementSnapshot) -> String {
        var parts: [String] = []
        func go(_ x: XCUIElementSnapshot) {
            parts.append("\(x.elementType.rawValue):\(Int(x.frame.minX)),\(Int(x.frame.minY)),\(Int(x.frame.width)),\(Int(x.frame.height)):\(x.label)")
            x.children.forEach(go)
        }
        go(s)
        return parts.joined(separator: "|")
    }

    private func visible(_ n: UIGateNode) -> Bool {
        n.frame.width > tol && n.frame.height > tol && n.frame.intersects(window)
    }

    /// Visible part of a node: clipped to the window and its scroll container.
    private func clipped(_ n: UIGateNode) -> CGRect {
        var r = n.frame.intersection(window)
        if let clip = n.scrollClip { r = r.intersection(clip) }
        return r.isNull ? .zero : r
    }

    private func isAncestor(_ a: UIGateNode, of b: UIGateNode) -> Bool { b.ancestors.contains(a.index) }

    /// Bar regions. A bar element can span the whole window (iOS 26+ floating toolbars, the
    /// iPhone Duo's vertical tab strip), so a bar is the outermost visible box inside a bar
    /// element that holds bar content and covers less than 40 % of the window.
    private var bars: [UIGateNode] {
        let winArea = window.width * window.height
        var regions: [UIGateNode] = []
        for bar in nodes where UIGateLayout.barTypes.contains(bar.type) && visible(bar) {
            if bar.frame.width * bar.frame.height < 0.4 * winArea { regions.append(bar); continue }
            let inside = nodes.filter { $0.ancestors.contains(bar.index) && visible($0) && $0.frame.width * $0.frame.height < 0.4 * winArea }
            let withContent = inside.filter { box in
                nodes.contains { n in (n.index == box.index || n.ancestors.contains(box.index)) && UIGateLayout.leafTypes.contains(n.type) && visible(n) }
            }
            for box in withContent where !withContent.contains(where: { other in other.index != box.index && box.ancestors.contains(other.index) }) {
                if !regions.contains(where: { $0.frame == box.frame }) {
                    regions.append(UIGateNode(type: bar.type, frame: box.frame, label: box.label, identifier: box.identifier,
                                              index: box.index, ancestors: box.ancestors, inScroll: false, bar: bar.type))
                }
            }
        }
        return regions
    }

    /// System chrome the app does not lay out: the sheet grabber (by its localized label, or a short
    /// centred button just above a navigation bar).
    static let grabberLabels: Set<String> = ["Sheet Grabber", "表單控點", "表单控点", "シートグラバー"]
    private func isSystemChrome(_ n: UIGateNode) -> Bool {
        guard n.type == .button else { return false }
        if UIGateLayout.grabberLabels.contains(n.label) { return true }
        let centred = abs(n.frame.midX - window.midX) < 2 && n.frame.height <= 30
        return centred && nodes.contains { $0.type == .navigationBar && abs($0.frame.minY - n.frame.maxY) < 30 && $0.frame.minY >= n.frame.minY }
    }

    /// Rules judged on the first view of a screen.
    func firstView() -> [UIGateViolation] {
        var out: [UIGateViolation] = []
        let leaves = nodes.filter { UIGateLayout.leafTypes.contains($0.type) && visible($0) && !isSystemChrome($0) }
        let meaningful = leaves.filter { $0.type != .image || !$0.label.isEmpty }

        // L2: outside the window. Inside a vertical list (collection view, table) only the left and
        // right edges are judged (rows scroll up and down, never sideways); other scroll views may
        // scroll sideways, so their content is not judged.
        for n in meaningful where !n.inScroll || n.scrollType == .collectionView || n.scrollType == .table {
            let f = n.frame, w = window
            var edges: [String] = []
            if f.minX < w.minX - tol { edges.append("left \(fmt(f.minX)) < \(fmt(w.minX))") }
            if f.maxX > w.maxX + tol { edges.append("right \(fmt(f.maxX)) > \(fmt(w.maxX))") }
            if !n.inScroll, f.minY < w.minY - tol { edges.append("top \(fmt(f.minY)) < \(fmt(w.minY))") }
            if !n.inScroll, f.maxY > w.maxY + tol { edges.append("bottom \(fmt(f.maxY)) > \(fmt(w.maxY))") }
            if !edges.isEmpty { out.append(.init(rule: "L2", target: n.name, detail: "outside the window: " + edges.joined(separator: ", "))) }
        }

        // L4: two controls overlap (same layer, neither inside the other).
        let controls = meaningful.filter { UIGateLayout.controlTypes.contains($0.type) }
        for i in controls.indices {
            for j in controls.indices where j > i {
                let a = controls[i], b = controls[j]
                // Bar items are laid out by the system (e.g. the Duo's vertical tab strip overlaps its
                // 44×58 buttons by 8 pt); app content is judged, and content vs bar is L8's job.
                if isAncestor(a, of: b) || isAncestor(b, of: a) || a.bar != nil || b.bar != nil { continue }
                if a.frame == b.frame && a.label == b.label { continue } // one control exposed twice
                let overlap = clipped(a).intersection(clipped(b))
                if !overlap.isNull, overlap.width * overlap.height > 1 {
                    out.append(.init(rule: "L4", target: a.name, detail: "overlaps \(b.name) by \(fmt(overlap.width))×\(fmt(overlap.height)) pt"))
                }
            }
        }

        // L5: two pieces of text overlap (same layer, neither inside the other).
        let texts = meaningful.filter { $0.type == .staticText && !$0.label.isEmpty }
        for i in texts.indices {
            for j in texts.indices where j > i {
                let a = texts[i], b = texts[j]
                if isAncestor(a, of: b) || isAncestor(b, of: a) || a.bar != b.bar { continue }
                if a.frame == b.frame && a.label == b.label { continue }
                let overlap = clipped(a).intersection(clipped(b))
                if !overlap.isNull, overlap.width * overlap.height > 4 {
                    out.append(.init(rule: "L5", target: a.name, detail: "text overlaps \(b.name) by \(fmt(overlap.width))×\(fmt(overlap.height)) pt"))
                }
            }
        }

        // L6: touch target smaller than 44×44 pt (system-sized controls and bar items are exempt).
        let minT = CGFloat(UIGate.runtime?.minTarget ?? 44)
        for n in controls where !UIGateLayout.systemSized.contains(n.type) && n.bar == nil {
            let r = clipped(n)
            if r.width < 1 || r.height < 1 { continue } // scrolled out of view
            // Segments of a system control (segmented picker) are sized by the system.
            if n.ancestors.contains(where: { UIGateLayout.systemSized.contains(nodes[$0].type) }) { continue }
            // A control that fills its row (Form/List) is touched through the row: use the row's height.
            var height = n.frame.height
            if let row = n.ancestors.reversed().map({ nodes[$0] }).first(where: { a in
                a.frame.contains(n.frame) && a.frame.height > height + 1 && a.frame.height < window.height / 2
                    && n.frame.width >= 0.8 * a.frame.width
            }) { height = row.frame.height }
            if n.frame.width < minT - tol || height < minT - tol {
                out.append(.init(rule: "L6", target: n.name, detail: "touch target \(fmt(n.frame.width))×\(fmt(height)) pt < \(Int(minT))×\(Int(minT))"))
            }
        }

        // L8 (first view): nothing interactive or textual sits under a top or side bar.
        for bar in bars where !(modal && bar.type == .tabBar) {
            let f = bar.frame
            let isBottom = f.width >= f.height && f.minY > window.midY
            if isBottom { continue } // judged at the end of the scroll
            for n in meaningful where n.bar == nil && !isAncestor(bar, of: n) && !n.ancestors.contains(bar.index) {
                let overlap = clipped(n).intersection(f)
                if !overlap.isNull, overlap.width * overlap.height > 4 {
                    out.append(.init(rule: "L8", target: n.name, detail: "under the \(UIGateLayout.typeName(bar.type)) at first view (\(fmt(overlap.width))×\(fmt(overlap.height)) pt)"))
                }
            }
        }
        return out
    }

    /// L8 (end of scroll): the last content element clears a bottom bar.
    func atEnd() -> [UIGateViolation] {
        var out: [UIGateViolation] = []
        for bar in bars where !(modal && bar.type == .tabBar) {
            let f = bar.frame
            guard f.width >= f.height, f.minY > window.midY else { continue }
            let content = nodes.filter { n in
                UIGateLayout.leafTypes.contains(n.type) && n.bar == nil && n.inScroll && visible(n)
                    && (n.type != .image || !n.label.isEmpty) && n.frame.maxY > window.minY
            }
            guard let last = content.max(by: { $0.frame.maxY < $1.frame.maxY }) else { continue }
            if last.frame.maxY > f.minY + tol {
                out.append(.init(rule: "L8", target: last.name, detail: "last item ends at y \(fmt(last.frame.maxY)) under the \(UIGateLayout.typeName(bar.type)) at y \(fmt(f.minY)) after scrolling to the end"))
            }
        }
        return out
    }

    /// Scroll the main scroll container to its end; nil when the screen does not scroll.
    static func scrolledToEnd(app: XCUIApplication, modal: Bool) -> UIGateLayout? {
        let probe = UIGateLayout(app: app, modal: modal)
        let scrolls = probe.nodes.filter { scrollTypes.contains($0.type) && $0.type != .webView && probe.visible($0) }
        guard let main = scrolls.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return nil }
        let element = app.descendants(matching: main.type).element(boundBy: indexAmongType(main, in: probe))
        guard element.exists else { return nil }
        var last = ""
        for _ in 0..<15 {
            element.swipeUp(velocity: .fast)
            Thread.sleep(forTimeInterval: 0.4)
            let sig = (try? app.snapshot()).map(signature) ?? ""
            if sig == last { break }
            last = sig
        }
        return UIGateLayout(app: app, modal: modal)
    }

    static func scrollBackToTop(app: XCUIApplication) {
        let element = app.descendants(matching: .any).matching(NSPredicate(format: "elementType IN %@",
            [XCUIElement.ElementType.scrollView, .collectionView, .table].map(\.rawValue))).firstMatch
        guard element.exists else { return }
        var last = ""
        for _ in 0..<15 {
            element.swipeDown(velocity: .fast)
            Thread.sleep(forTimeInterval: 0.3)
            let sig = (try? app.snapshot()).map(signature) ?? ""
            if sig == last { break }
            last = sig
        }
    }

    private static func indexAmongType(_ n: UIGateNode, in layout: UIGateLayout) -> Int {
        layout.nodes.filter { $0.type == n.type }.firstIndex { $0.index == n.index } ?? 0
    }

    /// Debug aid (runtime.dump): every node with type, frame and label.
    func dump(_ screen: String) {
        let lines = nodes.map { n in
            "\(String(repeating: "  ", count: n.ancestors.count))\(UIGateLayout.typeName(n.type)) [\(fmt(n.frame.minX)),\(fmt(n.frame.minY)) \(fmt(n.frame.width))×\(fmt(n.frame.height))] \"\(n.label)\" id=\(n.identifier)\(n.inScroll ? " scroll" : "")\(n.bar.map { " bar=\(UIGateLayout.typeName($0))" } ?? "")"
        }
        guard let rt = UIGate.runtime else { return }
        let url = URL(fileURLWithPath: rt.outDir).appendingPathComponent("dump/\(screen).\(UIGate.currentCombo).txt")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? ("window \(window)\n" + lines.joined(separator: "\n")).write(to: url, atomically: true, encoding: .utf8)
    }

    /// Frames to mask in screenshots: text that shows a time, date or countdown, plus configured masks.
    func maskFrames() -> [CGRect] {
        let rt = UIGate.runtime
        let ids = Set(rt?.maskIdentifiers ?? [])
        let types = rt?.maskTypes ?? []
        return nodes.filter { n in
            if !n.identifier.isEmpty, ids.contains(n.identifier) { return true }
            if types.contains(where: { spec in
                let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
                return UIGateLayout.typeName(n.type) == parts[0] && (parts.count == 1 || n.label.localizedCaseInsensitiveContains(parts[1]) || n.identifier == parts[1])
            }) { return true }
            return (n.type == .staticText || n.type == .button || n.type == .cell || n.type == .other) && UIGateLayout.looksLikeTime(n.label)
        }.map { $0.frame.intersection(window) }.filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
    }

    static let timePattern = try! NSRegularExpression(pattern:
        #"(\d{1,2}:\d{2})|(\d+\s*(秒|分鐘|分|小時|天|週|個月|年|sec|min|hr|hour|day|week|month)s?)|(\d{1,4}[/年-]\d{1,2}([/月-]\d{1,2})?)|(\d{1,2}月\d{1,2}日)|(剛剛|今天|昨天|明天|上午|下午|星期|週[一二三四五六日])|(\bago\b|\bin \d)"#)

    static func looksLikeTime(_ s: String) -> Bool {
        guard !s.isEmpty else { return false }
        return timePattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    static func typeName(_ t: XCUIElement.ElementType) -> String {
        switch t {
        case .button: return "button"
        case .staticText: return "text"
        case .image: return "image"
        case .switch: return "switch"
        case .toggle: return "toggle"
        case .link: return "link"
        case .cell: return "cell"
        case .tabBar: return "tabBar"
        case .toolbar: return "toolbar"
        case .navigationBar: return "navigationBar"
        case .scrollView: return "scrollView"
        case .collectionView: return "collectionView"
        case .table: return "table"
        case .textField: return "textField"
        case .secureTextField: return "secureTextField"
        case .slider: return "slider"
        case .stepper: return "stepper"
        case .segmentedControl: return "segmentedControl"
        case .window: return "window"
        case .application: return "application"
        case .other: return "other"
        case .group: return "group"
        case .alert: return "alert"
        case .sheet: return "sheet"
        case .webView: return "webView"
        case .searchField: return "searchField"
        case .textView: return "textView"
        case .picker: return "picker"
        case .pickerWheel: return "pickerWheel"
        case .progressIndicator: return "progressIndicator"
        case .activityIndicator: return "activityIndicator"
        default: return "type\(t.rawValue)"
        }
    }
}

private func fmt(_ v: CGFloat) -> String { String(format: "%.1f", Double(v)) }

// MARK: - G4 screenshot diff

enum UIGateVisual {
    static func compare(app: XCUIApplication, layout: UIGateLayout, screen: String) {
        guard let rt = UIGate.runtime else { return }
        let shot = app.screenshot()
        let name = "\(screen).\(UIGate.currentCombo)"
        let out = URL(fileURLWithPath: rt.outDir).appendingPathComponent("visual")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let actualURL = out.appendingPathComponent("\(name).actual.png")
        try? shot.pngRepresentation.write(to: actualURL)
        let baselineURL = URL(fileURLWithPath: rt.baselineDir).appendingPathComponent("\(name).png")
        var fields: [String: Any] = ["screen": screen, "name": name, "actual": actualURL.path]
        guard let baseline = UIImage(contentsOfFile: baselineURL.path) else {
            fields["status"] = "missing"
            UIGate.record("visual", fields)
            return
        }
        // Pixels per point, from the image itself (UIImage.scale is not reliable for screenshots).
        let scale = layout.window.width > 0 ? CGFloat(shot.image.cgImage?.width ?? 0) / layout.window.width : shot.image.scale
        let masks = layout.maskFrames().map { CGRect(x: $0.minX * scale, y: $0.minY * scale, width: $0.width * scale, height: $0.height * scale) }
        fields["masks"] = masks.count
        guard let a = pixels(shot.image), let b = pixels(baseline) else {
            fields["status"] = "unreadable"
            UIGate.record("visual", fields)
            return
        }
        if a.width != b.width || a.height != b.height {
            fields["status"] = "differs"
            fields["ratio"] = 1.0
            fields["detail"] = "size \(a.width)×\(a.height) vs baseline \(b.width)×\(b.height)"
            UIGate.record("visual", fields)
            return
        }
        var masked = [Bool](repeating: false, count: a.width * a.height)
        for m in masks {
            let x0 = max(0, Int(m.minX.rounded(.down))), x1 = min(a.width, Int(m.maxX.rounded(.up)))
            let y0 = max(0, Int(m.minY.rounded(.down))), y1 = min(a.height, Int(m.maxY.rounded(.up)))
            if x0 >= x1 || y0 >= y1 { continue }
            for y in y0..<y1 { for x in x0..<x1 { masked[y * a.width + x] = true } }
        }
        let limit = rt.channelThreshold
        var differing = 0, counted = 0
        var diff = [UInt8](repeating: 0, count: a.width * a.height * 4)
        for i in 0..<(a.width * a.height) {
            let o = i * 4
            if masked[i] { diff[o] = 40; diff[o + 1] = 40; diff[o + 2] = 160; diff[o + 3] = 255; continue }
            counted += 1
            let d = max(abs(Int(a.data[o]) - Int(b.data[o])), abs(Int(a.data[o + 1]) - Int(b.data[o + 1])), abs(Int(a.data[o + 2]) - Int(b.data[o + 2])))
            if d > limit {
                differing += 1
                diff[o] = 255; diff[o + 1] = 0; diff[o + 2] = 0; diff[o + 3] = 255
            } else {
                let g = UInt8((Int(a.data[o]) + Int(a.data[o + 1]) + Int(a.data[o + 2])) / 12 + 170)
                diff[o] = g; diff[o + 1] = g; diff[o + 2] = g; diff[o + 3] = 255
            }
        }
        let ratio = counted > 0 ? Double(differing) / Double(counted) : 0
        fields["ratio"] = ratio
        fields["differing"] = differing
        fields["status"] = ratio <= rt.maxDiffRatio ? "same" : "differs"
        if ratio > rt.maxDiffRatio, let img = image(from: diff, width: a.width, height: a.height) {
            let diffURL = out.appendingPathComponent("\(name).diff.png")
            try? img.pngData()?.write(to: diffURL)
            fields["diff"] = diffURL.path
            fields["expected"] = baselineURL.path
        }
        UIGate.record("visual", fields)
    }

    struct Pixels { let data: [UInt8]; let width: Int; let height: Int }

    static func pixels(_ image: UIImage) -> Pixels? {
        guard let cg = image.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? Pixels(data: data, width: w, height: h) : nil
    }

    static func image(from data: [UInt8], width: Int, height: Int) -> UIImage? {
        var copy = data
        return copy.withUnsafeMutableBytes { buf -> UIImage? in
            guard let ctx = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let cg = ctx.makeImage() else { return nil }
            return UIImage(cgImage: cg)
        }
    }
}
