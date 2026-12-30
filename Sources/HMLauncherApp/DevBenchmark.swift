#if DEBUG
import AppKit
import HMLauncherCore

/// Developer aid: HM_BENCH=1 times the main steps with the current data (use a separate CFFIXED_USER_HOME), prints
/// them and quits. Build with `swift build -c release -Xswiftc -DDEBUG` for real speeds.
extension AppDelegate {
    static func cpuSeconds() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1_000_000
    }

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_048_576
    }

    private static func ms(_ runs: Int = 5, _ body: () -> Void) -> String {
        let times = (0..<runs).map { _ -> Double in
            let t = DispatchTime.now().uptimeNanoseconds
            body()
            return Double(DispatchTime.now().uptimeNanoseconds - t) / 1_000_000
        }.sorted()
        return String(format: "%.2f ms (max %.2f)", times[times.count / 2], times.last!)
    }

    private func settle(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    private func idle(_ label: String, _ seconds: Double) async {
        await settle(1.5)
        let c = Self.cpuSeconds()
        await settle(seconds)
        print(String(format: "idle, %@: %.2f %% CPU, %.0f MB", label, (Self.cpuSeconds() - c) / seconds * 100, Self.footprintMB()))
    }

    /// What the blinking cursor of the open window shows, sampled while it runs.
    private func caretOpacities() async -> String {
        func views(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(views) }
        let all = NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(views)
        guard let view = all.first(where: { "\(type(of: $0))" == "CaretView" }), let caret = view.layer else { return "no cursor" }
        print("cursor animations:", caret.animationKeys() ?? [], "reduce motion:", NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        var seen: [String] = []
        for _ in 0..<9 {
            seen.append(String(format: "%.1f", caret.presentation()?.opacity ?? -1))
            await settle(0.21)
        }
        return seen.joined(separator: " ")
    }

    func runBenchmark() {
        Task { @MainActor in
            let at = CGPoint(x: 300, y: 700)
            // HM_BENCH=panel|panelkeys|searchkeys|settings: that step over and over for 8 s, for a profiler.
            if let step = Dev.env("HM_BENCH"), step != "1" {
                await settle(2.5)
                let end = Date().addingTimeInterval(8)
                var n = 0
                let start = Date()
                while Date() < end {
                    n += 1
                    switch step {
                    case "panel": panel.show(at: at); CATransaction.flush(); panel.hide()
                    case "panelkeys":
                        if !panel.isVisible { panel.show(at: at) }
                        _ = panel.handle(n % 4 == 0 ? .escape : .character(Array("sat")[n % 4 - 1])); CATransaction.flush()
                    case "searchkeys":
                        if !quickSearch.isVisible { quickSearch.show() }
                        _ = quickSearch.handle(n % 10 == 0 ? .escape : .character(Array("saturator")[n % 10 - 1])); CATransaction.flush()
                    default:
                        settings.show(); CATransaction.flush()
                        for w in NSApp.windows where w.title == SettingsWindowController.title { w.animationBehavior = .none; w.close() }
                    }
                    await Task.yield()
                }
                print(step, String(format: "%.2f ms", Date().timeIntervalSince(start) * 1000 / Double(n)))
                exit(0)
            }
            if Dev.env("HM_BENCH_WAIT") == "caret" {
                await settle(1)
                quickSearch.show()
                await settle(1)
                print("empty:", await caretOpacities())
                _ = quickSearch.handle(.character("s"))
                await settle(0.05)
                print("typed:", await caretOpacities())
                quickSearch.hide(); await settle(0.5); quickSearch.show(); await settle(0.5)
                print("reopened:", await caretOpacities())
                exit(0)
            }
            if Dev.env("HM_BENCH_WAIT") == "clicks" { await clickCheck(); exit(0) }
            if Dev.env("HM_BENCH_WAIT") == "permission" {
                // Taken away and given back: listening has to follow, every time.
                for denied in [false, true, false, true, false] {
                    Permissions.denied = denied
                    let started = checkPermission()
                    print("allowed:", !denied, "listening:", started.0, "tap enabled:", started.1)
                    await settle(0.3)
                }
                exit(0)
            }
            print(String(format: "launch: %.0f ms CPU", Self.cpuSeconds() * 1000))
            await settle(2.5)
            print(String(format: "launch incl. index: %.0f ms CPU, %.0f MB", Self.cpuSeconds() * 1000, Self.footprintMB()))
            let items = model.catalog.items, config = model.config
            if Dev.env("HM_BENCH_WAIT") == "start" { await settle(30) }
            print("items: \(items.count)")
            print("load list:", Self.ms { PluginCatalog(cacheURL: PluginCatalog.defaultCacheURL, client: BridgeClient()).loadCache() })
            print("search index:", Self.ms { _ = SearchIndex(items: items, config: config) })
            print("new items:", Self.ms { _ = NewItems.uris(items: items, seen: model.seen, config: config, usage: [:]) })
            print("library groups:", Self.ms { _ = PluginGrouping.groups(PluginVariants.collapse(items).map(\.preferred), search: "") })
            print("save config:", Self.ms { model.saveConfig() })
            let index = model.searchIndex
            print("quick search setup:", Self.ms { _ = QuickSearch(config: config, index: index, usage: [:]) })
            let search = QuickSearch(config: config, index: index, usage: [:])
            for q in ["s", "saturator", "glue comp ssl", "fabfilter q", "reverbb", "zzzz"] { print("search \(q):", Self.ms(15) { _ = search.results(q) }) }
            await idle("no window", 5)
            print("open panel:", Self.ms(9) { panel.show(at: at); CATransaction.flush(); panel.hide() })
            panel.show(at: at)
            print("panel typing:", Self.ms(1) { for ch in "sat" { _ = panel.handle(.character(ch)); CATransaction.flush() } })
            await idle("panel open", 4)
            panel.hide()
            print("open quick search:", Self.ms(9) { quickSearch.show(); CATransaction.flush(); quickSearch.hide() })
            quickSearch.show()
            print("typing 'saturator' in quick search:", Self.ms(1) { for ch in "saturator" { _ = quickSearch.handle(.character(ch)); CATransaction.flush() } })
            await idle("quick search open", 4)
            print("text cursor over 1.7 s:", await caretOpacities())
            quickSearch.hide()
            await idle("after closing both", 5)
            print("open settings:", Self.ms(1) { settings.show(); CATransaction.flush() })
            await idle("settings open", 6)
            for w in NSApp.windows where w.title == SettingsWindowController.title { w.close() }
            await idle("settings closed again", 5)
            if let s = Dev.env("HM_BENCH_WAIT").flatMap(Double.init) { await settle(s) }
            exit(0)
        }
    }

    /// Sends made-up clicks through the event handling (never to the system) and prints which are swallowed and what opened.
    private func clickCheck() async {
        var opened = 0
        eventTap.onMenuClick = { _ in opened += 1 }
        var t = 1_000.0
        func send(_ type: CGEventType, _ button: Int, after gap: Double, x: Double, _ flags: CGEventFlags) -> Bool {
            t += gap
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: 5), mouseButton: CGMouseButton(rawValue: UInt32(button))!)!
            e.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
            e.timestamp = UInt64(t * 1_000_000_000)
            e.flags = flags
            return eventTap.feed(type, e)
        }
        /// Each press: seconds since the last release, x.
        func run(_ name: String, _ click: MenuClick, button: Int = 1, flags: CGEventFlags = [], _ presses: [(Double, Double)]) {
            t += 10
            opened = 0
            model.config.openMenuSettings.click = click
            let down: CGEventType = button == 1 ? .rightMouseDown : .otherMouseDown, up: CGEventType = button == 1 ? .rightMouseUp : .otherMouseUp
            let taken = presses.map { p in [send(down, button, after: p.0, x: p.1, flags), send(up, button, after: 0.06, x: p.1, flags)] }
            print(name, "| opened:", opened, "| swallowed (down, up):", taken.map { $0.map { $0 ? "x" : "-" }.joined() }.joined(separator: " "))
        }
        run("double: one click", .doubleRight, [(0, 5)])
        run("double: one click reported twice", .doubleRight, [(0, 5), (0.002, 5)])
        run("double: two clicks", .doubleRight, [(0, 5), (0.12, 6)])
        run("double: two clicks, second doubled", .doubleRight, [(0, 5), (0.12, 6), (0.002, 6)])
        run("double: two places", .doubleRight, [(0, 5), (0.12, 200)])
        run("triple: two clicks", .tripleRight, [(0, 5), (0.12, 5)])
        run("triple: three clicks", .tripleRight, [(0, 5), (0.12, 5), (0.12, 5)])
        run("off: two clicks", .off, [(0, 5), (0.12, 5)])
        run("alt: plain click", .altRight, [(0, 5)])
        run("alt: with alt", .altRight, flags: .maskAlternate, [(0, 5)])
        run("middle: middle", .middle, button: 2, [(0, 5)])
        run("middle: double right", .middle, [(0, 5), (0.12, 5)])
        run("side 4", .button4, button: 3, [(0, 5)])
        run("double: middle untouched", .doubleRight, button: 2, [(0, 5), (0.12, 5)])
    }
}
#endif
