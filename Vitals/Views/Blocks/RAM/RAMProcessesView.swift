//
//  RAMProcessesView.swift
//  Vitals
//
//  Created by gd182 on 8/22/26.
//

import SwiftUI

struct RAMProcessesView: View {
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage(PreferenceKeys.ramProcessVisibleRows)
    private var visibleRows = ProcessListLayout.defaultVisibleRows

    var body: some View {
        VStack(spacing: 0) {
            ProcessAccessNotice()
            ProcessListView(state: vm.ramProcessState, processes: vm.topProcessesByRAM, visibleRows: visibleRows) { process in
                Format.formatBytes(UInt64(max(0, process.value)))
            }
        }
        .onAppear { vm.isMonitoringProcessesRAM = true }
        .onDisappear { vm.isMonitoringProcessesRAM = false }
    }
}
