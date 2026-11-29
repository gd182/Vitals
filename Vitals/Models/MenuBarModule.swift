//
//  GitHubRelease.swift
//  Vitals
//
//  Created by gd182 on 18/15/26.
//

import Foundation
import CoreGraphics

nonisolated enum MenuBarModule: CaseIterable, Hashable {
    case cpu
    case ram
    case gpu
    case ane

    var title: String {
        switch self {
        case .cpu:
            return "CPU"
        case .ram:
            return "RAM"
        case .gpu:
            return "GPU"
        case .ane:
            return "ANE"
        }
    }
}

nonisolated struct MenuBarLayout: Equatable {
    static let segmentWidth: CGFloat = 36
    let modules: [MenuBarModule]

    var width: CGFloat { CGFloat(modules.count) * Self.segmentWidth }

    func module(at point: CGPoint, in bounds: CGRect) -> MenuBarModule? {
        guard point.x.isFinite, point.y.isFinite,
              point.x >= bounds.minX, point.x < min(bounds.maxX, bounds.minX + width),
              point.y >= bounds.minY, point.y < bounds.maxY else { return nil }
        let index = Int((point.x - bounds.minX) / Self.segmentWidth)
        return modules[index]
    }

    func rect(for module: MenuBarModule, in bounds: CGRect) -> CGRect? {
        guard let index = modules.firstIndex(of: module) else { return nil }
        return CGRect(x: bounds.minX + CGFloat(index) * Self.segmentWidth,
                      y: bounds.minY, width: Self.segmentWidth, height: bounds.height)
    }
}
