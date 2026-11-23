import Foundation

nonisolated private final class BackendProbe: @unchecked Sendable {
    let lock = NSLock()
    var reads = 0
    var closes = 0
    var resets = 0
    var data: Data
    var delay: TimeInterval = 0
    init(_ data: Data) { self.data = data }
    func counts() -> (Int, Int, Int) { lock.lock(); defer { lock.unlock() }; return (reads, closes, resets) }
}

nonisolated private final class FixtureBackend: ANEMonitorBackend, @unchecked Sendable {
    let probe: BackendProbe
    init(_ probe: BackendProbe) { self.probe = probe }
    func read() throws -> Data {
        probe.lock.lock(); probe.reads += 1; let data = probe.data; let delay = probe.delay; probe.lock.unlock()
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        return data
    }
    func reset() { probe.lock.lock(); probe.resets += 1; probe.lock.unlock() }
    func close() { probe.lock.lock(); probe.closes += 1; probe.lock.unlock() }
}

@main @MainActor
struct ANETabTests {
    static func fixture(_ path: String, power: Bool?, status: String = "ok") throws -> Data {
        let input = try Data(contentsOf: URL(fileURLWithPath: path))
        let now = ANEClock.continuousNS()
        func refresh(_ value: Any) -> Any {
            if var object = value as? [String: Any] {
                if object["continuous_ns"] != nil {
                    object["continuous_ns"] = String(now)
                    object["uptime_ns"] = String(now)
                    object["wall_unix_ns"] = String(UInt64(Date().timeIntervalSince1970 * 1e9))
                }
                return object.mapValues(refresh)
            }
            if let array = value as? [Any] { return array.map(refresh) }
            return value
        }
        var root = refresh(try JSONSerialization.jsonObject(with: input)) as! [String: Any]
        var source = root["power"] as! [String: Any]
        var on = source["on"] as! [String: Any]
        on["value"] = power.map { $0 as Any } ?? NSNull()
        on["quality"] = ["status": status, "detail": "fixture", "native_error": NSNull()]
        source["on"] = on; root["power"] = source
        return try JSONSerialization.data(withJSONObject: root)
    }

    static func wait(_ condition: @escaping @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(4)
        while !condition() && Date() < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        precondition(condition(), "Asynchronous condition timed out")
    }

    static func main() async throws {
        let path = CommandLine.arguments[1]
        let off = try ANESnapshot.decode(fixture(path, power: false))
        assert(off.power.on.usable(maxAge: 3) == false)
        let unknown = try ANESnapshot.decode(fixture(path, power: nil, status: "permissionDenied"))
        assert(unknown.power.on.value == nil && unknown.power.on.quality.status == .permissionDenied)
        assert(off.hardware.devices.first?.architecture == nil)
        history()
        let suite = "VitalsTests.ANETab.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let probe = BackendProbe(try fixture(path, power: true))
        let session = ANEMonitorSession(factory: { _ in FixtureBackend(probe) })
        let model = ANEPanelModel(session: session, defaults: defaults)
        assert(!model.running && probe.counts().0 == 0, "No polling before explicitly opening ANE")
        model.setVisible(true)
        await wait { model.powerOn == true }
        model.setVisible(true)
        assert(probe.counts().0 == 1)
        // A normal timer may arrive slightly before its nominal interval.
        try await Task.sleep(for: .milliseconds(970))
        model.tick()
        await wait { probe.counts().0 == 2 }
        assert(model.powerHistory.points.count == 1, "Cached source timestamps must not become new windows")
        model.willSleep()
        assert(!model.running && model.powerOn == nil)
        await wait { probe.counts().1 == 1 }
        model.didWake()
        await wait { model.powerOn == true }
        model.rediscover()
        await wait { model.powerOn == true && probe.counts().1 == 2 }
        model.toggleRunning()
        assert(model.powerOn == nil && !model.running)
        model.tick()
        model.setVisible(false)
        await wait { probe.counts().1 == 3 }

        // A queued native read finishes after close; its result must not revive UI.
        let slow = BackendProbe(try fixture(path, power: true)); slow.delay = 0.3
        let slowModel = ANEPanelModel(session: ANEMonitorSession(factory: { _ in FixtureBackend(slow) }), defaults: defaults)
        slowModel.setVisible(true)
        await wait { slow.counts().0 == 1 }
        for _ in 0..<100 { slowModel.tick() }
        let start = Date()
        slowModel.setVisible(false)
        assert(Date().timeIntervalSince(start) < 0.05)
        await wait { slow.counts().1 == 1 }
        assert(slowModel.snapshot == nil && !slowModel.running)
        assert(slow.counts().0 <= 2, "Slow reads must not accumulate a poll backlog")
        let settingsDefaults = UserDefaults(suiteName: suite + ".settings")!
        defer { settingsDefaults.removePersistentDomain(forName: suite + ".settings") }
        settingsDefaults.set(123, forKey: "aneHistoryPeriod")
        settingsDefaults.set(42, forKey: "anePollIntervalMS")
        let settingsModel = ANEPanelModel(session: ANEMonitorSession(), defaults: settingsDefaults)
        assert(settingsModel.historyPeriod == .minute && settingsModel.pollInterval == .normal)
        settingsModel.setHistoryPeriod(.fiveMinutes)
        settingsModel.setPollInterval(.fast)
        let reloaded = ANEPanelModel(session: ANEMonitorSession(), defaults: settingsDefaults)
        assert(reloaded.historyPeriod == .fiveMinutes && reloaded.pollInterval == .fast)
        reloaded.setVisible(true)
        await wait { reloaded.snapshot != nil }
        assert(reloaded.snapshot!.schemaVersion == 33)
        reloaded.setVisible(false)
        print("ANE minimal native snapshot and preference fallback/persistence passed")
        print("ANE typed bridge, Off/null, optional failures, source freshness, FIFO, close, reset, sleep/wake and slow callback checks passed")
    }

    static func history() {
        var history = ANEHistory()
        for second in 0...60 { history.append(second < 30 ? 1 : 0, at: UInt64(second) * 1_000_000_000) }
        let result = history.powerCoverage(at: 60_000_000_000)
        assert(result.coveredSeconds == 60 && result.onSeconds == 30 && result.onFraction == 0.5)
        var weighted = ANEHistory()
        weighted.append(1, at: 0); weighted.append(0, at: 2_000_000_000); weighted.append(0, at: 3_000_000_000)
        assert(weighted.powerCoverage(at: 3_000_000_000).onSeconds == 2)
        assert(weighted.powerCoverage(at: 3_000_000_000).onFraction == nil)
        var gaps = ANEHistory()
        gaps.append(1, at: 0); gaps.append(nil, at: 1_000_000_000); gaps.append(1, at: 2_000_000_000)
        gaps.append(1, at: 10_000_000_000)
        assert(gaps.powerCoverage(at: 10_000_000_000).coveredSeconds == 0)
        gaps.append(0, at: 9_000_000_000)
        assert(gaps.points.count == 4)
        for i in 11...200 { gaps.append(0, at: UInt64(i) * 1_000_000_000) }
        assert(gaps.points.count <= 202 && gaps.powerCoverage(at: 200_000_000_000).onFraction == 0)
        var fiveMinutes = ANEHistory()
        for i in 0...1200 { fiveMinutes.append(i % 2 == 0 ? 1 : 0, at: UInt64(i) * 500_000_000) }
        let five = fiveMinutes.powerCoverage(at: 600_000_000_000, durationNS: 300_000_000_000)
        assert(five.coveredSeconds == 300 && five.onSeconds == 150 && five.onFraction == 0.5)
        assert(fiveMinutes.points.count <= 602)
        var sparse = ANEHistory()
        for i in stride(from: 0, through: 60, by: 2) { sparse.append(1, at: UInt64(i) * 1_000_000_000) }
        assert(sparse.powerCoverage(at: 60_000_000_000, maximumGapNS: 5_000_000_000).onFraction == 1)
        assert(sparse.powerCoverage(at: 120_000_000_000).onFraction == nil)
        print("ANE 60-second time-weighted coverage, gaps, insufficient coverage and bounded history passed")
    }
}
