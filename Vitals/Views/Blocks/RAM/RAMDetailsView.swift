//
//  RAMDetailsView.swift
//  Vitals
//
//  Created by Алексей on 8/22/26.
//

import SwiftUI

struct RAMDetailsView: View {
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage("panelCompact") private var compact = true
    @AppStorage("ramShowSwap") private var showSwap = true
    @AppStorage("ramShowMemoryPressure") private var showMemoryPressure = true
    @AppStorage("ramShowMemoryBreakdown") private var showBreakdown = true
    let indicatorsVisible: Bool

    @AppStorage("ramIndicatorStyle")
    private var indicatorStyle: IndicatorStyle = .ring

    @AppStorage("ramRepeatIndicatorValues")
    private var repeatIndicatorValues = true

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
