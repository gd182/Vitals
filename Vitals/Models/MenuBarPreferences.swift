//
//  MenuBarPreferences.swift
//  Vitals
//
//  Created by gd182 on 24/11/26.
//

import Foundation

nonisolated struct MenuBarPreferences: Equatable {
    let cpu: Bool
    let ram: Bool
    let gpu: Bool
    let ane: Bool

    init(defaults: UserDefaults = .standard) {
        let cpu = defaults.object(forKey:
                PreferenceKeys.menuBarCPU) as? Bool
                ?? PreferenceDefaults.menuBarCPU
        let ram = defaults.object(forKey:
                PreferenceKeys.menuBarRAM) as? Bool
                ?? PreferenceDefaults.menuBarRAM
        let gpu = defaults.object(forKey:
                PreferenceKeys.menuBarGPU) as? Bool
                ?? PreferenceDefaults.menuBarGPU
        let ane = defaults.object(forKey:
                PreferenceKeys.menuBarANE) as? Bool
                ?? PreferenceDefaults.menuBarANE
        // Keep the app reachable even if stored preferences are invalid.
        self.cpu = cpu || (!ram && !gpu && !ane)
        self.ram = ram
        self.gpu = gpu
        self.ane = ane
    }
}
