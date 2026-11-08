import AppKit
import SwiftUI

@main
struct AppearanceControlsTests {
    @MainActor static func main() {
        let suite = "VitalsAppearanceControls.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func chart(_ name: String) -> UsageColorPreferences {
            UsageColorPreferences(group: .charts, namespace: name, store: defaults)
        }
        func indicator(_ metric: IndicatorMetric) -> UsageColorPreferences {
            UsageColorPreferences(group: .indicators, namespace: metric.namespace, store: defaults)
        }
        defaults.set("accent", forKey: "indicatorColorMode")
        for metric in IndicatorMetric.allCases {
            assert(indicator(metric).synchronizationBinding.wrappedValue)
            assert(indicator(metric).mode == .accent, "Existing shared indicator choice must survive")
        }
        defaults.set("accent", forKey: "chart_CPU.colorMode")
        assert(!chart("chart_CPU").synchronizationBinding.wrappedValue)
        assert(chart("chart_CPU").mode == .accent && chart("chart_RAM").mode == .thresholds)
        chart("chart_CPU").synchronizationBinding.wrappedValue = true
        assert(chart("chart_RAM").mode == .accent)
        chart("chart_RAM").mode = .thresholds
        assert(chart("chart_CPU").mode == .thresholds)
        assert(indicator(.cpuUsage).mode == .accent, "The two sync groups must remain independent")
        chart("chart_CPU").synchronizationBinding.wrappedValue = false
        for namespace in UsageColorGroup.charts.namespaces {
            assert(chart(namespace).mode == .thresholds,
                   "Disabling sync must preserve the currently displayed shared mode for every chart")
        }
        chart("chart_CPU").mode = .accent
        chart("chart_CPU").synchronizationBinding.wrappedValue = false
        assert(chart("chart_CPU").mode == .accent && chart("chart_RAM").mode == .thresholds,
               "Repeating the same sync setting must not overwrite independent choices")
        indicator(.cpuUsage).synchronizationBinding.wrappedValue = false
        for metric in IndicatorMetric.allCases {
            indicator(metric).mode = metric == .cpuTemperature ? .accent : .thresholds
        }
        assert(indicator(.cpuTemperature).mode == .accent && indicator(.cpuUsage).mode == .thresholds)
        indicator(.cpuTemperature).synchronizationBinding.wrappedValue = true
        for metric in IndicatorMetric.allCases { assert(indicator(metric).mode == .accent) }
        indicator(.gpuUsage).mode = .thresholds
        for metric in IndicatorMetric.allCases { assert(indicator(metric).mode == .thresholds) }
        indicator(.cpuUsage).synchronizationBinding.wrappedValue = false
        for metric in IndicatorMetric.allCases { assert(indicator(metric).mode == .thresholds) }
        indicator(.cpuTemperature).mode = .accent
        assert(indicator(.gpuUsage).mode == .thresholds)
        indicator(.cpuTemperature).synchronizationBinding.wrappedValue = true
        indicator(.gpuUsage).synchronizationBinding.wrappedValue = false
        for metric in IndicatorMetric.allCases {
            assert(indicator(metric).mode == .accent)
            assert(defaults.string(forKey: "\(metric.namespace).colorMode") == "accent")
        }
        indicator(.cpuUsage).resetModes(for: [IndicatorMetric.cpuUsage.namespace, IndicatorMetric.cpuTemperature.namespace])
        for metric in IndicatorMetric.allCases {
            assert(indicator(metric).mode == ([.cpuUsage, .cpuTemperature].contains(metric) ? .thresholds : .accent),
                   "Resetting a local indicator block must preserve other modules' independent colors")
        }
        defaults.set("future-mode", forKey: "indicator_cpuTemperature.colorMode")
        defaults.set("future-mode", forKey: "chart_CPU.colorMode")
        assert(indicator(.cpuTemperature).mode == .thresholds && chart("chart_CPU").mode == .thresholds)

        for visible in [NSRect(x: 0, y: 40, width: 1440, height: 860),
                        NSRect(x: -1920, y: 0, width: 1920, height: 1080)] {
            for x in [visible.minX, visible.midX, visible.maxX - 44] {
                for y in [visible.minY, visible.midY, visible.maxY - 24] {
                    let anchor = NSRect(x: x, y: y, width: 44, height: 24)
                    let size = NSSize(width: 240, height: 350)
                    let origin = ColorPanelPlacement.origin(anchor: anchor, panel: size, visible: visible)
                    assert(visible.contains(NSRect(origin: origin, size: size)))
                    if y > visible.minY + size.height + 8 {
                        assert(abs(origin.y + size.height + 8 - anchor.minY) < 1)
                    }
                }
            }
        }
        print("Independent chart/indicator sync, migration, current-mode preservation and color panel screen placement passed")
    }
}
