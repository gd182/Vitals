//
//  ChartSettingsView.swift
//  Vitals
//
//  Created by gd182 on 8/23/26.
//

import SwiftUI

struct ChartSettingsView: View {
    let namespace: String

    var body: some View {
        ChartControlsView(namespace: namespace)
            .padding(20)
            .frame(width: 320)
    }
}

struct ChartControlsView: View {
    let namespace: String
    @AppStorage private var lineWidth: Double
    @AppStorage private var height: Double
    @AppStorage private var transitionWidth: Double
    @AppStorage private var showScale: Bool
    @AppStorage private var showGrid: Bool
    private var colors: UsageColorPreferences

    init(namespace: String) {
        self.namespace = namespace
        _lineWidth = AppStorage(
            wrappedValue: PreferenceDefaults.chartLineWidth,
            PreferenceKeys.chartLineWidth(namespace: namespace)
        )
        _height = AppStorage(
            wrappedValue: PreferenceDefaults.chartHeight,
            PreferenceKeys.chartHeight(namespace: namespace)
        )
        _transitionWidth = AppStorage(
            wrappedValue: PreferenceDefaults.chartTransitionWidth,
            PreferenceKeys.chartTransitionWidth(namespace: namespace)
        )
        _showScale = AppStorage(
            wrappedValue: PreferenceDefaults.chartShowScale,
            PreferenceKeys.chartShowScale(namespace: namespace)
        )
        _showGrid = AppStorage(
            wrappedValue: PreferenceDefaults.chartShowGrid,
            PreferenceKeys.chartShowGrid(namespace: namespace)
        )
        colors = UsageColorPreferences(group: .charts, namespace: namespace)
    }

    private static let preview = Segment(points: [Float(12), 25, 18, 58, 72, 48, 92, 84, 44, 28, 36, 20]
        .enumerated().map { HistoryPoint(index: $0.offset, value: $0.element, timestamp: Date(timeIntervalSince1970: 0)) },
        category: .normal)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HistoryChartView(segments: [Self.preview], namespace: namespace)
                .frame(height: min(120, max(30, height)))
                .accessibilityHidden(true)
            Toggle("sync_chart_colors", isOn: colors.synchronizationBinding)
                .help("sync_colors_help")
            Picker("chart_color_mode", selection: colors.modeBinding) {
                Text("indicator_color_mode_thresholds").tag(UsageColorMode.thresholds)
                Text("indicator_color_mode_accent").tag(UsageColorMode.accent)
            }
            .pickerStyle(.segmented)
            Toggle("chart_show_scale", isOn: $showScale)
            Toggle("chart_show_grid", isOn: $showGrid)
            control("chart_line_width", value: $lineWidth, range: 0.5...4, step: 0.5, decimals: true)
            control("chart_height", value: $height, range: 30...120, step: 10)
            control("chart_transition", value: $transitionWidth, range: 0...50, step: 5)
                .disabled(colors.mode == .accent)
            HStack {
                Spacer()
                Button {
                    lineWidth = PreferenceDefaults.chartLineWidth
                    height = PreferenceDefaults.chartHeight
                    transitionWidth = PreferenceDefaults.chartTransitionWidth
                    colors.mode = UsageColorMode.defaultValue
                    showScale = PreferenceDefaults.chartShowScale
                    showGrid = PreferenceDefaults.chartShowGrid
                } label: { Image(systemName: "arrow.counterclockwise") }
                .help("panel_reset")
            }
        }
    }

    private func control(_ title: LocalizedStringKey, value: Binding<Double>,
                         range: ClosedRange<Double>, step: Double, decimals: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack {
                Slider(value: value, in: range, step: step).accessibilityLabel(Text(title))
                Text(decimals ? String(format: "%.1f", value.wrappedValue) : "\(Int(value.wrappedValue))")
                    .monospacedDigit().frame(width: 36, alignment: .trailing)
            }
        }
    }
}
