//
//  ANEHistory.swift
//  Vitals
//
//  Created by gd182 on 11/24/26.
//

import Foundation

nonisolated struct ANEHistoryPoint: Sendable {
    let timeNS: UInt64
    let value: Double?
}

nonisolated struct ANEHistory: Sendable {
    private(set) var points: [ANEHistoryPoint] = []
    static let durationNS: UInt64 = 60_000_000_000
    static let retentionNS: UInt64 = 300_000_000_000

    mutating func append(_ value: Double?, at time: UInt64) {
        guard points.last.map({ time > $0.timeNS }) ?? true else { return }
        points.append(.init(timeNS: time, value: value.flatMap { $0.isFinite ? $0 : nil }))
        prune(at: time)
    }

    mutating func prune(at now: UInt64) {
        let start = now > Self.retentionNS ? now - Self.retentionNS : 0
        // Retain one boundary sample; never connect through an unknown point.
        while points.count > 1 && points[1].timeNS < start { points.removeFirst() }
        if points.count > 640 { points.removeFirst(points.count - 640) }
    }

    struct PowerCoverage: Sendable {
        let coveredSeconds: Double
        let onSeconds: Double
        let windowSeconds: Double
        var coverage: Double { min(1, coveredSeconds / windowSeconds) }
        var onFraction: Double? { coverage >= 0.8 ? onSeconds / coveredSeconds : nil }
    }

    func powerCoverage(at now: UInt64, durationNS: UInt64 = Self.durationNS, maximumGapNS: UInt64 = 2_500_000_000) -> PowerCoverage {
        let windowStart = now > durationNS ? now - durationNS : 0
        var covered: UInt64 = 0
        var on: UInt64 = 0
        for (left, right) in zip(points, points.dropFirst()) {
            guard let value = left.value, right.value != nil,
                  right.timeNS > left.timeNS, right.timeNS - left.timeNS <= maximumGapNS else { continue }
            let start = max(windowStart, left.timeNS), end = min(now, right.timeNS)
            guard end > start else { continue }
            covered += end - start
            if value == 1 { on += end - start }
        }
        return .init(coveredSeconds: Double(covered) / 1e9, onSeconds: Double(on) / 1e9, windowSeconds: Double(durationNS) / 1e9)
    }
}

nonisolated enum ANEHistoryPeriod: Int, CaseIterable, Sendable {
    case minute = 60, fiveMinutes = 300

    static let defaultValue: Self = .minute

    var durationNS: UInt64 { UInt64(rawValue) * 1_000_000_000 }
    var label: String { self == .minute ? "ane_period_minute" : "ane_period_five_minutes" }
}

nonisolated enum ANEPollInterval: Int, CaseIterable, Sendable {
    case fast = 500, normal = 1000, relaxed = 2000

    static let defaultValue: Self = .normal

    var seconds: Double { Double(rawValue) / 1000 }
}
