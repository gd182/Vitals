//
//  ProcessAccessController.swift
//  Vitals
//
//  Created by gd182 on 11/26/26.
//

import AppKit
import Combine
import Security
import ServiceManagement

@objc(VitalsProcessMonitoring)
protocol ProcessMonitoringService {
    @objc(pingWithReply:)
    nonisolated func ping(reply: @escaping (Int, Int) -> Void)
    @objc(sampleCPU:memory:resetCPU:reply:)
    nonisolated func sample(cpu: Bool, memory: Bool, resetCPU: Bool, reply: @escaping (Data?, NSError?) -> Void)
}

nonisolated struct PrivilegedProcessSample {
    let cpu: [ProcessUsage]?
    let ram: [ProcessUsage]?
    let cpuReady: Bool

    static func decode(_ data: Data, cpu: Bool, ram: Bool) throws -> Self {
        struct Row: Decodable { let pid: Int32; let name: String; let value: Double }
        struct Payload: Decodable {
            let version: Int
            let uid: Int
            let cpu: [Row]?
            let ram: [Row]?
            let cpuReady: Bool?
        }
        guard data.count <= 262_144 else { throw ProcessAccessError.invalidReply }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.version == 1, payload.uid == 0 else { throw ProcessAccessError.invalidReply }
        func rows(_ values: [Row]?, required: Bool) throws -> [ProcessUsage]? {
            guard required else { return nil }
            guard let values, values.count <= 10,
                  Set(values.map(\.pid)).count == values.count,
                  values.allSatisfy({ $0.pid > 0 && !$0.name.isEmpty && $0.name.utf8.count <= 4096
                      && $0.value.isFinite && $0.value >= 0 }) else { throw ProcessAccessError.invalidReply }
            return values.map { ProcessUsage(id: $0.pid, name: $0.name, value: $0.value) }
        }
        if cpu && payload.cpuReady == nil { throw ProcessAccessError.invalidReply }
        return try Self(cpu: rows(payload.cpu, required: cpu), ram: rows(payload.ram, required: ram),
                        cpuReady: payload.cpuReady ?? false)
    }
}

nonisolated enum ProcessAccessError: Error { case invalidReply, disconnected, timeout }

/// Administrator approval authorizes only the bundled, read-only process service.
@MainActor
final class ProcessAccessController: ObservableObject {
    static let shared = ProcessAccessController()
    static let changed = Notification.Name("VitalsProcessAccessChanged")
    nonisolated static let serviceID = "com.gd182.Vitals.ProcessMonitor"
    enum State: String {
        case installationRequired = "process_access_installation_required"
        case ordinary = "process_access_ordinary_status"
        case signingUnavailable = "process_access_signing_unavailable"
        case approval = "process_access_approval"
        case approved = "process_access_approved"
        case connected = "process_access_connected"
        case failed = "process_access_failed"
    }
    @Published private(set) var state: State = .ordinary
    @Published private(set) var busy = false
    @Published private(set) var serviceRegistered = false
    @Published private(set) var errorMessage: String?
    private(set) var usesHelper = false
    private(set) var revision = 0
    var isReading: Bool { pending != nil }
    private var connection: NSXPCConnection?
    private var connectionID: UUID?
    private var pending: UUID?
    private var deadline: Task<Void, Never>?
    private var completion: ((Result<PrivilegedProcessSample, Error>) -> Void)?
    private let defaults: UserDefaults
    private let capability: () -> String?
    private let installationMatches: () -> Bool
    private let status: () -> SMAppService.Status
    private let register: (Bool) async throws -> Void

    init(defaults: UserDefaults = .standard,
         capability: @escaping () -> String? = ProcessServiceInstallation.helperRequirement,
         installationMatches: @escaping () -> Bool = ProcessServiceInstallation.matchesCurrentBuild,
         status: @escaping () -> SMAppService.Status = ProcessServiceInstallation.status,
         register: @escaping (Bool) async throws -> Void = { enable in
             try await Task.detached(priority: .utility) {
                 let package = try ProcessServiceInstallation.buildInstaller(enable: enable)
                 try ProcessServiceInstallation.authorizedInstall(package: package, enable: enable)
             }.value
         }) {
        self.defaults = defaults
        let requirement = capability()
        self.capability = { requirement }
        self.installationMatches = installationMatches
        self.status = status
        self.register = register
        refresh()
    }

    func refresh() {
        guard !busy else { return }
        let serviceStatus = status()
        serviceRegistered = serviceStatus == .enabled || serviceStatus == .requiresApproval
        guard defaults.bool(forKey: PreferenceKeys.expandedProcessAccess) else { return }
        guard capability() != nil else { changeMode(false, state: .signingUnavailable); return }
        guard installationMatches() else { changeMode(false, state: .installationRequired); return }
        switch serviceStatus {
        case .enabled: changeMode(true, state: connection == nil ? .approved : state)
        case .requiresApproval: changeMode(false, state: .approval)
        default: changeMode(false, state: .failed)
        }
    }

    func setExpanded(_ enabled: Bool) async {
        guard !busy else { return }
        errorMessage = nil
        if enabled && capability() == nil {
            changeMode(false, state: .signingUnavailable)
            return
        }
        if !enabled {
            defaults.set(false, forKey: PreferenceKeys.expandedProcessAccess)
            changeMode(false, state: .ordinary)
            if status() == .notRegistered || status() == .notFound { return }
        }
        busy = true
        defer { busy = false }
        do {
            if !enabled || !installationMatches() || (status() != .enabled && status() != .requiresApproval) {
                try await register(enabled)
            }
            serviceRegistered = status() == .enabled || status() == .requiresApproval
            defaults.set(enabled, forKey: PreferenceKeys.expandedProcessAccess)
            if enabled && !installationMatches() { throw ProcessAccessError.invalidReply }
            if !enabled { changeMode(false, state: .ordinary) }
            else if status() == .enabled { changeMode(true, state: .approved) }
            else { changeMode(false, state: .approval) }
        } catch CocoaError.userCancelled {
            defaults.set(false, forKey: PreferenceKeys.expandedProcessAccess)
            serviceRegistered = status() == .enabled || status() == .requiresApproval
            changeMode(false, state: .ordinary)
        } catch {
            serviceRegistered = status() == .enabled || status() == .requiresApproval
            errorMessage = error.localizedDescription
            changeMode(false, state: .failed)
        }
    }

    private func changeMode(_ expanded: Bool, state: State) {
        self.state = state
        guard expanded != usesHelper else { return }
        usesHelper = expanded
        revision += 1
        disconnect()
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    func disconnect() {
        deadline?.cancel()
        deadline = nil
        pending = nil
        completion = nil
        let old = connection
        connection = nil
        connectionID = nil
        old?.invalidationHandler = nil
        old?.interruptionHandler = nil
        old?.invalidate()
        if state == .connected { state = .approved }
    }

    func sample(cpu: Bool, ram: Bool, resetCPU: Bool,
                completion: @escaping (Result<PrivilegedProcessSample, Error>) -> Void) {
        guard usesHelper, pending == nil, cpu || ram, let requirement = capability() else { return }
        let id = UUID()
        pending = id
        self.completion = completion
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.finish(id, result: .failure(ProcessAccessError.timeout))
        }
        let connected = connection != nil
        if connection == nil {
            let value = NSXPCConnection(machServiceName: Self.serviceID, options: .privileged)
            value.remoteObjectInterface = NSXPCInterface(with: ProcessMonitoringService.self)
            value.setCodeSigningRequirement(requirement)
            let token = UUID()
            connectionID = token
            value.invalidationHandler = { [weak self] in
                Task { @MainActor in self?.connectionLost(token) }
            }
            value.interruptionHandler = value.invalidationHandler
            connection = value
            value.resume()
        }
        guard let proxy = connection?.remoteObjectProxyWithErrorHandler({ [weak self] _ in
            Task { @MainActor in self?.finish(id, result: .failure(ProcessAccessError.disconnected)) }
        }) as? ProcessMonitoringService else {
            finish(id, result: .failure(ProcessAccessError.disconnected)); return
        }
        let request = { [weak self] in
            proxy.sample(cpu: cpu, memory: ram, resetCPU: resetCPU || !connected) { [weak self] data, error in
                let result = Result { () throws -> PrivilegedProcessSample in
                    if let error { throw error }
                    guard let data else { throw ProcessAccessError.invalidReply }
                    return try PrivilegedProcessSample.decode(data, cpu: cpu, ram: ram)
                }
                Task { @MainActor in self?.finish(id, result: result) }
            }
        }
        if connected { request() }
        else {
            proxy.ping { [weak self] version, uid in
                Task { @MainActor in
                    guard let self, self.pending == id else { return }
                    guard version == 1, uid == 0 else {
                        self.finish(id, result: .failure(ProcessAccessError.invalidReply)); return
                    }
                    request()
                }
            }
        }
    }

    private func connectionLost(_ token: UUID) {
        guard connectionID == token else { return }
        if let pending { finish(pending, result: .failure(ProcessAccessError.disconnected)) }
        else { changeMode(false, state: .failed) }
    }

    private func finish(_ id: UUID, result: Result<PrivilegedProcessSample, Error>) {
        guard pending == id else { return }
        let callback = completion
        pending = nil
        completion = nil
        deadline?.cancel()
        deadline = nil
        switch result {
        case .success: state = .connected
        case .failure: changeMode(false, state: .failed)
        }
        callback?(result)
    }

}

/// Ad-hoc signatures are authenticated by exact code-directory hashes, installed with administrator consent.
nonisolated enum ProcessServiceInstallation {
    static let serviceID = "com.gd182.Vitals.ProcessMonitor"
    static let helperPath = "/Library/PrivilegedHelperTools/" + serviceID
    static let clientsPath = helperPath + ".clients"
    static let daemonPath = "/Library/LaunchDaemons/" + serviceID + ".plist"

    static func code(at url: URL, identifier: String) -> SecStaticCode? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [String: Any], info[kSecCodeInfoIdentifier as String] as? String == identifier else { return nil }
        return code
    }

    static func helperRequirement() -> String? {
        guard code(at: Bundle.main.bundleURL, identifier: "com.gd182.Vitals") != nil,
              let helper = code(at: Bundle.main.bundleURL.appendingPathComponent("Contents/Library/HelperTools/VitalsProcessHelper"),
                                identifier: serviceID) else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(helper, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [String: Any], let hash = info[kSecCodeInfoUnique as String] as? Data,
              hash.count == 20 else { return nil }
        return "cdhash H\"" + hash.map { String(format: "%02x", $0) }.joined() + "\""
    }

    static func status() -> SMAppService.Status {
        guard FileManager.default.fileExists(atPath: daemonPath) else { return .notRegistered }
        return SMAppService.statusForLegacyPlist(at: URL(fileURLWithPath: daemonPath))
    }

    static func matchesCurrentBuild() -> Bool {
        guard let expectedHelper = helperRequirement(),
              let clients = try? String(contentsOfFile: clientsPath, encoding: .ascii), clients.utf8.count <= 4096,
              let app = code(at: Bundle.main.bundleURL, identifier: "com.gd182.Vitals"),
              let helper = code(at: URL(fileURLWithPath: helperPath), identifier: serviceID) else { return false }
        func matches(_ code: SecStaticCode, _ text: String) -> Bool {
            var requirement: SecRequirement?
            guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else { return false }
            return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), requirement) == errSecSuccess
        }
        return matches(app, clients) && matches(helper, expectedHelper)
    }

    static func buildInstaller(enable: Bool) throws -> URL {
        guard let script = Bundle.main.url(forResource: "BuildInstaller", withExtension: "sh") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("VitalsProcessAccess-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let log = directory.appendingPathComponent("installer-build.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        defer { try? output.close() }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = [script.path, Bundle.main.bundleURL.path, directory.path, enable ? "install" : "remove"]
        task.standardOutput = output
        task.standardError = output
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            throw NSError(domain: "VitalsProcessInstaller", code: Int(task.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: (try? String(contentsOf: log, encoding: .utf8)) ?? log.path])
        }
        return directory.appendingPathComponent("Vitals-Process-Access-" + (enable ? "install" : "remove") + ".pkg")
    }

    // The script is constant. Paths and localized text are data, quoted by AppleScript for the shell.
    static let authorizationScript = """
    use scripting additions
    on run argv
        set packagePath to item 1 of argv
        set promptText to item 2 of argv
        set shellCommand to "/usr/sbin/installer -pkg " & quoted form of packagePath & " -target /"
        do shell script shellCommand with prompt promptText with administrator privileges
    end run
    """

    static func authorizationArguments(package: URL, prompt: String) -> [String] {
        ["-e", authorizationScript, "--", package.path, prompt]
    }

    static func authorizedInstall(package: URL, enable: Bool) throws {
        let language = UserDefaults.standard.string(forKey: PreferenceKeys.appLanguage) ?? PreferenceDefaults.appLanguage
        let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        let key = enable ? "process_access_authorize_install" : "process_access_authorize_remove"
        let prompt = bundle.localizedString(forKey: key, value: nil, table: nil)
        let log = package.deletingLastPathComponent().appendingPathComponent("authorization.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        defer { try? output.close() }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = authorizationArguments(package: package, prompt: prompt)
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = output
        task.standardError = output
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            let message = (try? String(contentsOf: log, encoding: .utf8)) ?? log.path
            if message.contains("(-128)") { throw CocoaError(.userCancelled) }
            throw NSError(domain: "VitalsProcessAuthorization", code: Int(task.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
    }

}
