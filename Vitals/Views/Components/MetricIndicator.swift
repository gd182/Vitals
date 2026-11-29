//
//  MetricIndicator.swift
//  Vitals
//
//  Created by gd182 on 11/8/26.
//

import SwiftUI

struct MetricIndicator: View {
    let style: IndicatorStyle
    let value: Double?
    let text: String
    let label: LocalizedStringKey
    var metric: IndicatorMetric = .cpuUsage
    var numericText: String? = nil
    var numericSubtitle: Text? = nil
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact

    var body: some View {
        Group {
            switch style {
            case .ring:
                CircularIndicator(value: value, text: text, label: label, metric: metric)
            case .value:
                VStack(spacing: 4) {
                    Text(verbatim: numericText ?? text)
                        .font(compact ? .title2.bold() : .title.bold())
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    (numericSubtitle ?? Text(label))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
