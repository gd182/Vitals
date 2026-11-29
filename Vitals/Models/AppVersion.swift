//
//  AppVersion.swift
//  Vitals
//
//  Created by gd182 on 10/15/26.
//

nonisolated enum PrereleaseStage: Int, Comparable, Sendable {
    case alpha = 0
    case beta = 1
    case rc = 2

    init?(_ text: Substring) {
        switch text {
        case "a", "alpha":
            self = .alpha

        case "b", "beta":
            self = .beta

        case "rc":
            self = .rc

        default:
            return nil
        }
    }

    static func < (
        lhs: PrereleaseStage,
        rhs: PrereleaseStage
    ) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

nonisolated struct Prerelease: Sendable, Equatable {
    let stage: PrereleaseStage
    let number: Int
}

nonisolated struct AppVersion: Comparable, Sendable {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: Prerelease?

    init?(_ text: String) {
        let pattern = #/v?([0-9]+)\.([0-9]+)\.([0-9]+)(?:(?:-(alpha|beta|rc)\.|(a|b|rc))([0-9]+))?/#

        guard let match = text.wholeMatch(of: pattern),
              let major = Int(match.1),
              let minor = Int(match.2),
              let patch = Int(match.3) else {
            return nil
        }

        self.major = major
        self.minor = minor
        self.patch = patch

        if let numberText = match.6 {
            guard let stageText = match.4 ?? match.5,
                  let stage = PrereleaseStage(stageText),
                  let number = Int(numberText) else {
                return nil
            }

            self.prerelease = Prerelease(
                stage: stage,
                number: number
            )
        } else {
            self.prerelease = nil
        }
    }

    var isPrerelease: Bool {
        prerelease != nil
    }

    var isStable: Bool {
        prerelease == nil
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major {
            return lhs.major < rhs.major
        }

        if lhs.minor != rhs.minor {
            return lhs.minor < rhs.minor
        }

        if lhs.patch != rhs.patch {
            return lhs.patch < rhs.patch
        }

        switch (lhs.prerelease, rhs.prerelease) {
        case (.some, nil):
            return true

        case let (.some(left), .some(right)):
            if left.stage != right.stage {
                return left.stage < right.stage
            }
            return left.number < right.number

        default:
            return false
        }
    }
}