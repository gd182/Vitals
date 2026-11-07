import AppKit
import SwiftUI

// Keep window integration checks independent of the network and published releases.
final class ReleaseNotesURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "api.github.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                       httpVersion: nil, headerFields: nil)!
        let data = Data(#"[{"tag_name":"999.0.0","name":"UI fixture","html_url":"https://github.com/gd182/Vitals/releases/tag/999.0.0","body":"Release notes integration fixture","prerelease":false,"draft":false}]"#.utf8)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
final class ProcessResizeProbe: ObservableObject {
    @Published var state = ProcessListState.loading
    @Published var processes: [ProcessUsage] = []
}

struct ProcessResizeProbeView: View {
    @ObservedObject var probe: ProcessResizeProbe
    let format: (ProcessUsage) -> String
    let onSizeChange: (CGSize) -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text("Processes").frame(height: 36)
            ProcessListView(state: probe.state, processes: probe.processes, visibleRows: 5, formattedValue: format)
        }
        .padding(12)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: onSizeChange)
    }
}

private struct RAMDetailsLayoutProbeView: View {
    @ObservedObject var config: DashboardConfig

    var body: some View {
        DashboardView(blocks: [], config: config).blockView(for: .ramDetails)
    }
}

@main
struct PopoverSmokeTests {
    @MainActor static func indicatorColorSteps() -> [(Double, @MainActor () -> Void)] {
        let suite = "VitalsSmoke.IndicatorColors.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 500),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var savedArguments: [String: Any] = [:]
        var steps: [(Double, @MainActor () -> Void)] = [(0.1, {
            savedArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            var arguments = savedArguments
            for key in ["indicatorColorMode", "usageColorNormal", "usageColorWarning", "usageColorCritical",
                        "warningThreshold", "criticalThreshold", "panelCompact"] {
                arguments.removeValue(forKey: key)
            }
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            defaults.set(true, forKey: "panelCompact")
            defaults.set(0x00FF00, forKey: "usageColorNormal")
            defaults.set(0xFFFF00, forKey: "usageColorWarning")
            defaults.set(0xFF0000, forKey: "usageColorCritical")
            defaults.set(50, forKey: "warningThreshold")
            defaults.set(80, forKey: "criticalThreshold")
            let accent = Color(red: 0.8, green: 0, blue: 1)
            func pixels(_ bitmap: NSBitmapImageRep, near rgb: Int) -> Int {
                assert(bitmap.bitsPerSample == 8 && bitmap.samplesPerPixel >= 3)
                let red = Double((rgb >> 16) & 255) / 255
                let green = Double((rgb >> 8) & 255) / 255
                let blue = Double(rgb & 255) / 255
                var count = 0
                var channels = [Int](repeating: 0, count: bitmap.samplesPerPixel)
                for y in 0..<bitmap.pixelsHigh {
                    for x in 0..<bitmap.pixelsWide {
                        // Inspect the encoded sRGB samples without NSColor's calibrated-space conversion.
                        bitmap.getPixel(&channels, atX: x, y: y)
                        if abs(Double(channels[0]) / 255 - red) < 0.08
                            && abs(Double(channels[1]) / 255 - green) < 0.08
                            && abs(Double(channels[2]) / 255 - blue) < 0.08 { count += 1 }
                    }
                }
                return count
            }
            for mode in ["thresholds", "accent", "unknown-mode"] {
                defaults.set(mode, forKey: "indicatorColorMode")
                for theme in [ColorScheme.light, .dark] {
                    let samples: [(Double?, Int)] = [(20, 0x00FF00), (65, 0xFFFF00), (95, 0xFF0000),
                                                     (nil, 0), (.nan, 0), (.infinity, 0)]
                    for (value, thresholdColor) in samples {
                        let content = CircularIndicator(value: value, text: value?.isFinite == true ? "65%" : "N/A", label: "CPU")
                            .frame(width: 80, height: 90)
                            .background(theme == .dark ? Color.black : .white)
                            .defaultAppStorage(defaults)
                            .accentColor(accent)
                            .environment(\.colorScheme, theme)
                        let renderer = ImageRenderer(content: content)
                        renderer.scale = 2
                        let image = renderer.nsImage!
                        let rendered = NSBitmapImageRep(data: image.tiffRepresentation!)!
                        // Normalize ImageRenderer's floating-point TIFF before inspecting display pixels.
                        let png = rendered.representation(using: .png, properties: [:])!
                        let bitmap = NSBitmapImageRep(data: png)!
                        let accentPixels = pixels(bitmap, near: 0xCC00FF)
                        if value?.isFinite != true {
                            assert(accentPixels == 0 && pixels(bitmap, near: 0x00FF00) == 0
                                   && pixels(bitmap, near: 0xFFFF00) == 0 && pixels(bitmap, near: 0xFF0000) == 0,
                                   "Unavailable and invalid readings must remain neutral in either mode")
                        } else if mode == "accent" {
                            assert(accentPixels > 30, "Single-color mode must render the environment accent color")
                        } else {
                            if pixels(bitmap, near: thresholdColor) <= 30 || accentPixels != 0 {
                                try! bitmap.representation(using: .png, properties: [:])!.write(to:
                                    URL(fileURLWithPath: "/private/tmp/vitals-indicator-color-probe.png"))
                            }
                            assert(pixels(bitmap, near: thresholdColor) > 30 && accentPixels == 0,
                                   "Palette mismatch: mode=\(mode), value=\(String(describing: value)), theme=\(theme), green=\(pixels(bitmap, near: 0x00FF00)), yellow=\(pixels(bitmap, near: 0xFFFF00)), red=\(pixels(bitmap, near: 0xFF0000)), accent=\(accentPixels)")
                        }
                    }
                }
            }
            defaults.set("accent", forKey: "indicatorColorMode")
            print("Indicator accent/threshold pixels and unavailable states passed in both themes")
        })]
        for language in ["en", "ru", "de"] {
            for theme in [ColorScheme.light, .dark] {
                steps.append((0.1, {
                    window.contentViewController = NSHostingController(rootView:
                        AppearanceSettingsView(initialTab: 1)
                            .defaultAppStorage(defaults)
                            .environment(\.locale, Locale(identifier: language))
                            .preferredColorScheme(theme)
                    )
                    window.setContentSize(NSSize(width: 520, height: 500))
                    window.center()
                    window.makeKeyAndOrderFront(nil)
                }))
                steps.append((0.2, {
                    snapshot(window, name: "indicator-color-setting-\(language)-\(theme == .dark ? "dark" : "light")")
                }))
            }
        }
        steps.append((0.1, {
            window.close()
            defaults.removePersistentDomain(forName: suite)
            UserDefaults.standard.setVolatileDomain(savedArguments, forName: UserDefaults.argumentDomain)
        }))
        return steps
    }

    @MainActor static func ramDetailsLayoutSteps() -> [(Double, @MainActor () -> Void)] {
        let suite = "VitalsSmoke.RAMDetails.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "ramShowSwap")
        defaults.set(false, forKey: "ramShowMemoryPressure")
        defaults.set("value", forKey: "ramIndicatorStyle")
        defaults.set(false, forKey: "ramRepeatIndicatorValues")
        let vm = SystemViewModel(defaults: defaults)
        let config = DashboardConfig(namespace: "RAM", defaults: defaults)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var singleRowHeight: CGFloat = 0
        var threeRowHeight: CGFloat = 0
        var savedArguments: [String: Any] = [:]
        var steps: [(Double, @MainActor () -> Void)] = []
        steps.append((0.1, {
            // NSArgumentDomain is shared even by named defaults suites. Earlier smoke scenarios
            // override these keys, so remove them while checking this isolated store.
            savedArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            var arguments = savedArguments
            for key in ["panelCompact", "ramShowSwap", "ramShowMemoryPressure", "ramIndicatorStyle",
                        "ramRepeatIndicatorValues", "RAM.ram_indicators.visible",
                        "cpuProcessVisibleRows", "ramProcessVisibleRows"] {
                arguments.removeValue(forKey: key)
            }
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            for language in ["en", "ru", "de"] {
                for theme in [ColorScheme.light, .dark] {
                    for width: CGFloat in [328, 388] {
                        for compact in [true, false] {
                            defaults.set(compact, forKey: "panelCompact")
                            var measured: [(Bool, CGFloat)] = []
                            for style in [RAMIndicatorStyle.ring, .value] {
                                for indicatorsVisible in [false, true] {
                                    for repeated in [false, true] {
                                        defaults.set(style.rawValue, forKey: "ramIndicatorStyle")
                                        defaults.set(repeated, forKey: "ramRepeatIndicatorValues")
                                        let view = NSHostingView(rootView:
                                            RAMDetailsView(indicatorsVisible: indicatorsVisible)
                                                .environmentObject(vm)
                                                .defaultAppStorage(defaults)
                                                .environment(\.locale, Locale(identifier: language))
                                                .preferredColorScheme(theme)
                                                .frame(width: width)
                                        )
                                        let size = view.fittingSize
                                        assert(abs(size.width - width) < 1)
                                        let showsAll = style == .ring || !indicatorsVisible || repeated
                                        measured.append((showsAll, size.height))
                                    }
                                }
                            }
                            let single = measured.first(where: { !$0.0 })!.1
                            let full = measured.first(where: { $0.0 })!.1
                            assert(single > 0 && full > single)
                            let spacing: CGFloat = compact ? 4 : 8
                            assert(abs(full - (3 * single + 2 * spacing)) < 1,
                                   "Exactly two rows must hide: single=\(single), full=\(full), compact=\(compact), language=\(language), width=\(width)")
                            for (showsAll, height) in measured {
                                assert(abs(height - (showsAll ? full : single)) < 1)
                            }
                        }
                    }
                }
            }
            defaults.set(true, forKey: "panelCompact")
            defaults.set("value", forKey: "ramIndicatorStyle")
            defaults.set(false, forKey: "ramRepeatIndicatorValues")
            window.contentViewController = NSHostingController(rootView:
                RAMDetailsLayoutProbeView(config: config)
                    .environmentObject(vm)
                    .defaultAppStorage(defaults)
                    .environment(\.locale, Locale(identifier: "ru"))
                    .frame(width: 328)
                    .padding(16)
            )
            window.center()
            window.makeKeyAndOrderFront(nil)
        }))
        steps.append((0.3, {
            singleRowHeight = window.contentViewController!.view.fittingSize.height
            snapshot(window, name: "ram-details-without-repeated-values")
            defaults.set(true, forKey: "ramRepeatIndicatorValues")
        }))
        steps.append((0.3, {
            threeRowHeight = window.contentViewController!.view.fittingSize.height
            assert(threeRowHeight > singleRowHeight, "The preference must update an already open view")
            defaults.set(false, forKey: "ramRepeatIndicatorValues")
            config.setVisible(id: "ram_indicators", false)
        }))
        steps.append((0.3, {
            assert(abs(window.contentViewController!.view.fittingSize.height - threeRowHeight) < 1,
                   "Disabling indicators must return both detail rows through DashboardConfig")
            snapshot(window, name: "ram-details-hidden-indicator-fallback")
            config.setVisible(id: "ram_indicators", true)
        }))
        steps.append((0.3, {
            assert(abs(window.contentViewController!.view.fittingSize.height - singleRowHeight) < 1)
            defaults.set("ring", forKey: "ramIndicatorStyle")
        }))
        steps.append((0.3, {
            assert(abs(window.contentViewController!.view.fittingSize.height - threeRowHeight) < 1,
                   "Switching to a ring must return the byte values immediately")
            window.close()
        }))
        for language in ["en", "ru", "de"] {
            for theme in [ColorScheme.light, .dark] {
                steps.append((0.1, {
                    window.contentViewController = NSHostingController(rootView:
                        AppearanceSettingsView()
                            .defaultAppStorage(defaults)
                            .environment(\.locale, Locale(identifier: language))
                            .preferredColorScheme(theme)
                    )
                    window.setContentSize(NSSize(width: 520, height: 620))
                    window.makeKeyAndOrderFront(nil)
                }))
                steps.append((0.2, { scrollSettingsToBottom(window) }))
                steps.append((0.1, {
                    snapshot(window, name: "ram-details-setting-\(language)-\(theme == .dark ? "dark" : "light")")
                }))
            }
        }
        steps.append((0.1, {
            defaults.set("value", forKey: "ramIndicatorStyle")
            defaults.set(false, forKey: "ramRepeatIndicatorValues")
            defaults.set(3, forKey: "cpuProcessVisibleRows")
            defaults.set(7, forKey: "ramProcessVisibleRows")
            defaults.set(false, forKey: "RAM.ram_indicators.visible")
        }))
        steps.append((0.2, {
            let view = window.contentView!
            // Fixed 520x620 scrolled form: click the repetition switch in the RAM section.
            let y = view.isFlipped ? view.bounds.maxY - 158 : view.bounds.minY + 158
            click(NSPoint(x: 470, y: y), in: view)
        }))
        steps.append((0.2, {
            assert(defaults.object(forKey: "ramRepeatIndicatorValues") as? Bool == true,
                   "The actual settings toggle must write to the selected store")
            defaults.set(false, forKey: "ramRepeatIndicatorValues")
            let view = window.contentView!
            let y = view.isFlipped ? view.bounds.maxY - 42 : view.bounds.minY + 42
            click(NSPoint(x: 50, y: y), in: view)
        }))
        steps.append((0.2, {
            assert(defaults.object(forKey: "ramRepeatIndicatorValues") as? Bool == true)
            assert(defaults.string(forKey: "ramIndicatorStyle") == "ring")
            assert(defaults.object(forKey: "ramShowSwap") as? Bool == true)
            assert(defaults.object(forKey: "ramShowMemoryPressure") as? Bool == true)
            assert(defaults.integer(forKey: "ramProcessVisibleRows") == ProcessListLayout.defaultVisibleRows)
            assert(defaults.integer(forKey: "cpuProcessVisibleRows") == 3,
                   "Resetting RAM must not change CPU preferences")
            assert(defaults.object(forKey: "RAM.ram_indicators.visible") as? Bool == false,
                   "The appearance reset must not change the dashboard block visibility")
        }))
        steps.append((0.1, {
            window.close()
            defaults.removePersistentDomain(forName: suite)
            UserDefaults.standard.setVolatileDomain(savedArguments, forName: UserDefaults.argumentDomain)
            print("RAM detail geometry, live preference/style/visibility changes, settings toggle and scoped reset passed in RU/EN/DE")
        }))
        return steps
    }

    @MainActor static func releaseNotesWindowSteps(for delegate: AppDelegate) -> [(Double, @MainActor () -> Void)] {
        var firstWindow: NSWindow?
        var checkFinished = false
        var task: Task<Void, Never>?
        func openNotes() {
            NotificationCenter.default.post(name: .init("VitalsShowReleaseNotes"), object: nil)
        }
        var steps: [(Double, @MainActor () -> Void)] = [
            (0.1, {
                delegate.updateChecker.reset()
                openNotes()
            }),
            (0.2, {
                assert(delegate.releaseNotesWindow == nil, "No release must mean no notes window")
                task = Task {
                    await delegate.updateChecker.checkForUpdates(includePrereleases: false)
                    checkFinished = true
                }
            }),
            (1.0, {
                assert(checkFinished && delegate.updateChecker.availableRelease?.tagName == "999.0.0",
                       "The isolated release fixture must load before opening notes")
                openNotes()
            }),
            (0.3, {
                let window = delegate.releaseNotesWindow!
                assert(window.isVisible && window.styleMask.contains(.resizable))
                assert(window.contentMinSize == NSSize(width: 440, height: 300))
                firstWindow = window
                openNotes()
            }),
            (0.2, {
                assert(delegate.releaseNotesWindow === firstWindow, "Repeated opening must reuse the window")
                delegate.showSetup()
                delegate.setupWindow?.close()
                assert(delegate.setupWindow == nil && delegate.releaseNotesWindow === firstWindow,
                       "Closing setup must not clear the release notes window")
                let window = firstWindow!
                window.makeKeyAndOrderFront(nil)
                let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                    isARepeat: false, keyCode: 53)!
                if !window.performKeyEquivalent(with: escape) { NSApp.sendEvent(escape) }
            }),
            (0.2, {
                assert(delegate.releaseNotesWindow == nil && firstWindow?.isVisible == false,
                       "Escape must close the window and clear its stored reference")
                assert(delegate.updateChecker.availableRelease?.tagName == "999.0.0",
                       "Closing notes must preserve the known update")
                openNotes()
            }),
            (0.2, {
                let window = delegate.releaseNotesWindow!
                assert(window !== firstWindow && window.isVisible, "Closed notes must reopen in a new window")
                window.performClose(nil)
                assert(delegate.releaseNotesWindow == nil)
                assert(delegate.updateChecker.availableRelease?.tagName == "999.0.0")
                firstWindow = nil
                task?.cancel()
                let restored = AppDelegate(workspaceNotificationCenter: NotificationCenter())
                assert(restored.updateChecker.availableRelease?.tagName == "999.0.0",
                       "A fresh app delegate must restore the candidate from persistent preferences")
                assert(restored.updateChecker.availableRelease?.body == "Release notes integration fixture")
                guard case .idle = restored.updateChecker.state else {
                    preconditionFailure("Restoring a cached release must not report a fresh check")
                }
                print("Release notes notification, reuse, Escape, native close and reopen integration checks passed")
            })
        ]
        let panels: [(String, NSPopover, @MainActor () -> Void)] = [
            ("cpu", delegate.popoverCPU, { delegate.toggleCPUPopover() }),
            ("ram", delegate.popoverRAM, { delegate.toggleRAMPopover() }),
            ("gpu", delegate.popoverGPU, { delegate.toggleGPUPopover() })
        ]
        for (name, popover, toggle) in panels {
            steps.append((0.1, {
                overrideDefaults(["panelCompact": true, "panelWidth": 360.0])
                popover.animates = false
                popover.behavior = .applicationDefined
                toggle()
            }))
            steps.append((0.4, {
                assert(popover.isShown)
                let view = popover.contentViewController!.view
                snapshot(view.window!, name: "update-badge-\(name)")
                // Compact header: update, customize and settings controls, followed by 12pt padding.
                let y = view.isFlipped ? view.bounds.minY + 18 : view.bounds.maxY - 18
                click(NSPoint(x: view.bounds.maxX - 58, y: y), in: view)
            }))
            steps.append((0.3, {
                assert(delegate.releaseNotesWindow?.isVisible == true,
                       "The \(name) update button must open release notes")
                assert(!popover.isShown, "Opening release notes must close the metric panel")
                delegate.releaseNotesWindow?.close()
                assert(delegate.updateChecker.availableRelease?.tagName == "999.0.0")
                toggle()
            }))
            steps.append((0.3, {
                let view = popover.contentViewController!.view
                let y = view.isFlipped ? view.bounds.minY + 18 : view.bounds.maxY - 18
                click(NSPoint(x: view.bounds.maxX - 58, y: y), in: view)
            }))
            steps.append((0.3, {
                assert(delegate.releaseNotesWindow?.isVisible == true,
                       "The indicator must still open notes after closing and reopening the panel")
                delegate.releaseNotesWindow?.close()
                delegate.updateChecker.reset()
                toggle()
            }))
            steps.append((0.3, {
                let view = popover.contentViewController!.view
                snapshot(view.window!, name: "update-badge-cleared-\(name)")
                let y = view.isFlipped ? view.bounds.minY + 18 : view.bounds.maxY - 18
                click(NSPoint(x: view.bounds.maxX - 58, y: y), in: view)
            }))
            steps.append((0.2, {
                assert(delegate.releaseNotesWindow == nil, "Cleared updates must not open release notes")
                popover.close()
                task = Task { await delegate.updateChecker.checkForUpdates(includePrereleases: false) }
            }))
        }
        steps.append((0.3, {
            task?.cancel()
            print("CPU/RAM/GPU update indicators open release notes, survive closing and hide after reset")
        }))
        let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
                                styleMask: [.titled], backing: .buffered, defer: false)
        settings.isReleasedWhenClosed = false
        steps.append((0.1, {
            settings.contentViewController = NSHostingController(rootView:
                SettingsView(initialSection: .general)
                    .environmentObject(delegate.langManager)
                    .environmentObject(delegate.updateChecker)
            )
            settings.center()
            settings.makeKeyAndOrderFront(nil)
        }))
        steps.append((0.3, { scrollSettingsToBottom(settings) }))
        steps.append((0.2, {
            snapshot(settings, name: "settings-skip-version")
            // Fixed 720x480 fixture, scrolled to the bottom: the skip row precedes the success date.
            let view = settings.contentView!
            let y = view.isFlipped ? view.bounds.minY + 347 : view.bounds.maxY - 347
            click(NSPoint(x: 300, y: y), in: view)
        }))
        steps.append((0.3, {
            assert(delegate.updateChecker.availableRelease == nil)
            assert(UpdatePreferences().skippedVersion == "999.0.0")
            assert(UpdatePreferences().cachedRelease?.body == "Release notes integration fixture")
            let restored = AppDelegate(workspaceNotificationCenter: NotificationCenter())
            assert(restored.updateChecker.availableRelease == nil,
                   "A fresh delegate must hide the persistently skipped release")
            task = Task {
                await delegate.updateChecker.checkForUpdates(includePrereleases: false, mode: .automatic)
                assert(delegate.updateChecker.availableRelease == nil)
                await delegate.updateChecker.checkForUpdates(includePrereleases: false, mode: .manual)
            }
        }))
        steps.append((0.5, {
            assert(delegate.updateChecker.availableRelease?.tagName == "999.0.0")
            assert(UpdatePreferences().skippedVersion == "999.0.0")
            settings.close()
            // Leave the isolated smoke app ready for another test run.
            UpdatePreferences().skippedVersion = nil
            print("Settings skip button, persistent restore, automatic suppression and manual rediscovery passed")
        }))
        return steps
    }

    @MainActor static func releaseNotesSteps() -> [(Double, @MainActor () -> Void)] {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var steps: [(Double, @MainActor () -> Void)] = []
        let longNotes = """
        ## What's new

        **Improved monitoring** with *clearer preferences* and `inline code`.

        [Release page](https://github.com/gd182/Vitals/releases)

        1. Open settings.
        2. Check for updates.

        ```swift
        let version = "0.2.0"
        ```

        ### Changes

        """ + (1...100).map { "- Change \($0): improved monitoring and update preferences." }
            .joined(separator: "\n")
        let scenarios: [(String, String?)] = [
            ("missing", nil), ("empty", ""), ("whitespace", " \n\t "), ("long", longNotes)
        ]
        var closes = 0
        for language in ["en", "ru", "de"] {
            for theme in ["light", "dark"] {
                for (name, notes) in scenarios {
                    var beforeClose = 0
                    steps.append((0.05, {
                        beforeClose = closes
                        let release = GitHubRelease(tagName: "0.2.0", name: "Vitals 0.2.0",
                            htmlUrl: URL(string: "https://github.com/gd182/Vitals/releases/tag/0.2.0")!,
                            body: notes, isPrerelease: false, isDraft: false)
                        window.contentViewController = NSHostingController(rootView:
                            ReleaseNotesView(release: release, onClose: { closes += 1 })
                                .environment(\.locale, Locale(identifier: language))
                                .preferredColorScheme(theme == "dark" ? .dark : .light)
                        )
                        window.setContentSize(NSSize(width: 440, height: 300))
                        window.center()
                        window.makeKeyAndOrderFront(nil)
                    }))
                    steps.append((0.2, {
                        let view = window.contentView!
                        view.layoutSubtreeIfNeeded()
                        assert(abs(view.bounds.width - 440) < 1 && abs(view.bounds.height - 300) < 1,
                               "Release notes must fit the minimum window size")
                        let scroll = firstScrollView(in: view)!
                        assert(scroll.bounds.height > 0 && scroll.bounds.width > 0,
                               "The description viewport must remain visible")
                        let document = scroll.documentView!
                        if name == "long" {
                            assert(document.bounds.height > scroll.contentView.bounds.height * 2,
                                   "Long notes must scroll instead of expanding the window")
                            scrollSettingsToBottom(window)
                            assert(scroll.contentView.bounds.origin.y > 0,
                                   "The final changes must be reachable by scrolling")
                        }
                    }))
                    steps.append((0.1, {
                        window.displayIfNeeded()
                        if name == "long" || name == "missing" {
                            snapshot(window, name: "release-notes-\(name)-\(language)-\(theme)")
                        }
                        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                            isARepeat: false, keyCode: 53)!
                        if !window.performKeyEquivalent(with: escape) { NSApp.sendEvent(escape) }
                    }))
                    steps.append((0.05, {
                        assert(closes == beforeClose + 1, "Escape must invoke onClose exactly once")
                    }))
                }
            }
        }
        steps.append((0.05, {
            window.close()
            print("Release notes minimum size, long scrolling, empty content and Escape checks passed in RU/EN/DE and both themes")
        }))
        return steps
    }

    @MainActor static func checkGPUStatusGeometry() {
        for language in ["en", "ru", "de"] {
            for state in [ObjCGPUReadState.unavailable, .readFailed, .invalidData] {
                for width: CGFloat in [300, 360, 420] {
                    let chart = HistoryChartView(segments: [], namespace: "gpu-status-test",
                                                 unavailableMessage: state.messageKey)
                        .frame(width: width)
                        .environment(\.locale, Locale(identifier: language))
                    let host = NSHostingView(rootView: chart)
                    let size = host.fittingSize
                    assert(abs(size.width - width) < 1 && (24...80).contains(size.height))
                }
            }
        }
        print("GPU unavailable, failed and invalid chart geometry passed in RU/EN/DE")
    }

    @MainActor static func checkRenderedGap(in view: NSView) {
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        var left = 0, middle = 0, right = 0
        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      color.greenComponent > color.redComponent + 0.15,
                      color.greenComponent > color.blueComponent + 0.15 else { continue }
                let fraction = Double(x) / Double(bitmap.pixelsWide)
                if fraction < 0.3 { left += 1 }
                if fraction > 0.4 && fraction < 0.6 { middle += 1 }
                if fraction > 0.7 { right += 1 }
            }
        }
        assert(left > 5 && right > 5, "Both valid history runs must be rendered")
        assert(middle == 0, "Missing samples must not be connected by a stroke or fill")
        print("Canvas pixel check passed: both history runs visible with an empty gap")
    }

    @MainActor static func checkMetricHelpGeometry() {
        for topic in MetricHelpTopic.allCases {
            for language in ["en", "ru", "de"] {
                for scheme in [ColorScheme.light, .dark] {
                    let view = NSHostingView(rootView:
                        MetricHelpView(topic: topic)
                            .environment(\.locale, Locale(identifier: language))
                            .preferredColorScheme(scheme)
                    )
                    let size = view.fittingSize
                    assert(abs(size.width - 300) < 1 && size.height > 60 && size.height < 400)
                }
            }
        }
        print("RAM/GPU explanation geometry checks passed in RU/EN/DE and both themes")
    }

    @MainActor static func click(_ point: NSPoint, in view: NSView) {
        let window = view.window!
        let location = view.convert(point, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
            NSApp.postEvent(event, atStart: false)
        }
    }

    @MainActor static func helpInteractionSteps(
        for topics: [MetricHelpTopic], in popover: NSPopover, anchor: @escaping () -> NSView
    ) -> [(Double, @MainActor () -> Void)] {
        var steps: [(Double, @MainActor () -> Void)] = []
        for topic in topics {
            var knownWindows = Set<Int>()
            var helpWindow: NSWindow?
            steps.append((0.2, {
                let controller = NSHostingController(rootView:
                    MetricHelpButton(topic: topic).frame(width: 80, height: 80)
                )
                controller.sizingOptions = [.preferredContentSize]
                popover.animates = false
                popover.contentViewController = controller
                let button = anchor()
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            }))
            steps.append((0.2, {
                knownWindows = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
                let view = popover.contentViewController!.view
                click(NSPoint(x: view.bounds.midX, y: view.bounds.midY), in: view)
            }))
            steps.append((0.4, {
                assert(popover.isShown)
                helpWindow = NSApp.windows.first { $0.isVisible && !knownWindows.contains($0.windowNumber) }
                guard let window = helpWindow else { fatalError("Help did not open for \(topic.titleKey)") }
                snapshot(window, name: "help-\(topic.titleKey)")
                // AppKit's popover chrome surrounds the 300-point SwiftUI content.
                let bounds = window.contentView!.bounds
                assert(bounds.width >= 300 && bounds.width <= 340 && bounds.height < 400)
                if topic == .memoryPressure || topic == .gpuNeuralEngine {
                    let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                        isARepeat: false, keyCode: 53)!
                    if !window.performKeyEquivalent(with: escape) { NSApp.sendEvent(escape) }
                } else {
                    let view = window.contentView!
                    let inset = (view.bounds.width - 300) / 2 + 28
                    let y = view.isFlipped ? view.bounds.minY + inset : view.bounds.maxY - inset
                    click(NSPoint(x: view.bounds.maxX - inset, y: y), in: view)
                }
            }))
            steps.append((0.3, {
                assert(helpWindow?.isVisible == false)
                assert(popover.isShown, "Closing an explanation must not close its parent panel")
                popover.close()
                popover.contentViewController = nil
            }))
        }
        return steps
    }

    @MainActor static func checkProcessListGeometry() {
        let processes = (1...10).map { index in
            ProcessUsage(id: Int32(index), name: "A long process name \(index)", value: Double(index))
        }
        for visibleRows in [3, 5, 10, 0, 99] {
            for width: CGFloat in [328, 336, 388, 396] {
                for language in ["en", "ru", "de"] {
                    let scenarios: [(ProcessListState, [ProcessUsage])] = [
                        (.inactive, []), (.loading, []), (.ready, []),
                        (.ready, Array(processes.prefix(1))),
                        (.ready, Array(processes.prefix(3))), (.ready, processes)
                    ]
                    var heights: [CGFloat] = []
                    for (state, entries) in scenarios {
                        let view = NSHostingView(rootView:
                            ProcessListView(state: state, processes: entries, visibleRows: visibleRows) { _ in "999.99 GB" }
                                .frame(width: width)
                                .environment(\.locale, Locale(identifier: language))
                        )
                        let size = view.fittingSize
                        assert(abs(size.width - width) < 1)
                        assert(size.height >= 0 && size.height < 300)
                        heights.append(size.height)
                    }
                    assert(heights[0] < 1)
                    assert(heights.dropFirst().allSatisfy { $0 > 0 })
                    let rows = ProcessListLayout.validatedVisibleRows(visibleRows)
                    assert(heights[1] < heights[5] && heights[2] < heights[5])
                    assert(abs(heights[3] - ProcessRow.height) < 1)
                    assert(abs(heights[4] - (3 * ProcessRow.height + 2 * 4)) < 1)
                    assert(abs(heights[5] - (CGFloat(rows) * ProcessRow.height + CGFloat(rows - 1) * 4)) < 1)
                }
            }
        }
        print("Dynamic process list loading, empty, short and capped geometry checks passed")
    }

    @MainActor static func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView { return scrollView }
        for child in view.subviews {
            if let scrollView = firstScrollView(in: child) { return scrollView }
        }
        return nil
    }

    @MainActor static func overrideDefaults(_ values: [String: Any]) {
        var domain = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        domain.merge(values) { _, new in new }
        UserDefaults.standard.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
    }

    @MainActor static func scrollSettingsToBottom(_ window: NSWindow) {
        guard let view = window.contentView,
              let scroll = firstScrollView(in: view),
              let document = scroll.documentView else {
            preconditionFailure("Expected scrollable settings")
        }
        let y = document.isFlipped
            ? max(document.bounds.minY, document.bounds.maxY - scroll.contentView.bounds.height)
            : document.bounds.minY
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    @MainActor static func snapshot(_ window: NSWindow, name: String) {
        guard let view = window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            assertionFailure("Snapshot unavailable")
            return
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let path = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("vitals-\(name).png")
        try! bitmap.representation(using: .png, properties: [:])!.write(to: path)
        print("UI snapshot: \(path.path)")
    }

    @MainActor static func schedule(_ steps: [(Double, @MainActor () -> Void)]) {
        guard let first = steps.first else {
            print("Popover open, close, reopen and teardown checks passed")
            NSApp.terminate(nil)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + first.0) {
            first.1()
            schedule(Array(steps.dropFirst()))
        }
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--indicator-colors-only") {
            schedule(indicatorColorSteps())
            app.run()
            return
        }
        if CommandLine.arguments.contains("--ram-details-only") {
            schedule(ramDetailsLayoutSteps())
            app.run()
            return
        }
        if CommandLine.arguments.contains("--release-notes-only") {
            schedule(releaseNotesSteps())
            app.run()
            return
        }
        URLProtocol.registerClass(ReleaseNotesURLProtocol.self)
        if CommandLine.arguments.contains("--release-notes-window-only") {
            overrideDefaults(["automaticUpdateChecks": false, "hasCompletedSetup": true])
            let delegate = AppDelegate(workspaceNotificationCenter: NotificationCenter())
            delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification, object: app))
            schedule(releaseNotesWindowSteps(for: delegate))
            app.run()
            return
        }
        checkProcessListGeometry()
        checkMetricHelpGeometry()
        checkGPUStatusGeometry()
        let workspaceEvents = NotificationCenter()
        let delegate = AppDelegate(workspaceNotificationCenter: workspaceEvents)
        overrideDefaults(["panelWidth": 360.0, "processUpdateInterval": 0.5, "panelCompact": true, "panelSectionTitles": true,
                         "cpuProcessVisibleRows": 5, "ramProcessVisibleRows": 5])
        for (module, ids) in [
            "CPU": ["cpu_indicators", "cpu_details", "cpu_chart", "cpu_processes"],
            "RAM": ["ram_indicators", "ram_details", "ram_chart", "ram_processes"],
            "GPU": ["gpu_indicators", "gpu_details", "gpu_chart_utl", "gpu_chart_render", "gpu_chart_tiler", "gpu_chart_ane"]
        ] {
            overrideDefaults(["\(module).order": ids])
            for id in ids { overrideDefaults(["\(module).\(id).visible": true]) }
        }
        // Initialize the accessory delegate explicitly: headless/programmatic launch
        // can delay AppKit's launch callback past the first scheduled assertion.
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification, object: app))
        var steps: [(Double, @MainActor () -> Void)] = [(0.3, {
            assert(delegate.statusItemCPU != nil)
            assert(delegate.statusItemCPU?.length == 36)
            assert(delegate.statusItemRAM?.length == 36 && delegate.statusItemGPU?.length == 36)
            assert(delegate.setupWindow != nil)
            delegate.setupWindow?.close()
            assert(delegate.setupWindow == nil)
            assert(!UserDefaults.standard.bool(forKey: "hasCompletedSetup"))
            // Set behavior after applicationDidFinishLaunching has configured the popovers.
            delegate.popoverCPU.behavior = .applicationDefined
            delegate.popoverRAM.behavior = .applicationDefined
            delegate.popoverGPU.behavior = .applicationDefined
            // Animation completion depends on the host desktop's presentation cycle.
            delegate.popoverCPU.animates = false
            delegate.popoverRAM.animates = false
            delegate.popoverGPU.animates = false
        })]
        let resizePopover = NSPopover()
        resizePopover.behavior = .applicationDefined
        let resizeAnimator = PopoverResizeAnimator(popover: resizePopover, reduceMotion: { false })
        let resizeProbe = ProcessResizeProbe()
        var resizeFrames: [NSRect] = []
        var resizeSamplingTask: Task<Void, Never>?
        var resizeInitialSize = NSSize.zero
        for format in ["99.9%", "999.9 GB"] {
            steps.append((0.3, {
                resizeProbe.state = .loading
                resizeProbe.processes = []
                resizePopover.animates = false
                let controller = NSHostingController(rootView:
                    ProcessResizeProbeView(probe: resizeProbe, format: { _ in format }) { size in
                        resizeAnimator.resize(to: size)
                    }
                )
                controller.sizingOptions = []
                resizePopover.contentViewController = controller
                let button = delegate.statusItemCPU!.button!
                resizePopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            }))
            steps.append((0.3, {
                assert(resizePopover.isShown)
                resizeInitialSize = resizePopover.contentSize
                resizeFrames = [resizePopover.contentViewController!.view.window!.frame]
                snapshot(resizePopover.contentViewController!.view.window!, name: "process-resize-loading")
                resizePopover.animates = true
                resizeSamplingTask = Task { @MainActor in
                    while !Task.isCancelled {
                        if let frame = resizePopover.contentViewController?.view.window?.frame {
                            resizeFrames.append(frame)
                        }
                        try? await Task.sleep(for: .milliseconds(8))
                    }
                }
                resizeProbe.processes = (1...10).map {
                    ProcessUsage(id: Int32($0), name: "Process \($0)", value: Double($0))
                }
                resizeProbe.state = .ready
            }))
            steps.append((0.6, {
                resizeSamplingTask?.cancel()
                resizeSamplingTask = nil
                assert(resizePopover.contentSize.height > resizeInitialSize.height + 50)
                assert(abs(resizePopover.contentSize.width - resizeInitialSize.width) < 1)
                let initialFrame = resizeFrames[0]
                assert(resizeFrames.allSatisfy { abs($0.maxY - initialFrame.maxY) < 2 },
                       "Process popover moved its top edge during expansion")
                let finalHeight = resizeFrames.last!.height
                let intermediate = resizeFrames.filter {
                    $0.height > initialFrame.height + 1 && $0.height < finalHeight - 1
                }.count
                assert(intermediate >= 3, "Expected actual intermediate window sizes, not a single resize")
                assert(zip(resizeFrames, resizeFrames.dropFirst()).allSatisfy { $1.height >= $0.height - 1 },
                       "Process popover changed direction during expansion")
                assert(!resizeAnimator.isAnimating)
                print("Process popover controlled expansion (\(format)): \(intermediate) intermediate sizes; top edge stable")
                snapshot(resizePopover.contentViewController!.view.window!, name: "process-resize-ready")
                let scrollView = firstScrollView(in: resizePopover.contentViewController!.view)!
                let document = scrollView.documentView!
                assert(document.bounds.height > scrollView.contentView.bounds.height + 50,
                       "The remaining process rows must be scrollable, not discarded")
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: document.bounds.maxY - scrollView.contentView.bounds.height))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                assert(scrollView.contentView.bounds.minY > 0)
                snapshot(resizePopover.contentViewController!.view.window!, name: "process-list-scrolled")
                resizeAnimator.cancel()
                resizePopover.animates = false
                resizePopover.close()
                resizePopover.contentViewController = nil
            }))
        }
        let helpPopover = NSPopover()
        helpPopover.behavior = .applicationDefined
        steps += helpInteractionSteps(for: MetricHelpTopic.allCases, in: helpPopover,
                                      anchor: { delegate.statusItemGPU!.button! })
        let gapPopover = NSPopover()
        gapPopover.behavior = .applicationDefined
        steps.append((0.2, {
            let defaults = UserDefaults(suiteName: "VitalsTests.GPUGap.\(UUID())")!
            defaults.setVolatileDomain(["panelCompact": false, "chartFill": true,
                                       "usageColorNormal": 0x00FF00], forName: UserDefaults.argumentDomain)
            var history = HistoryData()
            for value in [Float?(40), 40, nil, nil, nil, 40, 40] { history.append(value) }
            let chart = HistoryChartView(segments: history.segments(warning: 50, critical: 80),
                                         namespace: "gpu-gap-test")
                .frame(width: 300).background(Color.white).defaultAppStorage(defaults)
            gapPopover.contentViewController = NSHostingController(rootView: chart)
            gapPopover.animates = false
            let anchor = delegate.statusItemGPU!.button!
            gapPopover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        }))
        steps.append((0.4, {
            checkRenderedGap(in: gapPopover.contentViewController!.view)
            snapshot(gapPopover.contentViewController!.view.window!, name: "gpu-history-gap")
            gapPopover.close()
            gapPopover.contentViewController = nil
        }))
        for state in [ObjCGPUReadState.unavailable, .readFailed, .invalidData] {
            steps.append((0.2, {
                let chart = VStack(spacing: 12) {
                    CircularIndicator(value: nil, text: "N/A", label: "gpu_label_util")
                    HistoryChartView(segments: [], namespace: "gpu-unavailable-test",
                                     unavailableMessage: state.messageKey)
                }
                .padding(12).frame(width: 300).background(Color.white)
                .environment(\.locale, Locale(identifier: "ru")).preferredColorScheme(.light)
                gapPopover.contentViewController = NSHostingController(rootView: chart)
                let anchor = delegate.statusItemGPU!.button!
                gapPopover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            }))
            steps.append((0.3, {
                snapshot(gapPopover.contentViewController!.view.window!, name: "gpu-\(state.messageKey)")
                gapPopover.close()
                gapPopover.contentViewController = nil
            }))
        }
        for _ in 0..<3 {
            steps.append((0.3, { delegate.toggleCPUPopover() }))
            steps.append((0.7, {
                assert(delegate.popoverCPU.isShown)
                snapshot(delegate.popoverCPU.contentViewController!.view.window!, name: "panel-cpu")
                assert(delegate.vm.isMonitoringProcessesCPU && delegate.vm.isMonitoringTemperature)
                // Direct close invokes the same delegate path used by an outside click.
                delegate.popoverCPU.close()
            }))
            steps.append((0.5, {
                assert(delegate.popoverCPU.contentViewController == nil)
                assert(!delegate.vm.isMonitoringProcessesCPU && !delegate.vm.isMonitoringTemperature)
                assert(delegate.vm.topProcessesByCPU.isEmpty)
            }))
        }
        steps.append((0.3, { delegate.toggleCPUPopover() }))
        steps.append((0.5, {
            assert(delegate.popoverCPU.isShown)
            delegate.toggleRAMPopover()
        }))
        steps.append((0.7, {
            assert(!delegate.popoverCPU.isShown && delegate.popoverCPU.contentViewController == nil)
            assert(delegate.vm.isMonitoringProcessesRAM)
            snapshot(delegate.popoverRAM.contentViewController!.view.window!, name: "panel-ram")
            workspaceEvents.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        }))
        steps.append((0.5, {
            assert(delegate.popoverRAM.contentViewController == nil)
            assert(!delegate.vm.isMonitoringProcessesRAM)
            delegate.toggleGPUPopover()
        }))
        steps.append((0.5, {
            assert(delegate.popoverGPU.isShown)
            snapshot(delegate.popoverGPU.contentViewController!.view.window!, name: "panel-gpu")
            assert(delegate.popoverGPU.contentViewController!.view.bounds.height <= 600)
        }))
        steps.append((0.2, { overrideDefaults(["panelSectionTitles": false]) }))
        steps.append((0.3, {
            snapshot(delegate.popoverGPU.contentViewController!.view.window!, name: "gpu-help-without-titles")
        }))
        steps.append((0.2, {
            overrideDefaults(["panelSectionTitles": true])
            overrideDefaults(["panelWidth": 420.0, "appearance": "light"])
        }))
        steps.append((0.4, {
            assert(delegate.popoverGPU.contentViewController!.view.bounds.width == 420)
            snapshot(delegate.popoverGPU.contentViewController!.view.window!, name: "panel-gpu-wide")
            overrideDefaults(["panelWidth": 360.0, "appearance": "system"])
            delegate.popoverGPU.close()
        }))
        steps.append((0.3, {
            overrideDefaults(["usageColorNormal": 0x007AFF, "usageColorWarning": 0xFF9500, "usageColorCritical": 0xFF2D55])
            delegate.toggleCPUPopover()
        }))
        steps.append((1.2, {
            let view = delegate.popoverCPU.contentViewController!.view
            assert(view.bounds.height > 0)
            assert(view.bounds.height <= 600)
            assert(abs(view.bounds.height - delegate.popoverCPU.contentSize.height) < 1)
            snapshot(delegate.popoverCPU.contentViewController!.view.window!, name: "panel-custom-colors")
            delegate.popoverCPU.close()
        }))
        steps.append((0.5, { assert(delegate.popoverGPU.contentViewController == nil) }))
        steps.append((0.2, { delegate.toggleCPUPopover() }))
        steps.append((0.5, {
            assert(delegate.popoverCPU.isShown)
            let otherApp = NSWorkspace.shared.runningApplications.first {
                $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
            }!
            workspaceEvents.post(name: NSWorkspace.didActivateApplicationNotification,
                object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: otherApp])
        }))
        steps.append((0.3, {
            assert(!delegate.popoverCPU.isShown && delegate.popoverCPU.contentViewController == nil)
            assert(!delegate.vm.isMonitoringProcessesCPU && !delegate.vm.isMonitoringTemperature)
        }))
        steps.append((0.2, { delegate.toggleGPUPopover() }))
        steps.append((0.5, {
            assert(delegate.popoverGPU.isShown)
            workspaceEvents.post(name: NSWorkspace.didActivateApplicationNotification,
                object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
            let panel = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: panel)
        }))
        steps.append((0.3, {
            assert(delegate.popoverGPU.isShown)
            delegate.showSetup()
        }))
        steps.append((0.3, {
            assert(!delegate.popoverGPU.isShown && delegate.popoverGPU.contentViewController == nil)
            delegate.setupWindow?.close()
        }))
        steps.append((0.2, {
            overrideDefaults(["menuBarRAM": false, "menuBarGPU": false])
        }))
        steps.append((0.3, {
            assert(delegate.statusItemCPU != nil)
            assert(delegate.statusItemRAM == nil && delegate.statusItemGPU == nil)
            overrideDefaults(["menuBarCPU": false])
        }))
        steps.append((0.3, {
            assert(delegate.statusItemCPU != nil)
            overrideDefaults(["menuBarCPU": true, "menuBarRAM": true, "menuBarGPU": true])
            delegate.showSetup()
        }))
        steps.append((0.5, {
            assert(delegate.statusItemRAM != nil && delegate.statusItemGPU != nil)
            assert(delegate.setupWindow != nil)
            snapshot(delegate.setupWindow!, name: "setup")
            delegate.setupWindow?.close()
            assert(delegate.setupWindow == nil)
            delegate.showSetup()
        }))
        steps.append((0.3, {
            assert(delegate.setupWindow != nil)
            delegate.setupWindow?.close()
        }))
        let settingsWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
                                      styleMask: [.titled], backing: .buffered, defer: false)
        settingsWindow.isReleasedWhenClosed = false
        for theme in ["light", "dark"] {
            for language in ["en", "ru", "de"] {
                for section in SettingsView.Section.allCases {
                    steps.append((0.1, {
                        settingsWindow.contentViewController = NSHostingController(rootView:
                            SettingsView(initialSection: section)
                                .environmentObject(delegate.langManager)
                                .environmentObject(delegate.updateChecker)
                                .environment(\.locale, Locale(identifier: language))
                                .preferredColorScheme(theme == "dark" ? .dark : .light)
                        )
                        settingsWindow.center()
                        settingsWindow.makeKeyAndOrderFront(nil)
                    }))
                    steps.append((0.3, {
                        snapshot(settingsWindow, name: "settings-\(section.rawValue)-\(language)-\(theme)")
                    }))
                }
            }
        }
        let knownSuccess = Date(timeIntervalSince1970: 1_700_000_000)
        let failedChecker = UpdateChecker(currentVersion: "0.1.0", fetchReleases: {
            throw URLError(.notConnectedToInternet)
        })
        for theme in ["light", "dark"] {
            for language in ["en", "ru", "de"] {
                for hasDate in [false, true] {
                    steps.append((0.1, {
                        overrideDefaults(["lastSuccessfulUpdateCheck": hasDate ? knownSuccess : "invalid" as Any])
                        assert(UpdatePreferences().lastSuccessfulCheck == (hasDate ? knownSuccess : nil))
                        settingsWindow.contentViewController = NSHostingController(rootView:
                            SettingsView(initialSection: .general)
                                .environmentObject(delegate.langManager)
                                .environmentObject(delegate.updateChecker)
                                .environment(\.locale, Locale(identifier: language))
                                .preferredColorScheme(theme == "dark" ? .dark : .light)
                        )
                        settingsWindow.makeKeyAndOrderFront(nil)
                    }))
                    steps.append((0.3, {
                        scrollSettingsToBottom(settingsWindow)
                    }))
                    steps.append((0.1, {
                        snapshot(settingsWindow, name: "update-date-\(hasDate ? "saved" : "empty")-\(language)-\(theme)")
                    }))
                }
            }
        }
        steps.append((0.1, {
            settingsWindow.contentViewController = NSHostingController(rootView:
                SettingsView(initialSection: .general)
                    .environmentObject(delegate.langManager)
                    .environmentObject(failedChecker)
                    .environment(\.locale, Locale(identifier: "ru"))
            )
            Task { await failedChecker.checkForUpdates(includePrereleases: false) }
        }))
        steps.append((0.4, {
            guard case .failed = failedChecker.state else { fatalError("Expected failed check") }
            assert(UpdatePreferences().lastSuccessfulCheck == knownSuccess)
            scrollSettingsToBottom(settingsWindow)
        }))
        steps.append((0.1, {
            snapshot(settingsWindow, name: "update-date-preserved-after-failure")
            print("Settings date and empty states rendered in RU/EN/DE and both themes; failure preserves success date")
            settingsWindow.close()
        }))
        for theme in ["light", "dark"] {
            for language in ["en", "ru", "de"] {
                for interval in UpdateCheckInterval.allCases {
                    steps.append((0.1, {
                        overrideDefaults(["automaticUpdateChecks": true,
                                          "lastAutomaticUpdateAttempt": Date(),
                                          "automaticUpdateCheckInterval": interval.rawValue])
                        settingsWindow.contentViewController = NSHostingController(rootView:
                            SettingsView(initialSection: .general)
                                .environmentObject(delegate.langManager)
                                .environmentObject(delegate.updateChecker)
                                .environment(\.locale, Locale(identifier: language))
                                .preferredColorScheme(theme == "dark" ? .dark : .light)
                        )
                        settingsWindow.makeKeyAndOrderFront(nil)
                    }))
                    steps.append((0.3, { scrollSettingsToBottom(settingsWindow) }))
                    steps.append((0.1, {
                        assert(UpdatePreferences().checkInterval == interval)
                        assert(!delegate.updateChecker.isChecking)
                        snapshot(settingsWindow, name: "update-interval-\(interval.rawValue)-\(language)-\(theme)")
                    }))
                }
            }
        }
        for raw in [21600.5, 3.5] {
            steps.append((0.1, {
                overrideDefaults(["automaticUpdateChecks": false])
                // Launch arguments override persistent values, so corrupt the isolated app domain instead.
                var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
                arguments.removeValue(forKey: "automaticUpdateCheckInterval")
                UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
                UserDefaults.standard.set(raw, forKey: "automaticUpdateCheckInterval")
                settingsWindow.contentViewController = NSHostingController(rootView:
                    SettingsView(initialSection: .general)
                        .environmentObject(delegate.langManager)
                        .environmentObject(delegate.updateChecker)
                        .environment(\.locale, Locale(identifier: "ru"))
                )
                settingsWindow.makeKeyAndOrderFront(nil)
            }))
            steps.append((0.3, {
                assert(UpdatePreferences().checkInterval == .daily)
                assert(!UpdatePreferences().automaticChecksEnabled)
                assert(UserDefaults.standard.object(forKey: "automaticUpdateCheckInterval") as? Int == 86400)
                scrollSettingsToBottom(settingsWindow)
            }))
            steps.append((0.1, {
                snapshot(settingsWindow, name: "update-interval-normalized-\(raw)")
            }))
        }
        steps.append((0.1, {
            overrideDefaults(["automaticUpdateChecks": false, "automaticUpdateCheckInterval": 86400])
            settingsWindow.close()
            print("Daily/weekly/monthly settings rendered in RU/EN/DE; invalid values normalized without enabling checks")
        }))
        for tab in [1, 2] {
            steps.append((0.1, {
                settingsWindow.contentViewController = NSHostingController(rootView:
                    SettingsView(initialSection: .appearance, appearanceTab: tab)
                        .environmentObject(delegate.langManager)
                        .environmentObject(delegate.updateChecker)
                        .environment(\.locale, Locale(identifier: "ru"))
                )
                settingsWindow.makeKeyAndOrderFront(nil)
            }))
            steps.append((0.3, { snapshot(settingsWindow, name: "appearance-tab-\(tab)") }))
        }
        steps.append((0.1, { settingsWindow.close() }))
        steps.append(contentsOf: releaseNotesWindowSteps(for: delegate))
        steps.append(contentsOf: releaseNotesSteps())
        steps.append(contentsOf: ramDetailsLayoutSteps())
        steps.append(contentsOf: indicatorColorSteps())
        schedule(steps)
        app.run()
    }
}
