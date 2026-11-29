//
//  UsageColorMode.swift
//  Vitals
//
//  Created by gd182 on 11/8/26.
//

nonisolated enum UsageColorMode: String, CaseIterable {
    case thresholds
    case accent

    static let defaultValue: Self = .thresholds
}
