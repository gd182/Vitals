import SwiftUI

struct IndicatorColorControls: View {
    private let metrics: [IndicatorMetric]
    private var colors: UsageColorPreferences
    private let onReset: (() -> Void)?

    init(metrics: [IndicatorMetric], onReset: (() -> Void)? = nil) {
        self.metrics = metrics
        colors = UsageColorPreferences(group: .indicators, namespace: metrics[0].namespace)
        self.onReset = onReset
    }

    var body: some View {
        Toggle("sync_indicator_colors", isOn: colors.synchronizationBinding)
            .help("sync_colors_help")
        if colors.synchronizationBinding.wrappedValue {
            IndicatorColorModePicker(title: "indicator_color_mode", mode: colors.modeBinding)
        } else {
            ForEach(metrics, id: \.self) { metric in
                IndividualIndicatorColorRow(metric: metric)
            }
        }
        Button {
            colors.resetModes(for: metrics.map(\.namespace))
            onReset?()
        } label: {
            Image(systemName: "arrow.counterclockwise")
        }
        .help("panel_reset")
        .accessibilityLabel(Text("panel_reset"))
        .accessibilityIdentifier("indicator-colors-reset")
    }
}

private struct IndividualIndicatorColorRow: View {
    let metric: IndicatorMetric
    private var colors: UsageColorPreferences

    init(metric: IndicatorMetric) {
        self.metric = metric
        colors = UsageColorPreferences(group: .indicators, namespace: metric.namespace)
    }

    var body: some View {
        IndicatorColorModePicker(title: LocalizedStringKey(metric.settingsLabelKey), mode: colors.modeBinding)
    }
}

private struct IndicatorColorModePicker: View {
    let title: LocalizedStringKey
    @Binding var mode: UsageColorMode

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Picker(title, selection: $mode) {
                Text("indicator_color_mode_thresholds").tag(UsageColorMode.thresholds)
                Text("indicator_color_mode_accent").tag(UsageColorMode.accent)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
        }
    }
}
