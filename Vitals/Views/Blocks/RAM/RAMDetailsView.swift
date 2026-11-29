//
//  RAMDetailsView.swift
//  Vitals
//
//  Created by gd182 on 8/22/26.
//

import SwiftUI

struct RAMDetailsView: View {
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact
    @AppStorage(PreferenceKeys.ramShowSwap)
    private var showSwap = PreferenceDefaults.ramShowSwap
    @AppStorage(PreferenceKeys.ramShowMemoryPressure)
    private var showMemoryPressure = PreferenceDefaults.ramShowMemoryPressure
    @AppStorage(PreferenceKeys.ramShowMemoryBreakdown)
    private var showBreakdown = PreferenceDefaults.ramShowMemoryBreakdown
    let indicatorsVisible: Bool

    @AppStorage(PreferenceKeys.ramIndicatorStyle)
    private var indicatorStyle: IndicatorStyle = IndicatorStyle.defaultValue

    @AppStorage(PreferenceKeys.ramRepeatIndicatorValues)
    private var repeatIndicatorValues = PreferenceDefaults.ramRepeatIndicatorValues

    private var showsUsedAndTotal: Bool {
        RAMDetailsLayout.showsUsedAndTotal(
            indicatorStyle: indicatorStyle,
            indicatorsVisible: indicatorsVisible,
            repeatIndicatorValues: repeatIndicatorValues
        )
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            if showsUsedAndTotal {
                HStack {
                    Text("memory_used")
                    Spacer()
                    Text(vm.memoryAvailable ? Format.formatBytes(vm.memoryUsedBytes) : "N/A")
                }
            }
            HStack {
                MetricHelpLabel(title: "memory_available", topic: .memoryAvailable)
                Spacer()
                Text(vm.memoryAvailable ? Format.formatBytes(vm.memoryTotalBytes >= vm.memoryUsedBytes ? vm.memoryTotalBytes - vm.memoryUsedBytes : 0) : "N/A")
            }
            if showsUsedAndTotal {
                HStack {
                    Text("memory_total")
                    Spacer()
                    Text(vm.memoryTotalBytes > 0 ? Format.formatBytes(vm.memoryTotalBytes) : "N/A")
                }
            }
            if showBreakdown {
                memoryRow("memory_app", vm.memoryAppBytes)
                memoryRow("memory_wired", vm.memoryWiredBytes, help: .memoryWired)
                memoryRow("memory_compressed", vm.memoryCompressedBytes)
                memoryRow("memory_cached", vm.memoryCachedBytes, help: .memoryCached)
            }
            if showSwap {
                HStack {
                    MetricHelpLabel(title: "memory_swap_used", topic: .memorySwap)
                    Spacer()

                    if let swapUsedBytes = vm.swapUsedBytes {
                        Text(Format.formatBytes(swapUsedBytes))
                    } else {
                        Text("N/A")
                    }
                }
            }
            if showMemoryPressure {
                HStack {
                    MetricHelpLabel(title: "memory_pressure", topic: .memoryPressure)
                    Spacer()

                    switch vm.memoryPressure {
                        case .normal:
                            Text("memory_pressure_normal")
                                .foregroundStyle(.green)
                        case .warning:
                            Text("memory_pressure_warning")
                                .foregroundStyle(.yellow)
                        case .critical:
                            Text("memory_pressure_critical")
                                .foregroundStyle(.red)
                        case .unknown:
                            Text("N/A")
                                .foregroundStyle(.secondary)
                        @unknown default:
                            Text("N/A")
                                .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .font(.caption)
        .monospacedDigit()
    }
    private func memoryRow(_ title: LocalizedStringKey, _ bytes: UInt64, help: MetricHelpTopic? = nil) -> some View {
        HStack {
            if let help { MetricHelpLabel(title: title, topic: help) }
            else { Text(title) }
            Spacer()
            Text(vm.memoryAvailable ? Format.formatBytes(bytes) : "N/A")
        }
    }

}
