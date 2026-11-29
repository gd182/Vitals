//
//  PreferenceKeys.swift
//  Vitals
//
//  Created by gd182 on 11/27/26.
//

import Foundation

nonisolated enum PreferenceKeys {
    // Intervals
    static let updateInterval = "updateInterval"
    static let backgroundUpdateInterval = "backgroundUpdateInterval"
    static let processUpdateInterval = "processUpdateInterval"
    static let temperatureUpdateInterval = "temperatureUpdateInterval"

    // Thresholds
    static let warningThreshold = "warningThreshold"
    static let criticalThreshold = "criticalThreshold"

    // Appearance
    static let appearance = "appearance"
    static let panelWidth = "panelWidth"
    static let panelCompact = "panelCompact"
    static let panelSectionTitles = "panelSectionTitles"
    static let chartFill = "chartFill"

    // Ram
    static let ramShowSwap = "ramShowSwap"
    static let ramShowMemoryBreakdown = "ramShowMemoryBreakdown"
    static let ramShowMemoryPressure = "ramShowMemoryPressure"
    static let ramRepeatIndicatorValues = "ramRepeatIndicatorValues"

    // Indicators
    static let cpuIndicatorStyle = "cpuIndicatorStyle"
    static let ramIndicatorStyle = "ramIndicatorStyle"
    static let gpuIndicatorStyle = "gpuIndicatorStyle"

    // Processes
    static let cpuProcessVisibleRows = "cpuProcessVisibleRows"
    static let ramProcessVisibleRows = "ramProcessVisibleRows"
    static let expandedProcessAccess = "expandedProcessAccess"

    // Menu Bar
    static let menuBarOrder = "menuBarOrder"
    static let menuBarCPU = "menuBarCPU"
    static let menuBarRAM = "menuBarRAM"
    static let menuBarGPU = "menuBarGPU"
    static let menuBarANE = "menuBarANE"

    // Language and Setup
    static let appLanguage = "appLanguage"
    static let hasCompletedSetup = "hasCompletedSetup"

    // ANE
    static let aneHistoryPeriod = "aneHistoryPeriod"
    static let anePollIntervalMS = "anePollIntervalMS"

    // Dashboard

    static func blockOrder(namespace: String) -> String {
        "\(namespace).order"
    }

    static func blockVisibility(
        namespace: String,
        blockID: String
    ) -> String {
        "\(namespace).\(blockID).visible"
    }

    // Charts

    static func chartHeight(namespace: String) -> String {
        "\(namespace).height"
    }

    static func chartLineWidth(namespace: String) -> String {
        "\(namespace).lineWidth"
    }

    static func chartTransitionWidth(namespace: String) -> String {
        "\(namespace).transitionWidth"
    }

    static func chartShowScale(namespace: String) -> String {
        "\(namespace).showScale"
    }

    static func chartShowGrid(namespace: String) -> String {
        "\(namespace).showGrid"
    }

    // Color Mode

    static func colorMode(namespace: String) -> String {
        "\(namespace).colorMode"
    }

    // Software Updates

    static let automaticUpdateChecks = "automaticUpdateChecks"
    static let automaticUpdateCheckInterval = "automaticUpdateCheckInterval"
    static let includePrereleaseUpdates = "includePrereleaseUpdates"
    static let cachedUpdateRelease = "cachedUpdateRelease"
    static let lastSuccessfulUpdateCheck = "lastSuccessfulUpdateCheck"
    static let lastAutomaticUpdateAttempt = "lastAutomaticUpdateAttempt"
    static let skippedUpdateVersion = "skippedUpdateVersion"

    // Colors

    static let usageColorNormal = "usageColorNormal"
    static let usageColorWarning = "usageColorWarning"
    static let usageColorCritical = "usageColorCritical"
    static let syncChartColors = "syncChartColors"
    static let syncIndicatorColors = "syncIndicatorColors"
    static let chartColorMode = "chartColorMode"
    static let indicatorColorMode = "indicatorColorMode"
}

nonisolated enum PreferenceDefaults {
    // Monitoring
    static let updateInterval: Double = 1.0
    static let backgroundUpdateIntervalFallback: Double = 3.0
    static let processUpdateInterval: Double = 2.0
    static let temperatureUpdateInterval: Double = 3.0

    // Thresholds
    static let warningThreshold: Double = 50.0
    static let criticalThreshold: Double = 80.0

    // Appearance
    static let appearance: String = "system"
    static let panelWidth: Double = 360.0
    static let panelCompact: Bool = true
    static let panelSectionTitles: Bool = true

    // Charts
    static let chartFill: Bool = true
    static let chartHeight: Double = 60.0
    static let chartLineWidth: Double = 1.5
    static let chartTransitionWidth: Double = 20.0
    static let chartShowScale: Bool = true
    static let chartShowGrid: Bool = true

    // Dashboard
    static let blockVisible: Bool = true
    static let blockOrder: [String] = []

    // RAM
    static let ramShowSwap: Bool = true
    static let ramShowMemoryBreakdown: Bool = true
    static let ramShowMemoryPressure: Bool = true
    static let ramRepeatIndicatorValues: Bool = true

    // Menu Bar
    static let menuBarOrder: [String] = ["CPU", "RAM", "GPU", "ANE"]
    static let menuBarCPU: Bool = true
    static let menuBarRAM: Bool = true
    static let menuBarGPU: Bool = true
    static let menuBarANE: Bool = false

    // Processes
    static let expandedProcessAccess: Bool = false

    // Language and Setup
    static let appLanguage: String = "en"
    static let hasCompletedSetup: Bool = false

    // Software Updates
    static let automaticUpdateChecks: Bool = false
    static let includePrereleaseUpdates: Bool = false

    // Colors
    static let syncChartColors: Bool = false
    static let syncIndicatorColors: Bool = true
}
