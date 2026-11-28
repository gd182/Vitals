//
//  GPUIndicatorsView.swift
//  Vitals
//
//  Created by gd182 on 8/20/26.
//

import SwiftUI

struct GPUIndicatorsView: View {
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact
    @AppStorage(PreferenceKeys.gpuIndicatorStyle)
    private var indicatorStyle: IndicatorStyle = IndicatorStyle.defaultValue
    
    var body: some View {
        HStack {
            MetricIndicator(
                style: indicatorStyle,
                value: vm.gpuRenderUtilizationState == .available ? Double(vm.gpuRenderUtilization) : nil,
                text: vm.gpuRenderUtilizationState == .available ? String(format: "%.0f%%", vm.gpuRenderUtilization) : "N/A",
                label: "gpu_label_render", metric: .gpuRender
            )
            .help(LocalizedStringKey(vm.gpuRenderUtilizationState.messageKey))
            .frame(maxWidth: .infinity)
            MetricIndicator(
                style: indicatorStyle,
                value: vm.gpuUtilizationState == .available ? Double(vm.gpuUtilization) : nil,
                text: vm.gpuUtilizationState == .available ? String(format: "%.0f%%", vm.gpuUtilization) : "N/A",
                label: "gpu_label_util", metric: .gpuUsage
            )
            .help(LocalizedStringKey(vm.gpuUtilizationState.messageKey))
            .frame(maxWidth: .infinity)
            MetricIndicator(
                style: indicatorStyle,
                value: vm.gpuTilerUtilizationState == .available ? Double(vm.gpuTilerUtilization) : nil,
                text: vm.gpuTilerUtilizationState == .available ? String(format: "%.0f%%", vm.gpuTilerUtilization) : "N/A",
                label: "gpu_label_tiler", metric: .gpuTiler
            )
            .help(LocalizedStringKey(vm.gpuTilerUtilizationState.messageKey))
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, compact ? 4 : 8)
    }
}
