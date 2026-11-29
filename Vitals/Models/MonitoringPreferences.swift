//
//  MonitoringPreferences.swift
//  Vitals
//
//  Created by gd182 on 10/2/26.
//

import Foundation

nonisolated struct MonitoringPreferences: Equatable {
    static let intervals: [Double] = [0.5, 1, 2, 3, 5, 10, 15, 30, 60]
    var foregroundInterval: TimeInterval
    var backgroundInterval: TimeInterval
    var processInterval: TimeInterval
    var temperatureInterval: TimeInterval
    var warningThreshold: Float
    var criticalThreshold: Float
    var ramShowSwap: Bool
    var ramShowMemoryPressure: Bool
    var ramDetailsVisible: Bool

    init(defaults: UserDefaults = .standard) {
        func interval(_ key: String, fallback: Double) -> Double {
            guard let number = defaults.object(forKey: key) as? NSNumber,
                  number.doubleValue.isFinite,
                  number.doubleValue > 0 else {
                return fallback
            }
            return min(60, max(0.5, number.doubleValue))
        }
        ramShowSwap = defaults.object(forKey: PreferenceKeys.ramShowSwap) as? Bool
            ?? PreferenceDefaults.ramShowSwap
        ramShowMemoryPressure = defaults.object(forKey: PreferenceKeys.ramShowMemoryPressure) as? Bool
            ?? PreferenceDefaults.ramShowMemoryPressure
        ramDetailsVisible = defaults.object(
            forKey: PreferenceKeys.blockVisibility(namespace: "RAM", blockID: "ram_details")
        ) as? Bool ?? PreferenceDefaults.blockVisible

        foregroundInterval = interval(PreferenceKeys.updateInterval, fallback: PreferenceDefaults.updateInterval)
        // Keep the existing user's cadence until they select a separate background interval.
        backgroundInterval = interval(
            PreferenceKeys.backgroundUpdateInterval,
            fallback: defaults.object(forKey: PreferenceKeys.updateInterval) == nil
                ? PreferenceDefaults.backgroundUpdateIntervalFallback
                : foregroundInterval
        )
        processInterval = interval(PreferenceKeys.processUpdateInterval, fallback: PreferenceDefaults.processUpdateInterval)
        temperatureInterval = interval(PreferenceKeys.temperatureUpdateInterval, fallback: PreferenceDefaults.temperatureUpdateInterval)

        func threshold(_ key: String, fallback: Float) -> Float {
            guard let number = defaults.object(forKey: key) as? NSNumber,
                  number.floatValue.isFinite else {
                return fallback
            }
            return min(100, max(0, number.floatValue))
        }

        warningThreshold = threshold(
            PreferenceKeys.warningThreshold,
            fallback: Float(PreferenceDefaults.warningThreshold)
        )
        criticalThreshold = max(
            warningThreshold,
            threshold(
                PreferenceKeys.criticalThreshold,
                fallback: Float(PreferenceDefaults.criticalThreshold)
            )
        )
    }
}
