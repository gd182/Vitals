//
//  IndicatorStyle.swift
//  Vitals
//
//  Created by gd182 on 10/24/26.
//

nonisolated enum IndicatorStyle: String, CaseIterable {
    case ring
    case value

    static let defaultValue: Self = .ring
}
