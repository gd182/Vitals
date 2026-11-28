//
//  ANEPanelModel.swift
//  Vitals
//
//  Created by gd182 on 11/24/26.
//

import Foundation
import Combine

@MainActor
final class ANEPanelModel: ObservableObject {
    @Published private(set) var snapshot: ANESnapshot?
    @Published private(set) var running = false
    @Published private(set) var statusKey = "ane_stopped"
    @Published private(set) var error: String?
    @Published private(set) var nowNS = ANEClock.continuousNS()
    @Published private(set) var powerHistory = ANEHistory()
    @Published private(set) var historyPeriod: ANEHistoryPeriod
    @Published private(set) var pollInterval: ANEPollInterval
    var powerMaxAge: Double { max(1, pollInterval.seconds * 3) }
    var maximumGapNS: UInt64 { UInt64(pollInterval.rawValue) * 2_500_000 }
    private var nextPollNS: UInt64?
    var onSchedulingChange: (() -> Void)?
    private let session: ANEMonitorSession
    private let defaults: UserDefaults
    private var token = UUID()
    private var visible = false
    private var paused = false
    private var sleeping = false

    init(session: ANEMonitorSession, defaults: UserDefaults = .standard) {
        historyPeriod = ANEHistoryPeriod(rawValue: defaults.integer(forKey: PreferenceKeys.aneHistoryPeriod)) ?? ANEHistoryPeriod.defaultValue
        pollInterval = ANEPollInterval(rawValue: defaults.integer(forKey: PreferenceKeys.anePollIntervalMS)) ?? ANEPollInterval.defaultValue
        self.session = session
        self.defaults = defaults
    }

    func setVisible(_ value: Bool) {
        guard visible != value else { return }
        visible = value
        if value && !paused && !sleeping { start() }
        else if !value { stop() }
    }

    func toggleRunning() {
        if running { paused = true; stop() }
        else { paused = false; if visible && !sleeping { start() } }
    }

    func setHistoryPeriod(_ value: ANEHistoryPeriod) {
        guard historyPeriod != value else { return }
        historyPeriod = value
        defaults.set(value.rawValue, forKey: PreferenceKeys.aneHistoryPeriod)
        rediscover()
    }

    func setPollInterval(_ value: ANEPollInterval) {
        guard pollInterval != value else { return }
        pollInterval = value
        defaults.set(value.rawValue, forKey: PreferenceKeys.anePollIntervalMS)
        rediscover()
    }

    var powerCoverage: ANEHistory.PowerCoverage {
        powerHistory.powerCoverage(at: nowNS, durationNS: historyPeriod.durationNS, maximumGapNS: maximumGapNS)
    }

    var measurementCoverage: Double { powerOn != nil ? powerCoverage.coverage : 0 }
    var powerOnSeconds: Double? { powerOn != nil && powerCoverage.onFraction != nil ? powerCoverage.onSeconds : nil }
    var powerDutyCycle: Double? { powerOn != nil ? powerCoverage.onFraction : nil }

    private func start() {
        guard visible && !paused && !sleeping else { return }
        nextPollNS = nil
        token = UUID()
        let current = token
        running = true
        snapshot = nil
        error = nil
        statusKey = "ane_warming_up"
        powerHistory.append(nil, at: ANEClock.continuousNS())
        do {
            try session.start(configuration: .init(powerIntervalMS: UInt32(pollInterval.rawValue)), token: current,
                              handler: { [weak self] id, event in
                Task { @MainActor [weak self] in
                    guard let self, self.running, self.token == id else { return }
                    switch event {
                    case .snapshot(let snapshot): self.accept(snapshot)
                    case .error(let message):
                        self.error = message
                        self.snapshot = nil
                        self.powerHistory.append(nil, at: ANEClock.continuousNS())
                        self.statusKey = "ane_read_error"
                    case .reset:
                        self.snapshot = nil
                        self.powerHistory.append(nil, at: ANEClock.continuousNS())
                    }
                }
            }, completion: { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self, self.token == current else { return }
                    if case .failure(let failure) = result {
                        self.running = false
                        self.error = failure.localizedDescription
                        self.statusKey = "ane_read_error"
                        self.onSchedulingChange?()
                    }
                }
            })
            nextPollNS = ANEClock.continuousNS() + UInt64(pollInterval.rawValue) * 1_000_000
            session.poll()
        } catch {
            running = false
            self.error = error.localizedDescription
            statusKey = "ane_read_error"
        }
        onSchedulingChange?()
    }

    private func accept(_ value: ANESnapshot) {
        nowNS = ANEClock.continuousNS()
        if let previous = snapshot, previous.power.registryID != value.power.registryID {
            powerHistory = ANEHistory()
        }
        snapshot = value
        error = nil
        statusKey = qualityKey(value.power.on.quality, time: value.power.on.time, maxAge: powerMaxAge)
        powerHistory.append(value.power.on.usable(maxAge: powerMaxAge, now: nowNS).map { $0 ? 1 : 0 },
                            at: value.power.on.time.continuousNS)
    }

    func tick() {
        guard running else { return }
        nowNS = ANEClock.continuousNS()
        powerHistory.prune(at: nowNS)
        let intervalNS = UInt64(pollInterval.rawValue) * 1_000_000
        // A slightly early timer delivery must not skip a whole sampling period.
        let toleranceNS = min(50_000_000, intervalNS / 20)
        let deadline = nextPollNS ?? nowNS
        if nowNS < deadline && deadline - nowNS > toleranceNS { return }
        let periods = nowNS >= deadline ? (nowNS - deadline) / intervalNS + 1 : 1
        nextPollNS = deadline + periods * intervalNS
        session.poll()
    }

    func rediscover() {
        powerHistory = ANEHistory()
        snapshot = nil
        if running { start() }
    }

    func stop() {
        token = UUID()
        running = false
        snapshot = nil
        error = nil
        statusKey = sleeping ? "ane_sleeping" : "ane_stopped"
        powerHistory.append(nil, at: ANEClock.continuousNS())
        session.stop()
        onSchedulingChange?()
    }

    func willSleep() { sleeping = true; stop() }
    func didWake() {
        sleeping = false
        powerHistory = ANEHistory()
        if visible && !paused { start() }
    }

    var powerOn: Bool? { running && error == nil ? snapshot?.power.on.usable(maxAge: powerMaxAge, now: nowNS) : nil }

    func qualityKey(_ quality: ANEQuality?, time: ANETimestamp?, maxAge: Double) -> String {
        if !running { return statusKey }
        if error != nil { return "ane_read_error" }
        if let time, time.ageSeconds(at: nowNS) > maxAge { return "ane_stale" }
        switch quality?.status {
        case .ok: return "ane_available"
        case .permissionDenied: return "ane_access_denied"
        case .invalidData: return "ane_invalid_data"
        case .warmingUp: return "ane_warming_up"
        default: return "ane_unavailable"
        }
    }

    deinit { session.stop() }
}
