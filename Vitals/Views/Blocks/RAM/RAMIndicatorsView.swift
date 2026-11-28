//
//  RAMIndicatorsView.swift
//  Vitals
//
//  Created by gd182 on 8/22/26.
//

import SwiftUI


struct RAMIndicatorsView: View {
    @AppStorage(PreferenceKeys.ramIndicatorStyle)
    private var ramIndicatorStyle: IndicatorStyle = IndicatorStyle.defaultValue
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact
    
    var body: some View {
        HStack {
            MetricIndicator(
                style: ramIndicatorStyle,
                value: vm.memoryAvailable ? Double(vm.memoryPercent) : nil,
                text: vm.memoryAvailable ? String(format: "%.0f%%", vm.memoryPercent) : "N/A",
                label: "RAM",
                metric: .ramUsage,
                numericText: ramIndicatorStyle == .value ? (vm.memoryAvailable ? Format.formatBytes(vm.memoryUsedBytes) : "N/A") : nil,
                numericSubtitle: ramIndicatorStyle == .value
                    ? Text("memory_total") + Text(verbatim: " " + Format.formatBytes(vm.memoryTotalBytes))
                    : nil
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, compact ? 4 : 8)
    }
}
