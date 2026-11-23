import Foundation
import SwiftUI

@MainActor
private struct RAMIndicatorPreferencesProbe {
    @AppStorage private var storedStyle: IndicatorStyle

    init(defaults: UserDefaults, key: String = "ramIndicatorStyle") {
        _storedStyle = AppStorage(wrappedValue: .ring, key, store: defaults)
    }

    var style: IndicatorStyle {
        get { storedStyle }
        nonmutating set { storedStyle = newValue }
    }
}

@MainActor
private struct RAMDetailRepetitionProbe {
    @AppStorage private var repeatValues: Bool

    init(defaults: UserDefaults) {
        _repeatValues = AppStorage(wrappedValue: true, "ramRepeatIndicatorValues", store: defaults)
    }

    var enabled: Bool {
        get { repeatValues }
        nonmutating set { repeatValues = newValue }
    }
}

@MainActor
private struct IndicatorColorModeProbe {
    @AppStorage private var mode: UsageColorMode

    init(defaults: UserDefaults, key: String = "indicatorColorMode") {
        _mode = AppStorage(wrappedValue: .thresholds, key, store: defaults)
    }

    var value: UsageColorMode {
        get { mode }
        nonmutating set { mode = newValue }
    }
}

@MainActor
private struct ProcessRowsPreferencesProbe {
    @AppStorage private var storedRows: Int

    init(key: String, defaults: UserDefaults) {
        _storedRows = AppStorage(wrappedValue: ProcessListLayout.defaultVisibleRows, key, store: defaults)
    }

    var rows: Int {
        get { ProcessListLayout.validatedVisibleRows(storedRows) }
        nonmutating set { storedRows = ProcessListLayout.validatedVisibleRows(newValue) }
    }
}

@main
struct SettingsPreferencesTests {
    @MainActor static func main() {
        let suite = "VitalsSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for mask in 0..<16 {
            defaults.setVolatileDomain([
                "menuBarCPU": mask & 1 != 0,
                "menuBarRAM": mask & 2 != 0,
                "menuBarGPU": mask & 4 != 0,
                "menuBarANE": mask & 8 != 0
            ], forName: UserDefaults.argumentDomain)
            let preferences = MenuBarPreferences(defaults: defaults)
            assert(preferences.cpu == (mask & 1 != 0 || mask == 0))
            assert(preferences.ram == (mask & 2 != 0))
            assert(preferences.gpu == (mask & 4 != 0))
            assert(preferences.ane == (mask & 8 != 0))
            assert(preferences.cpu || preferences.ram || preferences.gpu || preferences.ane)
        }
        defaults.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
        let preferences = MenuBarPreferences(defaults: defaults)
        assert(preferences.cpu && preferences.ram && preferences.gpu && !preferences.ane)
        let layout = DashboardConfig(namespace: "TEST", defaults: defaults)
        layout.reconcile(ids: ["a", "b", "c"])
        layout.moveDown(id: "a")
        assert(layout.order == ["b", "a", "c"])
        layout.setVisible(id: "b", false)
        layout.reconcile(ids: ["a", "b", "d"])
        assert(layout.order == ["b", "a", "d"] && !layout.isVisible(id: "b"))
        layout.reset(ids: ["a", "b", "d"])
        assert(layout.order == ["a", "b", "d"] && layout.isVisible(id: "b"))
        testRAMIndicatorStyle()
        testIndependentIndicatorStyles()
        testRAMDetailRepetition()
        testIndicatorColorMode()
        testChartColorModes()
        testProcessRows()
        print("Menu-bar preferences and accessibility fallback checks passed")
    }

    @MainActor private static func testIndicatorColorMode() {
        let suite = "VitalsIndicatorColorModeTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        assert(IndicatorColorModeProbe(defaults: defaults).value == .thresholds)
        defaults.set(0x123456, forKey: "usageColorWarning")
        defaults.set(65, forKey: "warningThreshold")
        let writer = IndicatorColorModeProbe(defaults: defaults)
        for mode in UsageColorMode.allCases {
            writer.value = mode
            let reopened = IndicatorColorModeProbe(defaults: UserDefaults(suiteName: suite)!)
            assert(reopened.value == mode)
            assert(defaults.integer(forKey: "usageColorWarning") == 0x123456)
            assert(defaults.integer(forKey: "warningThreshold") == 65)
        }
        for invalid: Any in ["future-mode", "", 42] {
            defaults.set(invalid, forKey: "indicatorColorMode")
            assert(IndicatorColorModeProbe(defaults: defaults).value == .thresholds)
        }
        writer.value = .thresholds
        assert(defaults.string(forKey: "indicatorColorMode") == "thresholds")
        assert(defaults.integer(forKey: "usageColorWarning") == 0x123456)
        print("Indicator color mode defaults, persistence, unknown values and palette independence passed")
    }

    @MainActor private static func testChartColorModes() {
        let suite = "VitalsChartColorModes.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let namespaces = ["chart_CPU", "chart_RAM", "chart_GPU_utl", "chart_GPU_render", "chart_GPU_tiler", "chart_GPU_ane"]
        let indicator = IndicatorColorModeProbe(defaults: defaults)
        for namespace in namespaces {
            let key = "\(namespace).colorMode"
            let chart = IndicatorColorModeProbe(defaults: defaults, key: key)
            assert(chart.value == .thresholds)
            for mode in UsageColorMode.allCases {
                chart.value = mode
                assert(IndicatorColorModeProbe(defaults: UserDefaults(suiteName: suite)!, key: key).value == mode)
                assert(indicator.value == .thresholds)
            }
            for invalid: Any in ["future-mode", "", 42] {
                defaults.set(invalid, forKey: key)
                assert(IndicatorColorModeProbe(defaults: defaults, key: key).value == .thresholds)
            }
            chart.value = .accent
        }
        IndicatorColorModeProbe(defaults: defaults, key: "chart_RAM.colorMode").value = .thresholds
        for namespace in namespaces where namespace != "chart_RAM" {
            assert(IndicatorColorModeProbe(defaults: defaults, key: "\(namespace).colorMode").value == .accent)
        }
        print("Per-chart color modes persist independently, handle unknown values and preserve indicator preferences")
    }

    @MainActor private static func testRAMDetailRepetition() {
        let suite = "VitalsRAMDetailRepetitionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let writer = RAMDetailRepetitionProbe(defaults: defaults)
        assert(writer.enabled, "Existing installations keep their current detail rows by default")
        defaults.set(3, forKey: "cpuProcessVisibleRows")
        defaults.set(false, forKey: "RAM.ram_indicators.visible")
        defaults.set("value", forKey: "ramIndicatorStyle")
        for enabled in [false, true, false] {
            writer.enabled = enabled
            let reopenedDefaults = UserDefaults(suiteName: suite)!
            assert(RAMDetailRepetitionProbe(defaults: reopenedDefaults).enabled == enabled)
            assert(reopenedDefaults.integer(forKey: "cpuProcessVisibleRows") == 3)
            assert(reopenedDefaults.object(forKey: "RAM.ram_indicators.visible") as? Bool == false)
            assert(reopenedDefaults.string(forKey: "ramIndicatorStyle") == "value")
        }
        defaults.removeObject(forKey: "ramRepeatIndicatorValues")
        assert(RAMDetailRepetitionProbe(defaults: defaults).enabled)
        print("RAM detail repetition defaults, persistence and preference independence passed")
    }

    @MainActor private static func testProcessRows() {
        let suite = "VitalsProcessRowsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let defaultRows = ProcessListLayout.defaultVisibleRows
        assert(ProcessListLayout.visibleRowRange.contains(defaultRows))
        let cpu = ProcessRowsPreferencesProbe(key: "cpuProcessVisibleRows", defaults: defaults)
        let ram = ProcessRowsPreferencesProbe(key: "ramProcessVisibleRows", defaults: defaults)
        assert(cpu.rows == defaultRows && ram.rows == defaultRows)
        for rows in ProcessListLayout.visibleRowRange {
            cpu.rows = rows
            assert(defaults.integer(forKey: "cpuProcessVisibleRows") == rows)
            assert(ProcessRowsPreferencesProbe(key: "cpuProcessVisibleRows", defaults: defaults).rows == rows)
            assert(ram.rows == defaultRows)
        }
        cpu.rows = 3
        ram.rows = 10
        for invalid: Any in [-1, 0, 2, 11, Int.max, "invalid"] {
            defaults.set(invalid, forKey: "ramProcessVisibleRows")
            assert(ProcessRowsPreferencesProbe(key: "ramProcessVisibleRows", defaults: defaults).rows == defaultRows)
            assert(cpu.rows == 3)
        }
        ram.rows = 8
        defaults.set("value", forKey: "ramIndicatorStyle")
        cpu.rows = ProcessListLayout.defaultVisibleRows
        assert(cpu.rows == defaultRows && ram.rows == 8)
        ram.rows = ProcessListLayout.defaultVisibleRows
        assert(cpu.rows == defaultRows && ram.rows == defaultRows)
        assert(defaults.string(forKey: "ramIndicatorStyle") == "value")
        print("Process row limits, persistence, invalid values and independent resets passed")
    }

    @MainActor private static func testRAMIndicatorStyle() {
        let suite = "VitalsRAMIndicatorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        assert(RAMIndicatorPreferencesProbe(defaults: defaults).style == .ring)
        for style in [IndicatorStyle.ring, .value] {
            let writer = RAMIndicatorPreferencesProbe(defaults: defaults)
            writer.style = style
            assert(defaults.string(forKey: "ramIndicatorStyle") == style.rawValue)
            assert(RAMIndicatorPreferencesProbe(defaults: defaults).style == style)
        }
        for invalid: Any in ["future-mode", "", 1] {
            defaults.set(invalid, forKey: "ramIndicatorStyle")
            assert(RAMIndicatorPreferencesProbe(defaults: defaults).style == .ring)
        }
        let reset = RAMIndicatorPreferencesProbe(defaults: defaults)
        reset.style = .ring
        assert(defaults.string(forKey: "ramIndicatorStyle") == "ring")
        assert(RAMIndicatorPreferencesProbe(defaults: defaults).style == .ring)
        print("RAM indicator persistence, unknown value and reset checks passed")
    }

    @MainActor private static func testIndependentIndicatorStyles() {
        let suite = "VitalsIndicatorStyles.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = ["cpuIndicatorStyle", "ramIndicatorStyle", "gpuIndicatorStyle"]
        for key in keys {
            assert(RAMIndicatorPreferencesProbe(defaults: defaults, key: key).style == .ring)
        }
        for key in keys {
            let writer = RAMIndicatorPreferencesProbe(defaults: defaults, key: key)
            for style in IndicatorStyle.allCases {
                writer.style = style
                let reopened = RAMIndicatorPreferencesProbe(defaults: UserDefaults(suiteName: suite)!, key: key)
                assert(reopened.style == style)
            }
            for invalid: Any in ["future-style", "", 123] {
                defaults.set(invalid, forKey: key)
                assert(RAMIndicatorPreferencesProbe(defaults: defaults, key: key).style == .ring)
            }
            writer.style = .value
        }
        RAMIndicatorPreferencesProbe(defaults: defaults, key: "cpuIndicatorStyle").style = .ring
        assert(RAMIndicatorPreferencesProbe(defaults: defaults, key: "ramIndicatorStyle").style == .value)
        assert(RAMIndicatorPreferencesProbe(defaults: defaults, key: "gpuIndicatorStyle").style == .value)
        print("CPU/RAM/GPU indicator styles persist independently and handle unknown stored values")
    }
}
