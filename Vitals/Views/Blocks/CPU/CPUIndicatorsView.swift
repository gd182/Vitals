//
//  CPUIndicatorsView.swift
//  Vitals
//
//  Created by Алексей on 8/20/26.
//

import SwiftUI

struct CPUIndicatorsView: View {
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage("panelCompact") private var compact = true
    @AppStorage("cpuIndicatorStyle") private var indicatorStyle: IndicatorStyle = .ring
    
    var body: some View {
        HStack {
            MetricIndicator(
                style: indicatorStyle,
                value: vm.cpuTemperature.map(Double.init),
                text: vm.cpuTemperature.map { String(format: "%.0fC", $0) } ?? "N/A",
                label: "cpu_temperature", metric: .cpuTemperature
            )
            .frame(maxWidth: .infinity)
            MetricIndicator(
                style: indicatorStyle,
                value: Double(vm.cpuUsage),
                text: String(format: "%.0f%%", vm.cpuUsage),
                label: "CPU", metric: .cpuUsage
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, compact ? 4 : 8)
        .onAppear { vm.isMonitoringTemperature = true }
        .onDisappear { vm.isMonitoringTemperature = false }
    }
}
