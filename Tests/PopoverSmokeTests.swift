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
    @MainActor static func pressControl(_ identifier: String, in object: Any, matchingParent: Bool = false) -> Bool {
        guard let element = object as? any NSAccessibilityProtocol else { return false }
        let matching = matchingParent || element.accessibilityIdentifier() == identifier
        if matching && element.accessibilityPerformPress() { return true }
        return (element.accessibilityChildren() ?? []).contains { pressControl(identifier, in: $0, matchingParent: matching) }
    }

    @MainActor static func blockSettingsSteps() -> [(Double, @MainActor () -> Void)] {
        let suite = "VitalsSmoke.BlockSettings.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let vm = SystemViewModel(defaults: defaults)
        let checker = UpdateChecker(currentVersion: "0.1.0", fetchReleases: { [] })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 200),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var savedArguments: [String: Any] = [:]
        var visibleWindows = Set<Int>()
        var settingsWindow: NSWindow?
        @MainActor func clickFromTop(x: CGFloat, y: CGFloat) {
            let view = window.contentView!
            click(NSPoint(x: x, y: view.isFlipped ? view.bounds.minY + y : view.bounds.maxY - y), in: view)
        }
        var steps: [(Double, @MainActor () -> Void)] = [(0.1, {
            savedArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            UserDefaults.standard.setVolatileDomain(savedArguments.filter {
                !["panelWidth", "panelCompact", "panelSectionTitles", "cpuIndicatorStyle", "ramIndicatorStyle",
                  "gpuIndicatorStyle", "indicatorColorMode", "syncIndicatorColors"].contains($0.key)
            }, forName: UserDefaults.argumentDomain)
            defaults.set(360, forKey: "panelWidth")
            defaults.set(true, forKey: "panelCompact")
        })]
        let modules: [(String, [DashboardBlock])] = [("CPU", CPUView().blocks), ("RAM", RAMView().blocks), ("GPU", GPUView().blocks), ("ANE", ANEView(model: vm.ane).blocks)]
        for (module, blocks) in modules {
            let cases = blocks.filter(\.hasSettings).flatMap { block in
                block.id.hasSuffix("indicators") ? [(block, false), (block, true)] : [(block, false)]
            }
            for (block, independent) in cases {
                let isIndicator = block.id.hasSuffix("indicators")
                steps.append((0.1, {
                    defaults.set("value", forKey: "cpuIndicatorStyle")
                    defaults.set("value", forKey: "ramIndicatorStyle")
                    defaults.set("value", forKey: "gpuIndicatorStyle")
                    defaults.set("accent", forKey: "indicatorColorMode")
                    defaults.set(!independent, forKey: "syncIndicatorColors")
                    for metric in IndicatorMetric.allCases {
                        defaults.set("accent", forKey: "\(metric.namespace).colorMode")
                    }
                    let config = DashboardConfig(namespace: module, defaults: defaults)
                    config.reconcile(ids: [block.id])
                    window.contentViewController = NSHostingController(rootView:
                        DashboardView(blocks: [block], config: config)
                            .environmentObject(vm).environmentObject(checker)
                            .defaultAppStorage(defaults)
                            .environment(\.locale, Locale(identifier: "ru"))
                    )
                    window.setContentSize(NSSize(width: 360, height: 200))
                    window.center()
                    window.makeKeyAndOrderFront(nil)
                }))
                steps.append((0.2, {
                    window.setContentSize(window.contentViewController!.view.fittingSize)
                    visibleWindows = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
                    clickFromTop(x: 340, y: 50)
                }))
                steps.append((0.2, {
                    assert(!NSApp.windows.contains { $0.isVisible && !visibleWindows.contains($0.windowNumber) },
                           "Block settings must be absent outside customization mode")
                    clickFromTop(x: 320, y: 18)
                }))
                steps.append((0.2, {
                    window.setContentSize(window.contentViewController!.view.fittingSize)
                    snapshot(window, name: "block-edit-\(block.id)")
                    clickFromTop(x: 340, y: 50)
                }))
                steps.append((0.3, {
                    settingsWindow = NSApp.windows.first { $0.isVisible && !visibleWindows.contains($0.windowNumber) }
                    assert(settingsWindow != nil, "Customization gear must open settings for \(block.id)")
                    snapshot(settingsWindow!, name: "block-settings-\(block.id)\(independent ? "-independent" : "")")
                    if isIndicator {
                        let view = settingsWindow!.contentView!
                        // Include the native popover's inset around the 320-point settings content.
                        click(NSPoint(x: 52, y: view.isFlipped ? view.bounds.maxY - 40 : view.bounds.minY + 40), in: view)
                    }
                }))
                steps.append((0.2, {
                    if isIndicator {
                        assert(defaults.string(forKey: "\(module.lowercased())IndicatorStyle") == "ring",
                               "Local indicator reset must update the same preferences as general settings")
                        for other in ["CPU", "RAM", "GPU"] where other != module {
                            assert(defaults.string(forKey: "\(other.lowercased())IndicatorStyle") == "value")
                        }
                        if independent {
                            for metric in IndicatorMetric.allCases {
                                let belongsToModule = metric.namespace.hasPrefix("indicator_\(module.lowercased())")
                                assert(defaults.string(forKey: "\(metric.namespace).colorMode") == (belongsToModule ? "thresholds" : "accent"))
                            }
                        }
                    }
                    settingsWindow?.close()
                    settingsWindow = nil
                    clickFromTop(x: 320, y: 18)
                }))
                steps.append((0.2, {
                    window.close()
                }))
            }
        }
        steps.append((0.1, {
            defaults.removePersistentDomain(forName: suite)
            UserDefaults.standard.setVolatileDomain(savedArguments, forName: UserDefaults.argumentDomain)
            print("CPU/RAM/GPU/ANE indicator and chart settings open only in customization; local indicator resets share preferences")
        }))
        return steps
    }

    @MainActor static func appearanceControlsSteps() -> [(Double, @MainActor () -> Void)] {
        let suite = "VitalsSmoke.AppearanceControls.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 100),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var savedArguments: [String: Any] = [:]
        var selectedColor = Color.red
        var activeWell: AnchoredColorWell?
        var steps: [(Double, @MainActor () -> Void)] = [(0.1, {
            savedArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            UserDefaults.standard.setVolatileDomain(savedArguments.filter {
                !$0.key.hasPrefix("chart_scale_probe.") && !$0.key.hasPrefix("indicator_")
                    && !["panelCompact", "syncIndicatorColors", "indicatorColorMode", "usageColorNormal"].contains($0.key)
            }, forName: UserDefaults.argumentDomain)
            defaults.set(false, forKey: "panelCompact")
            defaults.set(80, forKey: "chart_scale_probe.height")
            for compact in [true, false] {
                defaults.set(compact, forKey: "panelCompact")
                for scale in [true, false] {
                    for grid in [true, false] {
                        defaults.set(scale, forKey: "chart_scale_probe.showScale")
                        defaults.set(grid, forKey: "chart_scale_probe.showGrid")
                        for width: CGFloat in [300, 360, 420] {
                            let view = NSHostingView(rootView:
                                HistoryChartView(segments: [], namespace: "chart_scale_probe")
                                    .frame(width: width).defaultAppStorage(defaults)
                            )
                            let size = view.fittingSize
                            assert(abs(size.width - width) < 1 && size.height == (compact ? 48 : 80))
                        }
                    }
                }
            }
            defaults.set(false, forKey: "panelCompact")
            defaults.set(true, forKey: "chart_scale_probe.showScale")
        })]
        for grid in [true, false] {
            steps.append((0.1, {
                defaults.set(grid, forKey: "chart_scale_probe.showGrid")
                window.contentViewController = NSHostingController(rootView:
                    HistoryChartView(segments: [], namespace: "chart_scale_probe")
                        .padding(10).frame(width: 360, height: 100).background(Color.black)
                        .preferredColorScheme(.dark).defaultAppStorage(defaults)
                )
                window.setContentSize(NSSize(width: 360, height: 100))
                window.makeKeyAndOrderFront(nil)
            }))
            steps.append((0.2, {
                let view = window.contentView!
                let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: bitmap)
                var visiblePixels = 0
                for x in (bitmap.pixelsWide / 2)..<(bitmap.pixelsWide - 25) {
                    for y in 0..<bitmap.pixelsHigh {
                        if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                           color.redComponent > 0.015 { visiblePixels += 1 }
                    }
                }
                assert(grid ? visiblePixels > 20 : visiblePixels == 0,
                       "Grid must render across the plot and disappear when disabled")
                snapshot(window, name: "chart-grid-\(grid)")
            }))
        }
        steps.append((0.1, {
            defaults.set(false, forKey: "syncIndicatorColors")
            defaults.set("accent", forKey: "indicator_cpuTemperature.colorMode")
            defaults.set("thresholds", forKey: "indicator_cpuUsage.colorMode")
            defaults.set(0x00FF00, forKey: "usageColorNormal")
            window.contentViewController = NSHostingController(rootView:
                HStack(spacing: 40) {
                    CircularIndicator(value: 20, text: "20%", label: "cpu_temperature", metric: .cpuTemperature)
                    CircularIndicator(value: 20, text: "20%", label: "CPU", metric: .cpuUsage)
                }
                .padding(10).frame(width: 360, height: 100).background(Color.black)
                .preferredColorScheme(.dark).defaultAppStorage(defaults)
                .accentColor(Color(red: 0.8, green: 0, blue: 1))
            )
            window.setContentSize(NSSize(width: 360, height: 100))
        }))
        for (index, synchronized) in [false, true, false].enumerated() {
            steps.append((0.2, {
                defaults.set("accent", forKey: "indicatorColorMode")
                UsageColorPreferences(group: .indicators, namespace: IndicatorMetric.cpuTemperature.namespace,
                                      store: defaults).synchronizationBinding.wrappedValue = synchronized
            }))
            steps.append((0.2, {
                let view = window.contentView!
                let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: bitmap)
                var green = 0, magenta = 0
                for x in 0..<bitmap.pixelsWide {
                    for y in 0..<bitmap.pixelsHigh {
                        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                        if color.greenComponent > color.redComponent + 0.3 && color.greenComponent > color.blueComponent + 0.3 {
                            green += 1
                        }
                        if color.redComponent > color.greenComponent + 0.3 && color.blueComponent > color.greenComponent + 0.3 {
                            magenta += 1
                        }
                    }
                }
                assert(magenta > 30 && (index == 0 ? green > 30 : green == 0),
                       "Already open indicators must keep their displayed colors when sync is disabled")
            }))
        }
        steps.append((0.1, {
            window.contentViewController = NSHostingController(rootView:
                AnchoredColorPicker("usage_normal", selection: Binding(
                    get: { selectedColor }, set: { selectedColor = $0 }
                )).padding(20).frame(width: 320).background(Color(nsColor: .windowBackgroundColor))
            )
            window.setContentSize(NSSize(width: 320, height: 80))
            window.center()
            window.makeKeyAndOrderFront(nil)
        }))
        steps.append((0.2, {
            @MainActor func findWell(_ view: NSView) -> AnchoredColorWell? {
                if let well = view as? AnchoredColorWell { return well }
                return view.subviews.lazy.compactMap { findWell($0) }.first
            }
            let well = findWell(window.contentView!)!
            activeWell = well
            click(NSPoint(x: well.bounds.midX, y: well.bounds.midY), in: well)
        }))
        steps.append((0.3, {
            let well = activeWell!
            let panel = NSColorPanel.shared
            assert(panel.isVisible && well.isActive && !panel.showsAlpha)
            let anchor = window.convertToScreen(well.convert(well.bounds, to: nil))
            let expected = ColorPanelPlacement.origin(anchor: anchor, panel: panel.frame.size,
                                                       visible: window.screen!.visibleFrame)
            assert(abs(panel.frame.minX - expected.x) < 2 && abs(panel.frame.minY - expected.y) < 2)
            well.color = .blue
            well.sendAction(well.action, to: well.target)
            assert(UsagePalette.encode(selectedColor) == 0x0000FF)
            click(NSPoint(x: well.bounds.midX, y: well.bounds.midY), in: well)
        }))
        steps.append((0.2, {
            let well = activeWell!
            assert(!NSColorPanel.shared.isVisible && !well.isActive,
                   "A second click on the active color well must hide the palette")
            click(NSPoint(x: well.bounds.midX, y: well.bounds.midY), in: well)
        }))
        steps.append((0.2, {
            let well = activeWell!
            assert(NSColorPanel.shared.isVisible && well.isActive && !NSColorPanel.shared.showsAlpha,
                   "Reopening the palette must not reintroduce alpha controls")
            well.performClick(nil)
            assert(!NSColorPanel.shared.isVisible && !well.isActive)
            NSColorPanel.shared.close()
            window.close()
            defaults.removePersistentDomain(forName: suite)
            UserDefaults.standard.setVolatileDomain(savedArguments, forName: UserDefaults.argumentDomain)
            print("Chart scale/grid geometry, grid visibility and anchored native color picker passed")
        }))
        return steps
    }

    @MainActor static func chartColorSteps() -> [(Double, @MainActor () -> Void)] {
        let suite = "VitalsSmoke.ChartColors.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let namespace = "chart_CPU"
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 100),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var arguments: [String: Any] = [:]
        var history = HistoryData()
        for value: Float? in [20, 65, 95, nil, nil, 95, 65, 20] { history.append(value) }
        let segments = history.segments(warning: 50, critical: 80)
        var steps: [(Double, @MainActor () -> Void)] = [(0.1, {
            arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            let keys = ["panelCompact", "chartFill", "warningThreshold", "criticalThreshold",
                        "usageColorNormal", "usageColorWarning", "usageColorCritical", "syncChartColors", "chartColorMode"]
            UserDefaults.standard.setVolatileDomain(arguments.filter {
                !keys.contains($0.key) && !$0.key.hasPrefix("chart_CPU.")
            }, forName: UserDefaults.argumentDomain)
            defaults.set(false, forKey: "panelCompact")
            defaults.set(80, forKey: "\(namespace).height")
            defaults.set(3, forKey: "\(namespace).lineWidth")
            defaults.set(0, forKey: "\(namespace).transitionWidth")
            defaults.set(0x00FF00, forKey: "usageColorNormal")
            defaults.set(0xFFFF00, forKey: "usageColorWarning")
            defaults.set(0xFF0000, forKey: "usageColorCritical")
            defaults.set(false, forKey: "syncChartColors")
            defaults.set("thresholds", forKey: "chartColorMode")
        })]
        for mode in ["thresholds", "accent", "unknown-mode"] {
            for theme in [ColorScheme.light, .dark] {
                for fill in [false, true] {
                    steps.append((0.1, {
                        defaults.set(mode, forKey: "\(namespace).colorMode")
                        defaults.set(fill, forKey: "chartFill")
                        window.contentViewController = NSHostingController(rootView:
                            GradientLineView(segments: segments, namespace: namespace)
                                .padding(10).frame(width: 360, height: 100)
                                .background(theme == .dark ? Color.black : .white)
                                .defaultAppStorage(defaults)
                                .accentColor(Color(red: 0.8, green: 0, blue: 1))
                                .preferredColorScheme(theme)
                        )
                        window.setContentSize(NSSize(width: 360, height: 100))
                        window.makeKeyAndOrderFront(nil)
                    }))
                    steps.append((0.2, {
                        let view = window.contentView!
                        view.displayIfNeeded()
                        let cached = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                        view.cacheDisplay(in: view.bounds, to: cached)
                        // Compare sRGB targets in sRGB, independently of the display profile.
                        let bitmap = cached.converting(to: .sRGB, renderingIntent: .default)!
                        var counts = [0, 0, 0, 0]
                        var gapPixels = 0
                        let targets = [[0, 255, 0], [255, 255, 0], [255, 0, 0], [204, 0, 255]]
                        var channels = [Int](repeating: 0, count: bitmap.samplesPerPixel)
                        for x in 0..<bitmap.pixelsWide {
                            for y in 0..<bitmap.pixelsHigh {
                                bitmap.getPixel(&channels, atX: x, y: y)
                                if (0.4...0.6).contains(Double(x) / Double(bitmap.pixelsWide)),
                                   channels[0...2].max()! - channels[0...2].min()! > 20 {
                                    gapPixels += 1
                                }
                                for (index, target) in targets.enumerated() {
                                    if (0..<3).allSatisfy({ abs(channels[$0] - target[$0]) < 20 }) {
                                        counts[index] += 1
                                    }
                                }
                            }
                        }
                        snapshot(window, name: "chart-colors-\(mode)-\(theme)-\(fill)")
                        if mode == "accent" {
                            assert(counts[3] > 20 && counts[0...2].allSatisfy { $0 == 0 },
                                   "Single-color charts must use the accent for every usage level")
                        } else {
                            assert(counts[0...2].allSatisfy { $0 > 5 } && counts[3] == 0,
                                   "Default and unknown modes must retain all threshold colors: \(mode), \(theme), fill=\(fill), counts=\(counts)")
                        }
                        assert(gapPixels == 0, "Neither color mode may connect missing history samples")
                    }))
                }
            }
        }
        for language in ["en", "ru", "de"] {
            steps.append((0.1, {
                window.contentViewController = NSHostingController(rootView:
                    ChartSettingsView(namespace: namespace).defaultAppStorage(defaults)
                        .environment(\.locale, Locale(identifier: language))
                )
                window.setContentSize(window.contentViewController!.view.fittingSize)
                window.makeKeyAndOrderFront(nil)
            }))
            steps.append((0.2, { snapshot(window, name: "chart-colors-settings-\(language)") }))
        }
        steps.append((0.1, {
            defaults.set("accent", forKey: "\(namespace).colorMode")
            defaults.set(4, forKey: "\(namespace).lineWidth")
            defaults.set(100, forKey: "\(namespace).height")
            defaults.set(50, forKey: "\(namespace).transitionWidth")
            defaults.set("accent", forKey: "chart_RAM.colorMode")
            defaults.set("accent", forKey: "indicatorColorMode")
        }))
        steps.append((0.2, {
            window.setContentSize(window.contentViewController!.view.fittingSize)
        }))
        steps.append((0.2, {
            let view = window.contentView!
            click(NSPoint(x: view.bounds.maxX - 35,
                          y: view.isFlipped ? view.bounds.maxY - 31 : view.bounds.minY + 31), in: view)
        }))
        steps.append((0.2, {
            assert(defaults.string(forKey: "\(namespace).colorMode") == "thresholds")
            assert(defaults.double(forKey: "\(namespace).lineWidth") == 1.5)
            assert(defaults.double(forKey: "\(namespace).height") == 60)
            assert(defaults.double(forKey: "\(namespace).transitionWidth") == 20)
            assert(defaults.string(forKey: "chart_RAM.colorMode") == "accent")
            assert(defaults.string(forKey: "indicatorColorMode") == "accent")
            assert(defaults.integer(forKey: "usageColorCritical") == 0xFF0000)
            window.close()
            defaults.removePersistentDomain(forName: suite)
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            print("Chart color pixels, history gaps, fill, unknown mode and scoped settings reset passed")
        }))
        return steps
    }

    @MainActor static func indicatorStyleSteps() -> [(Double, @MainActor () -> Void)] {
        let suite = "VitalsSmoke.IndicatorStyles.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let vm = SystemViewModel(defaults: defaults)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var savedArguments: [String: Any] = [:]
        var steps: [(Double, @MainActor () -> Void)] = [(0.1, {
            savedArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            var arguments = savedArguments
            for key in ["panelCompact", "cpuIndicatorStyle", "ramIndicatorStyle", "gpuIndicatorStyle", "indicatorColorMode"] {
                arguments.removeValue(forKey: key)
            }
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            for style in IndicatorStyle.allCases {
                for compact in [true, false] {
                    defaults.set(compact, forKey: "panelCompact")
                    for width: CGFloat in [328, 388] {
                        for language in ["en", "ru", "de"] {
                            let row = HStack {
                                MetricIndicator(style: style, value: 0, text: "0%", label: "gpu_label_render")
                                    .frame(maxWidth: .infinity)
                                MetricIndicator(style: style, value: 100, text: "100%", label: "gpu_label_util")
                                    .frame(maxWidth: .infinity)
                                MetricIndicator(style: style, value: nil, text: "N/A", label: "gpu_label_tiler")
                                    .frame(maxWidth: .infinity)
                            }
                            .frame(width: width)
                            .defaultAppStorage(defaults)
                            .environment(\.locale, Locale(identifier: language))
                            let view = NSHostingView(rootView: row)
                            let size = view.fittingSize
                            assert(abs(size.width - width) < 1 && (20...120).contains(size.height),
                                   "Zero, full usage and N/A must fit three GPU columns in both styles")
                        }
                    }
                }
            }
        })]
        for module in ["CPU", "RAM", "GPU"] {
            for style in IndicatorStyle.allCases {
                steps.append((0.1, {
                    defaults.set(true, forKey: "panelCompact")
                    defaults.set(style.rawValue, forKey: "\(module.lowercased())IndicatorStyle")
                    let content: AnyView
                    switch module {
                    case "CPU": content = AnyView(CPUIndicatorsView())
                    case "RAM": content = AnyView(RAMIndicatorsView())
                    default: content = AnyView(GPUIndicatorsView())
                    }
                    window.contentViewController = NSHostingController(rootView:
                        content.environmentObject(vm).defaultAppStorage(defaults)
                            .environment(\.locale, Locale(identifier: "ru"))
                            .preferredColorScheme(.dark)
                            .padding(16)
                    )
                    window.setContentSize(NSSize(width: 360, height: 180))
                    window.center()
                    window.makeKeyAndOrderFront(nil)
                }))
                steps.append((0.2, {
                    snapshot(window, name: "indicator-style-\(module.lowercased())-\(style.rawValue)")
                }))
            }
        }
        for language in ["en", "ru", "de"] {
            steps.append((0.1, {
                window.contentViewController = NSHostingController(rootView:
                    AppearanceSettingsView().defaultAppStorage(defaults)
                        .environment(\.locale, Locale(identifier: language))
                )
                window.setContentSize(NSSize(width: 520, height: 620))
                window.makeKeyAndOrderFront(nil)
            }))
            steps.append((0.2, { scrollSettingsToBottom(window) }))
            steps.append((0.1, { snapshot(window, name: "indicator-style-settings-\(language)") }))
        }
        steps.append((0.1, {
            window.close()
            defaults.removePersistentDomain(forName: suite)
            UserDefaults.standard.setVolatileDomain(savedArguments, forName: UserDefaults.argumentDomain)
            print("Shared CPU/RAM/GPU ring/value styles, three-column geometry and localized settings passed")
        }))
        return steps
    }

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
        defaults.set(false, forKey: "ramShowMemoryBreakdown")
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
            for key in ["panelCompact", "ramShowSwap", "ramShowMemoryPressure", "ramShowMemoryBreakdown", "ramIndicatorStyle",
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
                            for style in [IndicatorStyle.ring, .value] {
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
                            let row = NSHostingView(rootView: HStack {
                                Text("memory_used"); Spacer(); Text("N/A")
                            }.font(.caption).monospacedDigit().frame(width: width))
                            assert(abs(full - single - 2 * row.fittingSize.height - 2 * spacing) < 1,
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
            if !pressControl("ram-repeat-indicator-values", in: view) {
                // Fallback for standalone hosts without a SwiftUI AX subtree: fixed 520x620 fixture.
                let y = view.isFlipped ? view.bounds.maxY - 334 : view.bounds.minY + 334
                click(NSPoint(x: 470, y: y), in: view)
            }
        }))
        steps.append((0.2, {
            assert(defaults.object(forKey: "ramRepeatIndicatorValues") as? Bool == true,
                   "The actual settings toggle must write to the selected store")
            defaults.set(false, forKey: "ramRepeatIndicatorValues")
            let view = window.contentView!
            if !pressControl("ram-appearance-reset", in: view) {
                let y = view.isFlipped ? view.bounds.maxY - 186 : view.bounds.minY + 186
                click(NSPoint(x: 50, y: y), in: view)
            }
        }))
        steps.append((0.2, {
            assert(defaults.object(forKey: "ramRepeatIndicatorValues") as? Bool == true)
            assert(defaults.string(forKey: "ramIndicatorStyle") == "ring")
            assert(defaults.object(forKey: "ramShowSwap") as? Bool == true)
            assert(defaults.object(forKey: "ramShowMemoryPressure") as? Bool == true)
            assert(defaults.object(forKey: "ramShowMemoryBreakdown") as? Bool == true)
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
            NotificationCenter.default.post(name: .vitalsShowReleaseNotes, object: nil)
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
        if view is NSStatusBarButton {
            // Status-item actions read the live pointer because AppKit can synthesize event coordinates.
            let screenPoint = window.convertPoint(toScreen: location)
            let displayTop = NSScreen.screens.first!.frame.maxY
            assert(CGWarpMouseCursorPosition(CGPoint(x: screenPoint.x, y: displayTop - screenPoint.y)) == .success)
        }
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

    @MainActor static func groupedMenuBarSteps(for delegate: AppDelegate) -> [(Double, @MainActor () -> Void)] {
        var steps: [(Double, @MainActor () -> Void)] = []
        var originalPointer = NSPoint.zero
        var originalItem: NSStatusItem?
        var previousImage: NSImage?
        steps.append((0.2, {
            // Suspend live samples while asserting deterministic rendering inputs.
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
            overrideDefaults(["menuBarCPU": true, "menuBarRAM": true, "menuBarGPU": true,
                              "menuBarANE": true, "menuBarOrder": ["GPU", "CPU", "RAM", "ANE"]])
        }))
        steps.append((0.3, {
            let controller = delegate.menuBarController
            originalItem = controller.statusItem
            assert(controller.layout.modules == [.gpu, .cpu, .ram, .ane])
            assert(controller.statusItem?.length == 144)
            assert(controller.statusItem?.autosaveName == "Vitals.ModuleGroup")
            let button = controller.statusItem!.button!
            assert(button.image!.isTemplate && button.image!.size == NSSize(width: 144, height: 22))
            assert(button.accessibilityLabel()!.contains("Apple Neural Engine"))
            let bitmap = NSBitmapImageRep(data: button.image!.tiffRepresentation!)!
            for (index, module) in controller.layout.modules.enumerated() {
                let start = index * bitmap.pixelsWide / 4
                let end = (index + 1) * bitmap.pixelsWide / 4
                let hasInk = (start..<end).contains { x in
                    (0..<bitmap.pixelsHigh).contains { y in bitmap.colorAt(x: x, y: y)!.alphaComponent > 0.1 }
                }
                assert(hasInk, "Each segment, including ANE, must contain visible glyphs")
                let rect = controller.segmentRect(for: module)!
                let tooltip = controller.view(button, stringForToolTip: 0,
                    point: NSPoint(x: rect.midX, y: rect.midY), userData: nil)
                assert(tooltip.hasPrefix(module == .ane ? "Apple Neural Engine" : module.title + " "))
            }
            for module in MenuBarModule.allCases {
                delegate.menuBarController.popover(for: module).behavior = .applicationDefined
                delegate.menuBarController.popover(for: module).animates = false
            }
            for theme in [NSAppearance.Name.aqua, .darkAqua] {
                button.appearance = NSAppearance(named: theme)
                snapshot(button.window!, name: "menu-bar-group-\(theme.rawValue)")
            }
            button.appearance = nil
            previousImage = button.image
            delegate.vm.menuBarMetrics.update(cpu: 31, ram: 42, gpu: 53)
            assert(button.image === previousImage, "Sequential metric publications must be coalesced")
        }))
        steps.append((0.1, {
            let button = delegate.menuBarController.statusItem!.button!
            assert(button.image !== previousImage)
            assert(button.accessibilityLabel() == "GPU 53%, CPU 31%, RAM 42%, Apple Neural Engine")
            previousImage = button.image
            delegate.vm.menuBarMetrics.update(cpu: 31, ram: 42, gpu: 53)
        }))
        steps.append((0.1, {
            assert(delegate.menuBarController.statusItem!.button!.image === previousImage,
                   "Unchanged displayed values must preserve the image")
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        }))
        for module in [MenuBarModule.gpu, .cpu, .ram, .ane] {
            steps.append((0.2, {
                originalPointer = NSEvent.mouseLocation
                let controller = delegate.menuBarController
                let rect = controller.segmentRect(for: module)!
                click(NSPoint(x: rect.midX, y: rect.midY), in: controller.statusItem!.button!)
            }))
            steps.append((0.3, {
                let controller = delegate.menuBarController
                let popover = controller.popover(for: module)
                assert(popover.isShown)
                assert(popover.positioningRect == controller.segmentRect(for: module)!)
                assert(MenuBarModule.allCases.filter { controller.popover(for: $0).isShown } == [module])
                let rect = controller.segmentRect(for: module)!
                click(NSPoint(x: rect.midX, y: rect.midY), in: controller.statusItem!.button!)
            }))
            steps.append((0.2, {
                let displayTop = NSScreen.screens.first!.frame.maxY
                assert(CGWarpMouseCursorPosition(CGPoint(x: originalPointer.x, y: displayTop - originalPointer.y)) == .success)
                assert(!delegate.menuBarController.popover(for: module).isShown)
            }))
        }
        steps.append((0.2, { delegate.toggleRAMPopover() }))
        steps.append((0.3, {
            assert(delegate.popoverRAM.isShown)
            overrideDefaults(["menuBarOrder": ["RAM", "ANE", "GPU", "CPU"]])
        }))
        steps.append((0.3, {
            assert(delegate.menuBarController.statusItem === originalItem)
            assert(delegate.menuBarController.layout.modules == [.ram, .ane, .gpu, .cpu])
            assert(delegate.popoverRAM.isShown)
            assert(delegate.popoverRAM.positioningRect == delegate.menuBarController.segmentRect(for: .ram)!)
            overrideDefaults(["menuBarRAM": false])
        }))
        steps.append((0.3, {
            assert(!delegate.popoverRAM.isShown)
            assert(delegate.menuBarController.statusItem === originalItem)
            assert(delegate.menuBarController.statusItem?.length == 108)
            assert(delegate.menuBarController.segmentRect(for: .ram) == nil)
            overrideDefaults(["menuBarCPU": false, "menuBarGPU": false, "menuBarANE": false])
        }))
        steps.append((0.3, {
            assert(delegate.menuBarController.layout.modules == [.cpu])
            assert(delegate.menuBarController.statusItem?.length == 36)
            overrideDefaults(["menuBarCPU": true, "menuBarRAM": true, "menuBarGPU": true,
                              "menuBarANE": false, "menuBarOrder": ["CPU", "RAM", "GPU", "ANE"]])
        }))
        steps.append((0.3, {
            assert(delegate.menuBarController.statusItem === originalItem)
            assert(delegate.menuBarController.layout.modules == [.cpu, .ram, .gpu])
            assert(delegate.menuBarController.statusItem?.length == 108)
            print("Grouped menu-bar composition, coalescing, clicks, segment anchors, live order and disabling passed")
            var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            arguments.removeValue(forKey: "menuBarOrder")
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            process.arguments = ["write", Bundle.main.bundleIdentifier!, "menuBarOrder", "-array", "GPU", "CPU", "RAM", "ANE"]
            try! process.run()
            process.waitUntilExit()
            assert(process.terminationStatus == 0)
        }))
        steps.append((2.0, {
            assert(delegate.menuBarController.layout.modules == [.gpu, .cpu, .ram],
                   "An external defaults write must reorder segments without restarting")
            UserDefaults.standard.removeObject(forKey: "menuBarOrder")
            overrideDefaults(["menuBarOrder": ["CPU", "RAM", "GPU", "ANE"]])
        }))
        steps.append((0.3, {
            assert(delegate.menuBarController.layout.modules == [.cpu, .ram, .gpu])
            print("External defaults-write order change and restoration passed")
        }))
        return steps
    }

    @MainActor static func menuBarTransitionSteps(for delegate: AppDelegate) -> [(Double, @MainActor () -> Void)] {
        let controller = delegate.menuBarController
        var observers: [NSObjectProtocol] = []
        var closing = Set<MenuBarModule>()
        var closedCount = 0
        var expectedCloseAnimation = false
        var fastCloseCount = 0
        var animatedCloseCount = 0
        var previousAnimations: [MenuBarModule: Bool] = [:]
        var previousArguments: [String: Any] = [:]
        func assertOnly(_ module: MenuBarModule?) {
            let shown = MenuBarModule.allCases.filter { controller.popover(for: $0).isShown }
            assert(shown == (module.map { [$0] } ?? []))
        }
        return [
            (0.2, {
                previousArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
                overrideDefaults(["menuBarCPU": true, "menuBarRAM": true, "menuBarGPU": true, "menuBarANE": true])
                controller.updatePreferences()
                for module in MenuBarModule.allCases {
                    let popover = controller.popover(for: module)
                    assert(popover.behavior == .applicationDefined)
                    previousAnimations[module] = popover.animates
                    popover.animates = true
                    for name in [NSPopover.willCloseNotification, NSPopover.didCloseNotification, NSPopover.willShowNotification] {
                        observers.append(NotificationCenter.default.addObserver(forName: name, object: popover, queue: .main) { _ in
                            MainActor.assumeIsolated {
                                if name == NSPopover.willCloseNotification {
                                    assert(popover.animates == expectedCloseAnimation,
                                           "Switching must skip the closing animation; ordinary dismissal must preserve it")
                                    if popover.animates { animatedCloseCount += 1 } else { fastCloseCount += 1 }
                                    closing.insert(module)
                                }
                                if name == NSPopover.didCloseNotification { closing.remove(module); closedCount += 1 }
                                if name == NSPopover.willShowNotification {
                                    assert(closing.isEmpty, "A new presentation must wait for all closing animations")
                                }
                            }
                        })
                    }
                }
                controller.togglePopover(for: .ane)
            }),
            (0.8, {
                assertOnly(.ane)
                controller.togglePopover(for: .gpu)
                controller.togglePopover(for: .ane)
            }),
            (0.8, {
                assertOnly(.ane)
                assert(closedCount > 0)
                controller.togglePopover(for: .gpu)
                controller.togglePopover(for: .ram)
                controller.togglePopover(for: .cpu)
            }),
            (0.8, {
                assertOnly(.cpu)
                controller.togglePopover(for: .gpu)
                controller.togglePopover(for: .gpu)
            }),
            (0.8, {
                assertOnly(nil)
                controller.togglePopover(for: .ane)
            }),
            (0.8, {
                assertOnly(.ane)
                controller.togglePopover(for: .gpu)
                controller.closePopovers()
            }),
            (0.8, {
                assertOnly(nil)
                controller.togglePopover(for: .ane)
            }),
            (0.8, {
                assertOnly(.ane)
                controller.togglePopover(for: .gpu)
                overrideDefaults(["menuBarGPU": false])
                controller.updatePreferences()
            }),
            (0.8, {
                assertOnly(nil)
                assert(closing.isEmpty)
                assert(MenuBarModule.allCases.allSatisfy { controller.popover(for: $0).animates })
                controller.togglePopover(for: .ane)
            }),
            (0.8, {
                assertOnly(.ane)
                expectedCloseAnimation = true
                controller.togglePopover(for: .ane)
            }),
            (0.8, {
                assertOnly(nil)
                controller.popover(for: .cpu).animates = false
                controller.togglePopover(for: .cpu)
            }),
            (0.8, {
                assertOnly(.cpu)
                expectedCloseAnimation = false
                controller.togglePopover(for: .ram)
                assert(!controller.popover(for: .cpu).animates,
                       "Switching must preserve an originally disabled animation flag")
            }),
            (0.8, {
                assertOnly(.ram)
                expectedCloseAnimation = true
                controller.closePopovers()
            }),
            (0.8, {
                assertOnly(nil)
                assert(closing.isEmpty)
                assert(fastCloseCount > 0 && animatedCloseCount > 0)
                assert(controller.popover(for: .ram).animates)
                observers.forEach { NotificationCenter.default.removeObserver($0) }
                observers.removeAll()
                for (module, animates) in previousAnimations {
                    controller.popover(for: module).animates = animates
                }
                UserDefaults.standard.setVolatileDomain(previousArguments, forName: UserDefaults.argumentDomain)
                NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
                controller.updatePreferences()
                print("Menu-bar transitions, latest request, cancellation, disabled pending module, fast switching and original animation flags passed")
            })
        ]
    }

    @MainActor static func menuBarEscapeSteps(for delegate: AppDelegate) -> [(Double, @MainActor () -> Void)] {
        let controller = delegate.menuBarController
        var arguments: [String: Any] = [:]
        var previousAnimates = true
        var child: NSPanel?
        func postKey(_ key: UInt16, characters: String, to window: NSWindow) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: key)!
            NSApp.postEvent(event, atStart: false)
        }
        return [
            (0.2, {
                arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
                overrideDefaults(["menuBarANE": true])
                controller.updatePreferences()
                previousAnimates = delegate.popoverANE.animates
                delegate.popoverANE.animates = false
                delegate.toggleANEPopover()
            }),
            (0.3, {
                assert(delegate.popoverANE.isShown)
                let window = delegate.popoverANE.contentViewController!.view.window!
                let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 80, height: 60),
                                    styleMask: [.borderless], backing: .buffered, defer: false)
                panel.isReleasedWhenClosed = false
                window.addChildWindow(panel, ordered: .above)
                child = panel
                postKey(53, characters: "\u{1b}", to: panel)
            }),
            (0.3, {
                assert(delegate.popoverANE.isShown, "A child window must receive its own Escape")
                if let child {
                    child.parent?.removeChildWindow(child)
                    child.close()
                }
                child = nil
                let window = delegate.popoverANE.contentViewController!.view.window!
                postKey(0, characters: "a", to: window)
            }),
            (0.3, {
                assert(delegate.popoverANE.isShown, "Ordinary keys must not close a popover")
                let window = delegate.popoverANE.contentViewController!.view.window!
                postKey(53, characters: "\u{1b}", to: window)
            }),
            (0.5, {
                assert(!delegate.popoverANE.isShown)
                assert(delegate.popoverANE.contentViewController == nil)
                delegate.popoverANE.animates = previousAnimates
                UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
                NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
                controller.updatePreferences()
                print("Menu-bar local Escape, child-window routing, ordinary keys and teardown passed")
            })
        ]
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--block-settings-only") {
            schedule(blockSettingsSteps())
            app.run()
            return
        }
        if CommandLine.arguments.contains("--appearance-controls-only") {
            schedule(appearanceControlsSteps())
            app.run()
            return
        }
        if CommandLine.arguments.contains("--chart-colors-only") {
            schedule(chartColorSteps())
            app.run()
            return
        }
        if CommandLine.arguments.contains("--indicator-styles-only") {
            schedule(indicatorStyleSteps())
            app.run()
            return
        }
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
        if CommandLine.arguments.contains("--menu-bar-escape-only") {
            overrideDefaults(["hasCompletedSetup": true, "automaticUpdateChecks": false,
                              "updateInterval": 60.0, "backgroundUpdateInterval": 60.0])
            let delegate = AppDelegate(workspaceNotificationCenter: NotificationCenter())
            delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification, object: app))
            schedule(menuBarEscapeSteps(for: delegate))
            app.run()
            return
        }
        if CommandLine.arguments.contains("--menu-bar-transitions-only") {
            overrideDefaults(["hasCompletedSetup": true, "automaticUpdateChecks": false,
                              "updateInterval": 60.0, "backgroundUpdateInterval": 60.0])
            let delegate = AppDelegate(workspaceNotificationCenter: NotificationCenter())
            delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification, object: app))
            schedule(menuBarTransitionSteps(for: delegate))
            app.run()
            return
        }
        if CommandLine.arguments.contains("--menu-bar-only") {
            overrideDefaults(["hasCompletedSetup": true, "automaticUpdateChecks": false,
                              "updateInterval": 60.0, "backgroundUpdateInterval": 60.0])
            let delegate = AppDelegate(workspaceNotificationCenter: NotificationCenter())
            delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification, object: app))
            schedule(groupedMenuBarSteps(for: delegate))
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
            assert(delegate.menuBarController.statusItem != nil)
            assert(delegate.menuBarController.statusItem?.length == 108)
            assert(delegate.menuBarController.layout.modules == [.cpu, .ram, .gpu])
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
        steps += groupedMenuBarSteps(for: delegate)
        steps += menuBarTransitionSteps(for: delegate)
        steps += menuBarEscapeSteps(for: delegate)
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
                let button = delegate.menuBarController.statusItem!.button!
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
                                      anchor: { delegate.menuBarController.statusItem!.button! })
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
            let anchor = delegate.menuBarController.statusItem!.button!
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
                let anchor = delegate.menuBarController.statusItem!.button!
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
            overrideDefaults(["menuBarRAM": false, "menuBarGPU": false, "menuBarANE": false])
        }))
        steps.append((0.3, {
            assert(delegate.menuBarController.statusItem?.length == 36)
            assert(delegate.menuBarController.layout.modules == [.cpu])
            overrideDefaults(["menuBarCPU": false])
        }))
        steps.append((0.3, {
            assert(delegate.menuBarController.layout.modules == [.cpu])
            overrideDefaults(["menuBarCPU": true, "menuBarRAM": true, "menuBarGPU": true, "menuBarANE": true])
            delegate.showSetup()
        }))
        steps.append((0.5, {
            assert(delegate.menuBarController.statusItem?.length == 144)
            assert(delegate.menuBarController.layout.modules == [.cpu, .ram, .gpu, .ane])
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
        steps.append(contentsOf: indicatorStyleSteps())
        steps.append(contentsOf: chartColorSteps())
        steps.append(contentsOf: appearanceControlsSteps())
        steps.append(contentsOf: blockSettingsSteps())
        schedule(steps)
        app.run()
    }
}
