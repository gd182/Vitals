//
//  ThresholdsSettingsView.swift
//  Vitals
//
//  Created by gd182 on 7/30/26.
//

import SwiftUI

struct ThresholdsSettingsView: View {
    private var palette = UsagePalette()
    
    @AppStorage(PreferenceKeys.warningThreshold)
    var warningThreshold: Double = PreferenceDefaults.warningThreshold
    @AppStorage(PreferenceKeys.criticalThreshold)
    var criticalThreshold: Double = PreferenceDefaults.criticalThreshold

    init() {}
    
    var body: some View {
        Form {
            HStack {
                Circle().fill(palette.color(for: .warning)).frame(width: 8, height: 8)
                Text("threshold_warning").frame(maxWidth: .infinity, alignment: .leading)
                Slider(value: $warningThreshold, in: 0...100, step: 1)
                    .onChange(of: warningThreshold) { _, newValue in
                        if newValue > criticalThreshold {
                            criticalThreshold = newValue
                        }
                    }
                    .frame(maxWidth: 200)
                Text(String(format: "%.0f%%", warningThreshold)).frame(width: 40)
            }
            HStack {
                Circle().fill(palette.color(for: .critical)).frame(width: 8, height: 8)
                Text("threshold_critical").frame(maxWidth: .infinity, alignment: .leading)
                Slider(value: $criticalThreshold, in: 0...100, step: 1)
                    .onChange(of: criticalThreshold) { _, newValue in
                        if newValue < warningThreshold {
                            warningThreshold = newValue
                        }
                    }
                    .frame(maxWidth: 200)
                Text(String(format: "%.0f%%", criticalThreshold)).frame(width: 40)
            }
        }
        .formStyle(.grouped)
    }
}
