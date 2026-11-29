import Foundation
import ServiceManagement

@main
struct ProcessAccessTests {
    @MainActor static func main() async throws {
        let name = "VitalsProcessAccessTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        var calls = [Bool]()
        var status: SMAppService.Status = .notRegistered
        let access = ProcessAccessController(defaults: defaults, capability: { #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
            installationMatches: { true }, status: { status }, register: { enable in
                calls.append(enable)
                status = enable ? .requiresApproval : .notRegistered
            })
        assert(access.state == .ordinary && !access.usesHelper && calls.isEmpty)
        await access.setExpanded(true)
        assert(access.state == .approval && !access.usesHelper && calls == [true])
        assert(defaults.bool(forKey: "expandedProcessAccess"))
        // A repeated click while awaiting approval must not register another service.
        await access.setExpanded(true)
        assert(calls == [true])
        status = .enabled
        access.refresh()
        assert(access.state == .approved && access.usesHelper)
        let approvedRevision = access.revision
        access.refresh()
        assert(access.revision == approvedRevision && calls == [true])
        // Registered is distinct from authenticated and connected.
        assert(access.state != .connected)
        await access.setExpanded(false)
        assert(access.state == .ordinary && !access.usesHelper && calls == [true, false])
        assert(!defaults.bool(forKey: "expandedProcessAccess"))
        assert(access.revision > approvedRevision)
        await access.setExpanded(false)
        assert(calls == [true, false])

        let unsigned = ProcessAccessController(defaults: defaults, capability: { nil },
            installationMatches: { true }, status: { .notRegistered }, register: { _ in assertionFailure("Unsigned build must not register") })
        await unsigned.setExpanded(true)
        assert(unsigned.state == .signingUnavailable && !unsigned.usesHelper)
        assert(!defaults.bool(forKey: "expandedProcessAccess"))

        let failed = ProcessAccessController(defaults: defaults, capability: { #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
            installationMatches: { true }, status: { .notRegistered }, register: { _ in throw ProcessAccessError.disconnected })
        await failed.setExpanded(true)
        assert(failed.state == .failed && !failed.usesHelper && failed.errorMessage != nil)
        // An unregistration error must not silently re-enable the requested mode.
        defaults.set(true, forKey: "expandedProcessAccess")
        let removalFailed = ProcessAccessController(defaults: defaults, capability: { #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
            installationMatches: { true }, status: { .enabled }, register: { _ in throw ProcessAccessError.disconnected })
        assert(removalFailed.usesHelper)
        await removalFailed.setExpanded(false)
        removalFailed.refresh()
        assert(!removalFailed.usesHelper && !defaults.bool(forKey: "expandedProcessAccess"))

        // A missing or unauthenticated endpoint must fall back, with one request at a time.
        defaults.set(true, forKey: "expandedProcessAccess")
        let unavailable = ProcessAccessController(defaults: defaults, capability: { #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
            installationMatches: { true }, status: { .enabled }, register: { _ in assertionFailure("No registration during sampling") })
        var replies = 0
        unavailable.sample(cpu: true, ram: true, resetCPU: true) { result in
            replies += 1
            if case .success = result { assertionFailure("Unauthenticated service accepted") }
        }
        unavailable.sample(cpu: true, ram: true, resetCPU: true) { _ in
            assertionFailure("Overlapping request was started")
        }
        for _ in 0..<80 {
            if replies > 0 { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        assert(replies == 1 && !unavailable.usesHelper && !unavailable.isReading && unavailable.state == .failed)
        let cancelled = ProcessAccessController(defaults: defaults, capability: { #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
            installationMatches: { true }, status: { .enabled }, register: { _ in assertionFailure() })
        cancelled.sample(cpu: true, ram: false, resetCPU: true) { _ in assertionFailure("Cancelled reply delivered") }
        cancelled.disconnect()
        try await Task.sleep(for: .milliseconds(100))
        assert(!cancelled.isReading && cancelled.state == .approved)

        var installedMatches = false
        var installerRequests = 0
        let updated = ProcessAccessController(defaults: defaults,
            capability: { #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
            installationMatches: { installedMatches }, status: { .enabled }, register: { _ in installerRequests += 1; installedMatches = true })
        assert(updated.state == .installationRequired && !updated.usesHelper)
        await updated.setExpanded(true)
        // Successful authorization enables the service immediately, without returning from an installer app.
        updated.refresh()
        assert(updated.state == .approved && updated.usesHelper && installerRequests == 1)

        defaults.set(false, forKey: "expandedProcessAccess")
        let cancelledAuthorization = ProcessAccessController(defaults: defaults,
            capability: { #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
            installationMatches: { false }, status: { .notRegistered },
            register: { _ in throw CocoaError(.userCancelled) })
        await cancelledAuthorization.setExpanded(true)
        assert(cancelledAuthorization.state == .ordinary && !cancelledAuthorization.usesHelper)
        assert(cancelledAuthorization.errorMessage == nil && !cancelledAuthorization.busy)
        assert(!defaults.bool(forKey: "expandedProcessAccess"))

        var authorization: CheckedContinuation<Void, Error>?
        var authorizationRequests = 0
        let busyAccess = ProcessAccessController(defaults: defaults,
            capability: { #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
            installationMatches: { false }, status: { .notRegistered }, register: { _ in
                authorizationRequests += 1
                try await withCheckedThrowingContinuation { authorization = $0 }
            })
        let enabling = Task { @MainActor in await busyAccess.setExpanded(true) }
        while authorization == nil { await Task.yield() }
        assert(busyAccess.busy)
        await busyAccess.setExpanded(true)
        await busyAccess.setExpanded(false)
        assert(authorizationRequests == 1)
        authorization!.resume(throwing: CocoaError(.userCancelled))
        await enabling.value
        assert(!busyAccess.busy && busyAccess.state == .ordinary && busyAccess.errorMessage == nil)

        let good = Data(#"{"version":1,"uid":0,"cpuReady":false,"cpu":[],"ram":[{"pid":179,"name":"WindowServer","value":1250000000}]}"#.utf8)
        let sample = try PrivilegedProcessSample.decode(good, cpu: true, ram: true)
        assert(!sample.cpuReady && sample.cpu == [] && sample.ram?.first?.id == 179)
        let bad = [
            #"{"version":2,"uid":0,"ram":[]}"#,
            #"{"version":1,"uid":501,"ram":[]}"#,
            #"{"version":1,"uid":0}"#,
            #"{"version":1,"uid":0,"ram":[{"pid":-1,"name":"x","value":1}]}"#,
            #"{"version":1,"uid":0,"ram":[{"pid":1,"name":"x","value":-1}]}"#,
            #"{"version":1,"uid":0,"ram":[{"pid":1,"name":"","value":1}]}"#,
            #"{"version":1,"uid":0,"ram":[{"pid":1,"name":"x","value":1},{"pid":1,"name":"y","value":2}]}"#
        ]
        for text in bad {
            do { _ = try PrivilegedProcessSample.decode(Data(text.utf8), cpu: false, ram: true); assertionFailure(text) }
            catch { }
        }
        do { _ = try PrivilegedProcessSample.decode(Data(repeating: 32, count: 262_145), cpu: false, ram: true); assertionFailure() }
        catch { }
        do { _ = try PrivilegedProcessSample.decode(good, cpu: true, ram: false); }
        catch { assertionFailure("Valid CPU warmup rejected") }
        print("Process access approval, unsigned builds, removal failure, mode revisions and reply validation checks passed")
    }
}
