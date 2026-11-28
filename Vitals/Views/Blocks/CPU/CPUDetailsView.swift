//
//  CPUDetailsView.swift
//  Vitals
//
//  Created by gd182 on 8/20/26.
//

import SwiftUI

struct CPUDetailsView: View {
    @EnvironmentObject var vm: SystemViewModel
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact
    
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            HStack {
                Text("cpu_system")
                Spacer()
                Text(String(format: "%.1f%%", vm.cpuSystem))
            }
            HStack {
                Text("cpu_user")
                Spacer()
                Text(String(format: "%.1f%%", vm.cpuUser))
            }
            HStack {
                Text("cpu_idle")
                Spacer()
                Text(String(format: "%.1f%%", vm.cpuIdle))
            }
        }
        .font(.caption)
        .monospacedDigit()
    }
}
