//
//  UsageColorPreferences.swift
//  Vitals
//
//  Created by gd182 on 11/2/26.
//

import SwiftUI

enum UsageColorGroup {
    case charts, indicators

    var namespaces: [String] {
        switch self {
        case .charts: ["chart_CPU", "chart_RAM", "chart_GPU_utl", "chart_GPU_render", "chart_GPU_tiler", "chart_GPU_ane"]
        case .indicators: IndicatorMetric.allCases.map(\.namespace)
        }
    }
}

private struct IndividualColorModes: DynamicProperty {
    private let namespaces: [String]
    @AppStorage private var first: UsageColorMode
    @AppStorage private var second: UsageColorMode
    @AppStorage private var third: UsageColorMode
    @AppStorage private var fourth: UsageColorMode
    @AppStorage private var fifth: UsageColorMode
    @AppStorage private var sixth: UsageColorMode

    init(group: UsageColorGroup, store: UserDefaults?) {
        namespaces = group.namespaces
        let keys = group.namespaces.map { PreferenceKeys.colorMode(namespace: $0) }
        _first = AppStorage(wrappedValue: UsageColorMode.defaultValue, keys[0], store: store)
        _second = AppStorage(wrappedValue: UsageColorMode.defaultValue, keys[1], store: store)
        _third = AppStorage(wrappedValue: UsageColorMode.defaultValue, keys[2], store: store)
        _fourth = AppStorage(wrappedValue: UsageColorMode.defaultValue, keys[3], store: store)
        _fifth = AppStorage(wrappedValue: UsageColorMode.defaultValue, keys[4], store: store)
        _sixth = AppStorage(wrappedValue: UsageColorMode.defaultValue, keys[5], store: store)
    }

    func setAll(_ mode: UsageColorMode) {
        set(mode, for: Set(namespaces))
    }

    func set(_ mode: UsageColorMode, for selected: Set<String>) {
        if selected.contains(namespaces[0]) { first = mode }
        if selected.contains(namespaces[1]) { second = mode }
        if selected.contains(namespaces[2]) { third = mode }
        if selected.contains(namespaces[3]) { fourth = mode }
        if selected.contains(namespaces[4]) { fifth = mode }
        if selected.contains(namespaces[5]) { sixth = mode }
    }
}

struct UsageColorPreferences: DynamicProperty {
    @AppStorage private var synchronized: Bool
    @AppStorage private var sharedMode: UsageColorMode
    @AppStorage private var localMode: UsageColorMode
    private var individualModes: IndividualColorModes
    init(group: UsageColorGroup, namespace: String, store: UserDefaults? = nil) {
        _synchronized = AppStorage(
            wrappedValue: group == .charts ? PreferenceDefaults.syncChartColors : PreferenceDefaults.syncIndicatorColors,
            group == .charts ? PreferenceKeys.syncChartColors : PreferenceKeys.syncIndicatorColors,
            store: store
        )
        _sharedMode = AppStorage(
            wrappedValue: UsageColorMode.defaultValue,
            group == .charts ? PreferenceKeys.chartColorMode : PreferenceKeys.indicatorColorMode,
            store: store
        )
        _localMode = AppStorage(
            wrappedValue: UsageColorMode.defaultValue,
            PreferenceKeys.colorMode(namespace: namespace),
            store: store
        )
        individualModes = IndividualColorModes(group: group, store: store)
    }

    var mode: UsageColorMode {
        get { synchronized ? sharedMode : localMode }
        nonmutating set {
            if synchronized { sharedMode = newValue } else { localMode = newValue }
        }
    }

    var modeBinding: Binding<UsageColorMode> {
        Binding(get: { mode }, set: { mode = $0 })
    }

    func resetModes(for namespaces: [String]) {
        if synchronized {
            sharedMode = UsageColorMode.defaultValue
        } else {
            individualModes.set(UsageColorMode.defaultValue, for: Set(namespaces))
        }
    }

    var synchronizationBinding: Binding<Bool> {
        Binding(get: { synchronized }, set: { enabled in
            guard enabled != synchronized else { return }
            if enabled {
                sharedMode = mode
            } else {
                // Preserve the displayed mode before switching every member to independent storage.
                individualModes.setAll(sharedMode)
                localMode = sharedMode
            }
            synchronized = enabled
        })
    }
}
