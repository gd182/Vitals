//
//  ANEView.swift
//  Vitals
//
//  Created by gd182 on 11/24/26.
//

import SwiftUI

struct ANEView: View {
    @ObservedObject var model: ANEPanelModel
    var onSizeChange: ((CGSize) -> Void)? = nil
    @StateObject private var config = DashboardConfig(namespace: "ANE")

    var blocks: [DashboardBlock] {
        [DashboardBlock(id: "ane_state", title: "ane_power_state", content: .aneState(model), hasSettings: true),
         DashboardBlock(id: "ane_details", title: "ane_hardware", content: .aneDetails(model), hasSettings: false),
         DashboardBlock(id: "ane_history", title: "ane_power_history", content: .aneHistory(model), hasSettings: true)]
    }

    var body: some View {
        DashboardView(blocks: blocks, config: config, onSizeChange: onSizeChange)
            .onAppear { config.reconcile(ids: blocks.map(\.id)) }
    }
}

struct ANEStateView: View {
    @ObservedObject var model: ANEPanelModel
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact

    var body: some View {
        VStack(spacing: 4) {
            Text(LocalizedStringKey(model.powerOn.map { $0 ? "ane_on" : "ane_off" } ??
                (model.snapshot == nil ? model.statusKey : model.qualityKey(model.snapshot?.power.on.quality,
                    time: model.snapshot?.power.on.time, maxAge: model.powerMaxAge))))
                .font(.system(size: compact ? 22 : 28, weight: .semibold))
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("ane-power-state")
            Text("ane_power_explanation").font(.caption2).foregroundStyle(.secondary)
        }.padding(.vertical, compact ? 4 : 8)
    }
}

struct ANEDetailsView: View {
    @ObservedObject var model: ANEPanelModel
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            reading("ane_device_count", model.snapshot?.hardware.reportedANECount) { String($0) }
            if let devices = model.snapshot?.hardware.devices, !devices.isEmpty {
                ForEach(devices) { device in
                    if devices.count > 1 { Text(verbatim: device.name + " · " + device.registryID).foregroundStyle(.secondary) }
                    reading("ane_core_count", device.reportedCoreCount) { String($0) }
                    reading("ane_architecture", device.architecture) { $0 }
                    reading("ane_firmware_loaded", device.firmwareLoaded, localized: true) { $0 ? "ane_yes" : "ane_no" }
                }
            } else {
                reading("ane_core_count", Optional<ANEReading<Int64>>.none) { String($0) }
                reading("ane_architecture", Optional<ANEReading<String>>.none) { $0 }
                reading("ane_firmware_loaded", Optional<ANEReading<Bool>>.none, localized: true) { $0 ? "ane_yes" : "ane_no" }
            }
        }.font(.caption).monospacedDigit()
    }

    private func reading<T>(_ key: LocalizedStringKey, _ reading: ANEReading<T>?, localized: Bool = false, format: (T) -> String) -> some View {
        let value = model.running ? reading?.usable(maxAge: 120, now: model.nowNS).map(format) : nil
        return HStack {
            Text(key)
            Spacer(minLength: 8)
            if let value {
                if localized { Text(LocalizedStringKey(value)) }
                else { Text(verbatim: value).lineLimit(1).truncationMode(.middle) }
            } else { Text("ane_unavailable").foregroundStyle(.secondary) }
        }.help(reading?.source ?? "")
    }
}

struct ANEPowerHistoryView: View {
    @ObservedObject var model: ANEPanelModel
    @AppStorage(PreferenceKeys.chartHeight(namespace: "chart_ANE"))
    private var height = PreferenceDefaults.chartHeight
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            ANEHistoryPlot(history: model.powerHistory, nowNS: model.nowNS,
                           durationNS: model.historyPeriod.durationNS, maximumGapNS: model.maximumGapNS)
                .frame(height: min(120, max(30, height)))
                .padding(compact ? 2 : 8)
            HStack {
                Text("ane_power_on_time")
                Spacer()
                if let seconds = model.powerOnSeconds {
                    Text(seconds, format: .number.precision(.fractionLength(1)))
                    Text("ane_seconds")
                } else { Text("ane_insufficient_coverage").foregroundStyle(.secondary) }
            }
            HStack {
                Text("ane_power_on_share")
                Spacer()
                if let fraction = model.powerDutyCycle { Text(fraction, format: .percent.precision(.fractionLength(1))) }
                else { Text("ane_insufficient_coverage").foregroundStyle(.secondary) }
            }
            HStack {
                Text("ane_measurement_coverage")
                Spacer()
                Text(model.measurementCoverage, format: .percent.precision(.fractionLength(0)))
            }.foregroundStyle(.secondary)
            HStack {
                Text(LocalizedStringKey(model.historyPeriod.label))
                Spacer()
                Text("ane_history_gaps")
            }.font(.caption2).foregroundStyle(.secondary)
        }.font(.caption).monospacedDigit().help("ane_coverage_explanation")
    }
}

struct ANESettingsView: View {
    @ObservedObject var model: ANEPanelModel
    var history = false
    @AppStorage(PreferenceKeys.chartHeight(namespace: "chart_ANE"))
    private var height = PreferenceDefaults.chartHeight
    @AppStorage(PreferenceKeys.chartShowScale(namespace: "chart_ANE"))
    private var showScale = PreferenceDefaults.chartShowScale
    @AppStorage(PreferenceKeys.chartShowGrid(namespace: "chart_ANE"))
    private var showGrid = PreferenceDefaults.chartShowGrid
    @AppStorage(PreferenceKeys.chartLineWidth(namespace: "chart_ANE"))
    private var lineWidth = PreferenceDefaults.chartLineWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if history {
                Picker("ane_history_period", selection: Binding(get: { model.historyPeriod }, set: model.setHistoryPeriod)) {
                    ForEach(ANEHistoryPeriod.allCases, id: \.self) { period in
                        Text(LocalizedStringKey(period.label)).tag(period)
                    }
                }
                Toggle("chart_show_scale", isOn: $showScale)
                Toggle("chart_show_grid", isOn: $showGrid)
                Text("chart_height").font(.caption).foregroundStyle(.secondary)
                Slider(value: $height, in: 30...120, step: 10)
                Text("chart_line_width").font(.caption).foregroundStyle(.secondary)
                Slider(value: $lineWidth, in: 0.5...4, step: 0.5)
            } else {
                Picker("ane_update_interval", selection: Binding(get: { model.pollInterval }, set: model.setPollInterval)) {
                    ForEach(ANEPollInterval.allCases, id: \.self) { interval in
                        Text(interval.seconds, format: .number).tag(interval)
                    }
                }
                HStack {
                    Button(model.running ? "ane_pause" : "ane_start") { model.toggleRunning() }
                    Button("ane_rediscover") { model.rediscover() }
                }
            }
        }.padding(20).frame(width: 320)
    }
}

struct ANEHistoryPlot: View {
    let history: ANEHistory
    let nowNS: UInt64
    var durationNS: UInt64 = ANEHistory.durationNS
    var maximumGapNS: UInt64 = 2_500_000_000

    @AppStorage(PreferenceKeys.chartShowScale(namespace: "chart_ANE"))
    private var showScale = PreferenceDefaults.chartShowScale
    @AppStorage(PreferenceKeys.chartShowGrid(namespace: "chart_ANE"))
    private var showGrid = PreferenceDefaults.chartShowGrid
    @AppStorage(PreferenceKeys.chartLineWidth(namespace: "chart_ANE"))
    private var lineWidth = PreferenceDefaults.chartLineWidth

    var body: some View {
        HStack(spacing: 6) {
            if showScale {
            VStack { Text("ane_on"); Spacer(); Text("ane_off") }
                    .font(.system(size: 9)).foregroundStyle(.secondary)
                    .lineLimit(1).frame(width: 55, alignment: .trailing)
            }
            Canvas { context, size in
                let window = Double(durationNS)
                let start = Double(nowNS) - window
                // Shade unobserved time, including startup and gaps. Never extrapolate a live tail.
                var cursor = start
                for (left, right) in zip(history.points, history.points.dropFirst()) {
                    guard left.value != nil, right.value != nil,
                          right.timeNS > left.timeNS, right.timeNS - left.timeNS <= maximumGapNS else { continue }
                    let a = max(start, Double(left.timeNS)), b = min(Double(nowNS), Double(right.timeNS))
                    guard b > a else { continue }
                    if a > cursor {
                        context.fill(Path(CGRect(x: (cursor - start) / window * size.width, y: 0,
                                                 width: (a - cursor) / window * size.width, height: size.height)),
                                     with: .color(.secondary.opacity(0.1)))
                    }
                    cursor = max(cursor, b)
                }
                if cursor < Double(nowNS) {
                    context.fill(Path(CGRect(x: (cursor - start) / window * size.width, y: 0,
                                             width: (Double(nowNS) - cursor) / window * size.width, height: size.height)),
                                 with: .color(.secondary.opacity(0.1)))
                }
                for fraction in showGrid ? [CGFloat(0), 1] : [] {
                    var grid = Path()
                    grid.move(to: .init(x: 0, y: 2 + fraction * (size.height - 4)))
                    grid.addLine(to: .init(x: size.width, y: 2 + fraction * (size.height - 4)))
                    context.stroke(grid, with: .color(.primary.opacity(0.12)), style: .init(lineWidth: 0.5, dash: [3, 3]))
                }
                var path = Path()
                var previous: (ANEHistoryPoint, CGPoint)?
                for point in history.points {
                    guard let value = point.value else { previous = nil; continue }
                    let x = (Double(point.timeNS) - start) / window * size.width
                    let y = 2 + (1 - min(1, max(0, value))) * (size.height - 4)
                    let position = CGPoint(x: x, y: y)
                    if let before = previous, point.timeNS - before.0.timeNS <= maximumGapNS {
                        path.addLine(to: .init(x: position.x, y: before.1.y))
                        path.addLine(to: position)
                    } else { path.move(to: position) }
                    previous = (point, position)
                }
                context.stroke(path, with: .color(.accentColor), style: .init(lineWidth: lineWidth, lineJoin: .round))
            }.clipped()
        }
        .accessibilityLabel("ane_power_history")
    }
}
