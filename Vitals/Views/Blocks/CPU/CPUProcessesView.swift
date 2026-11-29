//
//  CPUProcessesView.swift
//  Vitals
//
//  Created by gd182 on 8/23/26.
//

import SwiftUI

struct CPUProcessesView: View {
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage(PreferenceKeys.cpuProcessVisibleRows)
    private var visibleRows = ProcessListLayout.defaultVisibleRows

    var body: some View {
        VStack(spacing: 0) {
            ProcessAccessNotice()
            ProcessListView(state: vm.cpuProcessState, processes: vm.topProcessesByCPU, visibleRows: visibleRows) { process in
                String(format: "%.1f%%", process.value)
            }
        }
        .onAppear { vm.isMonitoringProcessesCPU = true }
        .onDisappear { vm.isMonitoringProcessesCPU = false }
    }
}
