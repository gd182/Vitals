//
//  GitHubRelease.swift
//  Vitals
//
//  Created by gd182 on 18/15/26.
//

nonisolated enum MenuBarModule: Hashable {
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
