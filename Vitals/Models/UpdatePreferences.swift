//
//  UpdatePreferences.swift
//  Vitals
//
//  Created by gd182 on 10/16/26.
//

import Foundation

@MainActor
final class UpdatePreferences {
    private let defaults: UserDefaults
    var checkInterval: UpdateCheckInterval {
        get {
            guard let rawValue = defaults.object(forKey: PreferenceKeys.automaticUpdateCheckInterval) as? Int,
                let interval = UpdateCheckInterval(rawValue: rawValue) else {
                return UpdateCheckInterval.defaultValue
            }
            return interval
        }
        set {
            defaults.set(newValue.rawValue, forKey: PreferenceKeys.automaticUpdateCheckInterval)
        }
    }
    var cachedRelease: GitHubRelease? {
        get {
            guard let data = defaults.data(forKey: PreferenceKeys.cachedUpdateRelease) else {
                return nil
            }

            do {
                return try JSONDecoder().decode(GitHubRelease.self, from: data)
            } catch {
                defaults.removeObject(forKey: PreferenceKeys.cachedUpdateRelease)
                return nil
            }
        }
        set {
            guard let newValue else {
                defaults.removeObject(forKey: PreferenceKeys.cachedUpdateRelease)
                return
            }

            guard let data = try? JSONEncoder().encode(newValue) else {
                return
            }

            defaults.set(data, forKey: PreferenceKeys.cachedUpdateRelease)
        }
    }

    var lastSuccessfulCheck: Date? {
        defaults.object(forKey: PreferenceKeys.lastSuccessfulUpdateCheck) as? Date
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var automaticChecksEnabled: Bool {
        get {
            defaults.bool(forKey: PreferenceKeys.automaticUpdateChecks)
        }
        set {
            defaults.set(newValue, forKey: PreferenceKeys.automaticUpdateChecks)
        }
    }

    var lastAttempt: Date? {
        defaults.object(forKey: PreferenceKeys.lastAutomaticUpdateAttempt) as? Date
    }

    var skippedVersion: String? {
        get {
            defaults.string(forKey: PreferenceKeys.skippedUpdateVersion)
        }
        set {
            if let newValue {
                defaults.set(newValue, forKey: PreferenceKeys.skippedUpdateVersion)
            } else {
                defaults.removeObject(forKey: PreferenceKeys.skippedUpdateVersion)
            }
        }
    }

    func recordAttempt(at date: Date) {
        defaults.set(date, forKey: PreferenceKeys.lastAutomaticUpdateAttempt)
    }

    func recordSuccessfulCheck(at date: Date) {
        defaults.set(date, forKey: PreferenceKeys.lastSuccessfulUpdateCheck)
    }
}
