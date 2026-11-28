//
//  MenuBarSettingsView.swift
//  Vitals
//
//  Created by gd182 on 10/2/26.
//

import SwiftUI

struct MenuBarSettingsView: View {
    var body: some View {
        Form {
            MenuBarModuleControls()
        }
        .formStyle(.grouped)
    }
}

struct MenuBarModuleControls: View {
    @AppStorage(PreferenceKeys.menuBarCPU)
    private var cpu = PreferenceDefaults.menuBarCPU
    @AppStorage(PreferenceKeys.menuBarRAM)
    private var ram = PreferenceDefaults.menuBarRAM
    @AppStorage(PreferenceKeys.menuBarGPU)
    private var gpu = PreferenceDefaults.menuBarGPU
    @AppStorage(PreferenceKeys.menuBarANE)
    private var ane = PreferenceDefaults.menuBarANE

    var body: some View {
        Section("settings_modules") {
            Toggle("CPU", isOn: $cpu).disabled(cpu && !ram && !gpu && !ane)
            Toggle("RAM", isOn: $ram).disabled(ram && !cpu && !gpu && !ane)
            Toggle("GPU", isOn: $gpu).disabled(gpu && !cpu && !ram && !ane)
            Toggle("ANE / Neural Engine", isOn: $ane).disabled(ane && !cpu && !ram && !gpu)
        }
        .onAppear {
            if !cpu && !ram && !gpu && !ane { cpu = true }
        }
    }
}
