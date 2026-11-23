import Foundation
import ANEMonitorCoreC

nonisolated public protocol ANEMonitorBackend: AnyObject, Sendable {
    func read() throws -> Data
    func reset()
    func close()
}
nonisolated private final class NativeANEBackend: ANEMonitorBackend, @unchecked Sendable {
    private var handle: OpaquePointer?
    init() throws {
        var error: UnsafeMutablePointer<CChar>?
        handle = ane_monitor_create(&error)
        defer { ane_monitor_string_free(error) }
        guard handle != nil else { throw ANEMonitorError.native(error.map { String(cString: $0) } ?? "Не удалось создать monitor") }
    }
    func read() throws -> Data {
        var error: UnsafeMutablePointer<CChar>?
        let text = ane_monitor_poll_json(handle, &error)
        defer { ane_monitor_string_free(text); ane_monitor_string_free(error) }
        guard let text else { throw ANEMonitorError.native(error.map { String(cString: $0) } ?? "Ошибка чтения monitor") }
        return Data(String(cString: text).utf8)
    }
    func reset() { ane_monitor_reset(handle) }
    func close() { if let handle { ane_monitor_destroy(handle); self.handle = nil } }
    deinit { close() }
}
nonisolated public enum ANEMonitorEvent: Sendable {
    case snapshot(ANESnapshot)
    case error(String)
    case reset(String)
}
// All backend access/destruction is serialized on a dedicated utility queue.
// unchecked Sendable is limited to this ownership boundary, not arbitrary C calls.
nonisolated public final class ANEMonitorSession: @unchecked Sendable {
    public typealias Factory = @Sendable (ANEMonitorConfiguration) throws -> any ANEMonitorBackend
    public typealias Handler = @Sendable (UUID, ANEMonitorEvent) -> Void
    private let queue: DispatchQueue
    private let factory: Factory
    private var backend: (any ANEMonitorBackend)?
    private var token = UUID()
    private var handler: Handler?
    private var nextRetryNS: UInt64 = 0
    private var retryDelayNS: UInt64 = 2_000_000_000
    private let rawSink: (@Sendable (UUID, Data) -> Void)?
    public static func nativeBackend(_ config: ANEMonitorConfiguration) throws -> any ANEMonitorBackend { try config.validate(); return try NativeANEBackend() }
    public init(queue: DispatchQueue = DispatchQueue(label: "com.vitals.ane", qos: .utility),
                factory: @escaping Factory = { try ANEMonitorSession.nativeBackend($0) },
                rawSink: (@Sendable (UUID, Data) -> Void)? = nil) {
        self.queue = queue; self.factory = factory; self.rawSink = rawSink
    }
    // Submission is synchronous and FIFO; completion and all native work are asynchronous.
    public func start(configuration: ANEMonitorConfiguration, token: UUID, handler: @escaping Handler,
                      completion: @escaping @Sendable (Result<Void, ANEMonitorError>) -> Void = { _ in }) throws {
        try configuration.validate()
        queue.async { [self] in
                stopOnQueue(); self.token = token; self.handler = handler
                do {
                    backend = try factory(configuration); nextRetryNS = 0; retryDelayNS = 2_000_000_000
                    completion(.success(()))
                } catch { stopOnQueue(); completion(.failure(.native(error.localizedDescription))) }
        }
    }
    public func stop(completion: @escaping @Sendable () -> Void = {}) {
        queue.async { [self] in stopOnQueue(); completion() }
    }
    // Vitals' existing sampling timer drives this single-flight queue operation.
    private let submissionLock = NSLock()
    private var pollPending = false
    public func poll() {
        submissionLock.lock()
        guard !pollPending else { submissionLock.unlock(); return }
        pollPending = true
        submissionLock.unlock()
        queue.async { [self] in
            defer { submissionLock.lock(); pollPending = false; submissionLock.unlock() }
            autoreleasepool { pollOnQueue() }
        }
    }
    private func stopOnQueue() {
        backend?.close(); backend = nil; handler = nil; token = UUID()
    }
    private func pollOnQueue() {
        guard let backend, let handler else { return }
        do {
            let data = try backend.read()
            rawSink?(token, data)
            let snapshot = try ANESnapshot.decode(data)
            handler(token, .snapshot(snapshot))
            // Retry only missing essential IOKit readings.
            let readyMissing = snapshot.power.on.quality.status != .ok || snapshot.hardware.reportedANECount.quality.status != .ok || snapshot.hardware.devices.isEmpty || snapshot.hardware.devices.contains { $0.reportedCoreCount.quality.status != .ok }
            if readyMissing { retryOnQueue(reason: "ready source unavailable") }
            else { nextRetryNS = 0; retryDelayNS = 2_000_000_000 }
        } catch { handler(token, .error(error.localizedDescription)); retryOnQueue(reason: "read/decode error") }
    }
    private func retryOnQueue(reason: String) {
        let now = ANEClock.continuousNS()
        if nextRetryNS == 0 { nextRetryNS = now + retryDelayNS; return }
        guard now >= nextRetryNS else { return }
        backend?.reset(); handler?(token, .reset(reason))
        retryDelayNS = min(retryDelayNS * 2, 30_000_000_000); nextRetryNS = now + retryDelayNS
    }
    deinit {
        let resource = backend
        queue.async { resource?.close() }
    }
}
