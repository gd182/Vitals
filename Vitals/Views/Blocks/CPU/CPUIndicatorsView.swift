//
//  CPUIndicatorsView.swift
//  Vitals
//
//  Created by gd182 on 8/20/26.
//

import SwiftUI

struct CPUIndicatorsView: View {
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact
    @AppStorage(PreferenceKeys.cpuIndicatorStyle)
    private var indicatorStyle: IndicatorStyle = IndicatorStyle.defaultValue
    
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
