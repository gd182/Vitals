//
//  RAMIndicatorsView.swift
//  Vitals
//
//  Created by Алексей on 8/22/26.
//

import SwiftUI


struct RAMIndicatorsView: View {
    @AppStorage("ramIndicatorStyle")
        private var ramIndicatorStyle: IndicatorStyle = .ring
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage("panelCompact") private var compact = true
    
    var body: some View {
        HStack {
            MetricIndicator(
                style: ramIndicatorStyle,
                value: Double(vm.memoryPercent),
                text: String(format: "%.0f%%", vm.memoryPercent),
                label: "RAM",
                metric: .ramUsage,
                numericText: ramIndicatorStyle == .value ? Format.formatBytes(vm.memoryUsedBytes) : nil,
                numericSubtitle: ramIndicatorStyle == .value
                    ? Text("memory_total") + Text(verbatim: " " + Format.formatBytes(vm.memoryTotalBytes))
                    : nil
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, compact ? 4 : 8)
    }
}
