import Foundation
import Darwin

nonisolated public enum ANEAvailability: Equatable, Sendable, Decodable {
    case ok, unavailable, permissionDenied, invalidData, warmingUp, unknown(String)
    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        switch value {
        case "ok": self = .ok
        case "unavailable": self = .unavailable
        case "permissionDenied": self = .permissionDenied
        case "invalidData": self = .invalidData
        case "warmingUp": self = .warmingUp
        default: self = .unknown(value)
        }
    }
    public var label: String {
        switch self {
        case .ok: return "Доступно"
        case .unavailable: return "Недоступно"
        case .permissionDenied: return "Доступ запрещён"
        case .invalidData: return "Некорректные данные"
        case .warmingUp: return "Подготовка"
        case .unknown(let value): return "Неизвестный статус: \(value)"
        }
    }
}
nonisolated public struct ANEQuality: Decodable, Sendable {
    public let status: ANEAvailability
    public let detail: String
    public let nativeError: Int64?
    enum CodingKeys: String, CodingKey { case status, detail; case nativeError = "native_error" }
}
nonisolated public struct ANETimestamp: Decodable, Sendable {
    public let uptimeNS, continuousNS, wallUnixNS: UInt64
    enum CodingKeys: String, CodingKey { case uptimeNS = "uptime_ns", continuousNS = "continuous_ns", wallUnixNS = "wall_unix_ns" }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) throws -> UInt64 {
            let text = try c.decode(String.self, forKey: key)
            guard let value = UInt64(text) else { throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "Invalid nanoseconds") }
            return value
        }
        uptimeNS = try number(.uptimeNS); continuousNS = try number(.continuousNS); wallUnixNS = try number(.wallUnixNS)
    }
    public func ageSeconds(at now: UInt64 = ANEClock.continuousNS()) -> Double {
        now >= continuousNS ? Double(now - continuousNS) / 1e9 : .infinity
    }
}
nonisolated public enum ANEClock {
    public static func continuousNS() -> UInt64 {
        var info = mach_timebase_info_data_t(); mach_timebase_info(&info)
        let ticks = mach_continuous_time()
        let quotient = ticks / UInt64(info.denom), remainder = ticks % UInt64(info.denom)
        return quotient * UInt64(info.numer) + remainder * UInt64(info.numer) / UInt64(info.denom)
    }
}
nonisolated public struct ANEReading<Value: Decodable & Sendable>: Decodable, Sendable {
    public let value: Value?
    public let quality: ANEQuality
    public let source, unit: String
    public let time: ANETimestamp
    public func usable(maxAge: Double, now: UInt64 = ANEClock.continuousNS()) -> Value? {
        quality.status == .ok && time.ageSeconds(at: now) <= maxAge ? value : nil
    }
}
nonisolated public struct ANEDevice: Decodable, Sendable, Identifiable {
    public let registryID, name: String
    public let reportedCoreCount: ANEReading<Int64>
    public let architecture: ANEReading<String>?
    public let firmwareLoaded: ANEReading<Bool>?
    public var id: String { registryID }
    enum CodingKeys: String, CodingKey {
        case registryID = "registry_id", name
        case reportedCoreCount = "reported_core_count"
        case architecture, firmwareLoaded = "firmware_loaded"
    }
}
nonisolated public struct ANEHardware: Decodable, Sendable {
    public let quality: ANEQuality
    public let time: ANETimestamp
    public let reportedANECount: ANEReading<Int64>
    public let devices: [ANEDevice]
    enum CodingKeys: String, CodingKey { case quality, time, devices; case reportedANECount = "reported_ane_count" }
}
nonisolated public struct ANEPower: Decodable, Sendable {
    public let registryID: String
    public let on: ANEReading<Bool>
    enum CodingKeys: String, CodingKey { case registryID = "registry_id", on }
}
nonisolated public struct ANESnapshot: Decodable, Sendable {
    public let schemaVersion: Int
    public let time: ANETimestamp
    public let hardware: ANEHardware
    public let power: ANEPower
    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version", time, hardware, power
    }
    public static func decode(_ data: Data) throws -> ANESnapshot {
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.schemaVersion == 33 else { throw ANEMonitorError.unsupportedSchema(value.schemaVersion) }
        return value
    }
}
nonisolated public enum ANEMonitorError: Error, LocalizedError, Sendable {
    case invalidConfiguration, native(String), unsupportedSchema(Int)
    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration: return "Недопустимые интервалы мониторинга"
        case .native(let message): return message
        case .unsupportedSchema(let version): return "Неподдерживаемая схема \(version)"
        }
    }
}
nonisolated public struct ANEMonitorConfiguration: Equatable, Sendable {
    public var powerIntervalMS: UInt32
    public init(powerIntervalMS: UInt32 = 1000) { self.powerIntervalMS = powerIntervalMS }
    public func validate() throws {
        guard (500...2000).contains(powerIntervalMS) else { throw ANEMonitorError.invalidConfiguration }
    }
}
