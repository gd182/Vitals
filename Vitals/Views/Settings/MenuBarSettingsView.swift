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
    @AppStorage("menuBarCPU") private var cpu = true
    @AppStorage("menuBarRAM") private var ram = true
    @AppStorage("menuBarGPU") private var gpu = true
    @AppStorage("menuBarANE") private var ane = false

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
