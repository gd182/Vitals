//
//  UpdateCheckerTests.swift
//  Vitals
//
//  Created by gd182 on 10/15/26.
//

import Foundation

// MARK: - URLProtocol Stubs

final class EmptyReleasesStub: ReleaseURLProtocolStub, @unchecked Sendable {
    override class var responseJSON: String { "[]" }
}

final class ForbiddenReleasesStub: ReleaseURLProtocolStub, @unchecked Sendable {
    override class var responseStatusCode: Int { 403 }
    override class var responseJSON: String { "Forbidden" }
}

final class InvalidJSONStub: ReleaseURLProtocolStub, @unchecked Sendable {
    override class var responseJSON: String { "not JSON" }
}

class ReleaseURLProtocolStub: URLProtocol, @unchecked Sendable {

    class var responseStatusCode: Int { 200 }

    class var responseJSON: String {
        """
        [
            {
                "tag_name": "v0.2.0",
                "name": null,
                "html_url": "https://github.com/gd182/Vitals/releases/tag/v0.2.0",
                "body": null,
                "prerelease": true,
                "draft": false,
                "extra_field": "ignored"
            }
        ]
        """
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let expectedURL = "https://api.github.com/repos/gd182/Vitals/releases?per_page=100"

        assert(
            request.url?.absoluteString == expectedURL,
            "Unexpected request URL"
        )

        assert(
            request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json",
            "Unexpected Accept header"
        )

        assert(
            request.value(forHTTPHeaderField: "User-Agent") == "Vitals",
            "Unexpected User-Agent header"
        )

        assert(
            request.timeoutInterval == 20,
            "Unexpected request timeout"
        )

        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: type(of: self).responseStatusCode,
                httpVersion: "HTTP/1.1",
                headerFields: nil
              ) else {
            client?.urlProtocol(
                self,
                didFailWithError: URLError(.badURL)
            )
            return
        }

        let data = Data(type(of: self).responseJSON.utf8)

        client?.urlProtocol(
            self,
            didReceive: response,
            cacheStoragePolicy: .notAllowed
        )

        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

// MARK: - Tests

@main
struct UpdateCheckerTests {

    @MainActor
    static func main() async throws {

        // MARK: - Helpers

        func fetch(using stub: URLProtocol.Type) async throws -> [GitHubRelease] {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [stub]

            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }

            let service = GitHubReleaseService(session: session)
            return try await service.fetchReleases()
        }

        func makeRelease(
            tag: String,
            prerelease: Bool = false,
            draft: Bool = false
        ) -> GitHubRelease {
            GitHubRelease(
                tagName: tag,
                name: nil,
                htmlUrl: URL(
                    string: "https://github.com/gd182/Vitals/releases/tag/\(tag)"
                )!,
                body: nil,
                isPrerelease: prerelease,
                isDraft: draft
            )
        }

        // MARK: - GitHubRelease Decoding

        let json = """
        {
            "tag_name": "v0.2.0",
            "name": null,
            "html_url": "https://github.com/gd182/Vitals/releases/tag/v0.2.0",
            "body": null,
            "prerelease": true,
            "draft": false,
            "extra_field": "ignored"
        }
        """

        let data = Data(json.utf8)
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)

        assert(release.tagName == "v0.2.0")
        assert(release.name == nil)
        assert(
            release.htmlUrl.absoluteString ==
            "https://github.com/gd182/Vitals/releases/tag/v0.2.0"
        )
        assert(release.body == nil)
        assert(release.isPrerelease)
        assert(!release.isDraft)

        print("Release decoding checks passed")

        // MARK: - AppVersion Parsing and Comparison

        assert(AppVersion("v0.2.0") == AppVersion("0.2.0"))

        assert(AppVersion("0.10.0")! > AppVersion("0.9.0")!)
        assert(AppVersion("1.0.0")! > AppVersion("0.99.99")!)
        assert(AppVersion("0.2.1")! > AppVersion("0.2.0")!)

        assert(AppVersion("v0.2.0") != nil)
        assert(AppVersion("vv1.2.3") == nil)
        assert(AppVersion("1.2.") == nil)
        assert(AppVersion("1..3") == nil)
        assert(AppVersion("+1.2.3") == nil)
        assert(AppVersion(" 1.2.3") == nil)
        assert(AppVersion("1.2.999999999999999999999999999999") == nil)

        let version = AppVersion("1.2.3")!
        assert(!(version < version))

        print("AppVersion comparison checks passed")

        // MARK: - Prerelease Parsing and Normalization

        let prereleaseForms = [
            ("0.2.0a0", "0.2.0-alpha.0"),
            ("0.2.0a1", "0.2.0-alpha.1"),
            ("0.2.0b1", "0.2.0-beta.1"),
            ("0.2.0rc2", "0.2.0-rc.2")
        ]

        for (short, long) in prereleaseForms {
            for prefix in ["", "v"] {
                guard let shortVersion = AppVersion(prefix + short),
                      let longVersion = AppVersion(prefix + long) else {
                    preconditionFailure("Expected valid prerelease versions: \(prefix + short), \(prefix + long)")
                }
                assert(shortVersion.major == 0 && shortVersion.minor == 2 && shortVersion.patch == 0)
                assert(longVersion.major == 0 && longVersion.minor == 2 && longVersion.patch == 0)
                assert(shortVersion == longVersion, "Equivalent suffix forms must compare equal")
                assert(shortVersion == AppVersion(short))
                assert(longVersion == AppVersion(long))
                assert(!(shortVersion < longVersion) && !(longVersion < shortVersion))
            }
        }

        assert(AppVersion("01.002.0003") == AppVersion("1.2.3"))
        let maximum = String(Int.max)
        for text in [maximum + ".0.0", "0." + maximum + ".0", "0.0." + maximum,
                     "0.2.0b" + maximum, "0.2.0-beta." + maximum] {
            assert(AppVersion(text) != nil, "Int.max must remain representable: \(text)")
        }

        let orderedTexts = [
            "0.1.9", "0.2.0a1", "0.2.0-alpha.2", "0.2.0a10",
            "0.2.0b1", "0.2.0-beta.2", "0.2.0b10",
            "0.2.0rc1", "0.2.0-rc.2", "0.2.0rc10", "0.2.0",
            "0.2.1a1", "0.3.0a0", "1.0.0a0"
        ]
        let orderedVersions = orderedTexts.map { text -> AppVersion in
            guard let version = AppVersion(text) else {
                preconditionFailure("Expected valid ordered version: \(text)")
            }
            return version
        }
        for left in orderedVersions.indices {
            for right in orderedVersions.indices {
                assert((orderedVersions[left] < orderedVersions[right]) == (left < right),
                       "Incorrect order: \(orderedTexts[left]), \(orderedTexts[right])")
                assert((orderedVersions[left] == orderedVersions[right]) == (left == right),
                       "Incorrect equality: \(orderedTexts[left]), \(orderedTexts[right])")
            }
        }
        for (short, long) in prereleaseForms {
            let left = AppVersion(short)!, right = AppVersion(long)!
            for other in orderedVersions {
                assert((left < other) == (right < other))
                assert((other < left) == (other < right))
                assert((left == other) == (right == other))
            }
        }

        print("Prerelease parsing, normalized equality and ordering checks passed")

        // MARK: - Invalid Versions

        let invalidVersions = [
            "",
            "0.2",
            "0..2",
            "-1.2.3",
            "1.2.3.4",
            "1.2.3b", "1.2.3-beta", "1.2.3-beta.",
            "1.2.3beta1", "1.2.3-b1", "1.2.3-",
            "1.2.3a", "1.2.3rc", "1.2.3-alpha", "1.2.3-rc.",
            "1.2.3-alpha1", "1.2.3-beta1", "1.2.3-rc1",
            "1.2.3\u{200B}b1",
            "V1.2.3", "1.2.3A1", "1.2.3B1", "1.2.3RC1", "1.2.3-Beta.1",
            "1.2.3 b1", "1.2.3b 1", "1.2.3-beta. 1", "1.2.3b1 ",
            "\n1.2.3b1", "1.2.3-beta.1\n", "1.2.3b1\t",
            "1.2.3b-1", "1.2.3b+1", "1.2.3-beta.-1", "1.2.3-beta.+1",
            "1.2.3rc1.2", "1.2.3-beta.1.2", "1.2.3a1b2", "1.2.3-beta.1b2",
            "1.2.3+build", "1.2.3b1+build", "1.2.3-beta.1+build",
            "1.2.3b١", "1.2.3-beta.１", "1.2b1.3", "1b1.2.3",
            maximum + "0.2.3", "1." + maximum + "0.3", "1.2." + maximum + "0",
            "1.2.3a" + maximum + "0", "1.2.3b" + maximum + "0",
            "1.2.3rc" + maximum + "0", "1.2.3-alpha." + maximum + "0",
            "1.2.3-beta." + maximum + "0", "1.2.3-rc." + maximum + "0"
        ]

        for version in invalidVersions {
            assert(
                AppVersion(version) == nil,
                "Expected invalid version: '\(version)'"
            )
        }

        print("AppVersion invalid format checks passed")

        // MARK: - GitHubReleaseService

        let releases = try await fetch(using: ReleaseURLProtocolStub.self)

        assert(releases.count == 1, "Expected exactly one release")
        assert(releases.first?.tagName == "v0.2.0", "Unexpected release tag")

        print("GitHubReleaseService success checks passed")

        let emptyReleases = try await fetch(using: EmptyReleasesStub.self)

        assert(emptyReleases.isEmpty, "Expected empty releases array")

        print("Empty releases checks passed")

        // MARK: - HTTP 403

        do {
            _ = try await fetch(using: ForbiddenReleasesStub.self)
            assertionFailure("Expected HTTP 403")
        } catch GitHubReleaseService.ServiceError.httpStatus(let code) {
            assert(code == 403, "Expected HTTP 403, got \(code)")
        } catch {
            throw error
        }

        print("HTTP 403 checks passed")

        // MARK: - Invalid JSON

        do {
            _ = try await fetch(using: InvalidJSONStub.self)
            assertionFailure("Expected DecodingError")
        } catch is DecodingError {
            // Expected
        } catch {
            throw error
        }

        print("Invalid JSON checks passed")

        // MARK: - UpdateSelector

        let candidates = [
            makeRelease(tag: "v0.5.0"),
            makeRelease(tag: "v0.2.0"),
            makeRelease(tag: "v0.3.0")
        ]

        let result = UpdateSelector.selectUpdate(
            from: candidates,
            currentVersion: AppVersion("0.1.0")!,
            includePrereleases: false
        )

        assert(result?.tagName == "v0.5.0", "Expected latest version v0.5.0")

        let currentVersion = AppVersion("0.1.0")!

        assert(
            UpdateSelector.selectUpdate(
                from: [],
                currentVersion: currentVersion,
                includePrereleases: false
            ) == nil
        )

        assert(
            UpdateSelector.selectUpdate(
                from: [
                    makeRelease(tag: "v0.0.9"),
                    makeRelease(tag: "v0.1.0")
                ],
                currentVersion: currentVersion,
                includePrereleases: false
            ) == nil
        )

        let draftCandidates = [
            makeRelease(tag: "v0.9.0", draft: true),
            makeRelease(tag: "v0.2.0")
        ]

        assert(
            UpdateSelector.selectUpdate(
                from: draftCandidates,
                currentVersion: currentVersion,
                includePrereleases: false
            )?.tagName == "v0.2.0"
        )

        let prereleaseCandidates = [
            makeRelease(tag: "v0.3.0", prerelease: true),
            makeRelease(tag: "v0.2.0")
        ]

        assert(
            UpdateSelector.selectUpdate(
                from: prereleaseCandidates,
                currentVersion: currentVersion,
                includePrereleases: false
            )?.tagName == "v0.2.0"
        )

        assert(
            UpdateSelector.selectUpdate(
                from: prereleaseCandidates,
                currentVersion: currentVersion,
                includePrereleases: true
            )?.tagName == "v0.3.0"
        )

        let invalidCandidates = [
            makeRelease(tag: "not-a-version"),
            makeRelease(tag: "v0.2.0")
        ]

        assert(
            UpdateSelector.selectUpdate(
                from: invalidCandidates,
                currentVersion: currentVersion,
                includePrereleases: false
            )?.tagName == "v0.2.0"
        )

        // MARK: - UpdateSelector: Prerelease Flags and Suffixes

        let channelTags = [
            "v0.3.0", "v0.3.0a1", "v0.3.0-alpha.1",
            "v0.3.0b1", "v0.3.0-beta.1", "v0.3.0rc1", "v0.3.0-rc.1"
        ]
        for tag in channelTags {
            for flag in [false, true] {
                for includePrereleases in [false, true] {
                    let selected = UpdateSelector.selectUpdate(
                        from: [makeRelease(tag: tag, prerelease: flag), makeRelease(tag: "v0.2.0")],
                        currentVersion: currentVersion,
                        includePrereleases: includePrereleases
                    )
                    let allowed = includePrereleases || (!flag && tag == "v0.3.0")
                    assert(selected?.tagName == (allowed ? tag : "v0.2.0"),
                           "Incorrect channel filtering: \(tag), flag=\(flag), include=\(includePrereleases)")
                }
            }
        }

        let betaCurrent = AppVersion("0.2.0b1")!
        let stagedCandidates = [
            makeRelease(tag: "v0.2.0b10"), makeRelease(tag: "v0.2.0rc10"),
            makeRelease(tag: "v0.2.0-beta.2"), makeRelease(tag: "v0.2.0a99"),
            makeRelease(tag: "v0.2.0-rc.2"), makeRelease(tag: "v9.0.0", draft: true)
        ]
        for candidates in [stagedCandidates, Array(stagedCandidates.reversed())] {
            assert(UpdateSelector.selectUpdate(from: candidates, currentVersion: betaCurrent,
                includePrereleases: true)?.tagName == "v0.2.0rc10")
            assert(UpdateSelector.selectUpdate(from: candidates, currentVersion: betaCurrent,
                includePrereleases: false) == nil)
        }
        let mixedCoreCandidates = [makeRelease(tag: "v0.2.0rc99"), makeRelease(tag: "v0.2.0"),
                                   makeRelease(tag: "v0.3.0a0")]
        assert(UpdateSelector.selectUpdate(from: mixedCoreCandidates, currentVersion: betaCurrent,
            includePrereleases: true)?.tagName == "v0.3.0a0")
        assert(UpdateSelector.selectUpdate(from: mixedCoreCandidates, currentVersion: betaCurrent,
            includePrereleases: false)?.tagName == "v0.2.0")

        print("UpdateSelector checks passed")

        // MARK: - UpdateChecker: Empty Releases

        let emptyChecker = UpdateChecker(
            currentVersion: "0.1.0",
            fetchReleases: { [] }
        )

        guard case .idle = emptyChecker.state else {
            preconditionFailure("Expected initial idle state")
        }

        assert(!emptyChecker.isChecking)

        await emptyChecker.checkForUpdates(includePrereleases: false)

        guard case .upToDate = emptyChecker.state else {
            preconditionFailure("Expected upToDate for empty releases")
        }

        assert(!emptyChecker.isChecking)

        // MARK: - UpdateChecker: Update Available

        let newUpdateChecker = UpdateChecker(
            currentVersion: "0.1.0",
            fetchReleases: {
                [makeRelease(tag: "v0.2.0")]
            }
        )

        await newUpdateChecker.checkForUpdates(includePrereleases: false)

        guard case .updateAvailable(let newRelease) = newUpdateChecker.state else {
            preconditionFailure("Expected available update")
        }

        assert(newRelease.tagName == "v0.2.0")
        assert(!newUpdateChecker.isChecking)

        // Reset after update found
        newUpdateChecker.reset()

        guard case .idle = newUpdateChecker.state else {
            preconditionFailure("Expected idle after reset")
        }

        assert(!newUpdateChecker.isChecking)

        // MARK: - UpdateChecker: Beta Current Version

        let betaUpdateCases: [(String, Bool, String?)] = [
            ("v0.2.0", false, "v0.2.0"),
            ("v0.2.0", true, "v0.2.0"),
            ("v0.2.0b2", false, nil),
            ("v0.2.0b2", true, "v0.2.0b2"),
            ("v0.2.0-beta.2", false, nil),
            ("v0.2.0-beta.2", true, "v0.2.0-beta.2"),
            ("v0.2.0rc1", true, "v0.2.0rc1"),
            ("v0.2.0b1", true, nil),
            ("v0.2.0-beta.1", true, nil),
            ("v0.2.0a9", true, nil)
        ]
        for (tag, includePrereleases, expected) in betaUpdateCases {
            var requests = 0
            var successfulChecks = 0
            var cached: GitHubRelease?
            let checker = UpdateChecker(currentVersion: "0.2.0b1",
                recordSuccessfulCheck: { _ in successfulChecks += 1 },
                fetchReleases: { requests += 1; return [makeRelease(tag: tag)] },
                recordAvailableRelease: { cached = $0 })
            await checker.checkForUpdates(includePrereleases: includePrereleases)
            assert(requests == 1 && successfulChecks == 1, "A valid beta build must perform the check")
            assert(!checker.isChecking)
            assert(checker.availableRelease?.tagName == expected)
            assert(cached?.tagName == expected)
            if let expected {
                guard case .updateAvailable(let release) = checker.state else {
                    preconditionFailure("Expected beta-build update: \(expected)")
                }
                assert(release.tagName == expected)
            } else {
                guard case .upToDate = checker.state else {
                    preconditionFailure("Expected upToDate for beta-build candidate: \(tag)")
                }
            }
        }

        // MARK: - UpdateChecker: Invalid Current Version (nil)

        let invalidChecker = UpdateChecker(
            currentVersion: nil,
            fetchReleases: {
                preconditionFailure("fetchReleases must not be called")
            }
        )

        await invalidChecker.checkForUpdates(includePrereleases: false)

        guard case .failed(let invalidError) = invalidChecker.state,
              case UpdateChecker.CheckError.invalidCurrentVersion = invalidError else {
            preconditionFailure("Expected invalidCurrentVersion")
        }

        assert(!invalidChecker.isChecking)

        // MARK: - UpdateChecker: Invalid Current Version (wrong)

        let wrongVersionChecker = UpdateChecker(
            currentVersion: "wrong",
            fetchReleases: {
                preconditionFailure("fetchReleases must not be called")
            }
        )

        await wrongVersionChecker.checkForUpdates(includePrereleases: false)

        guard case .failed(let wrongVersionError) = wrongVersionChecker.state,
              case UpdateChecker.CheckError.invalidCurrentVersion = wrongVersionError else {
            preconditionFailure("Expected invalidCurrentVersion")
        }

        assert(!wrongVersionChecker.isChecking)

        // MARK: - UpdateChecker: Network Error

        let networkChecker = UpdateChecker(
            currentVersion: "0.1.0",
            fetchReleases: {
                throw URLError(.notConnectedToInternet)
            }
        )

        await networkChecker.checkForUpdates(includePrereleases: false)

        guard case .failed(let networkError as URLError) = networkChecker.state else {
            preconditionFailure("Expected URLError")
        }

        assert(networkError.code == .notConnectedToInternet)
        assert(!networkChecker.isChecking)

        // Reset after network error
        networkChecker.reset()

        guard case .idle = networkChecker.state else {
            preconditionFailure("Expected idle after network error reset")
        }

        assert(!networkChecker.isChecking)

        // MARK: - UpdateChecker: CancellationError

        let cancelledChecker = UpdateChecker(
            currentVersion: "0.1.0",
            fetchReleases: {
                throw CancellationError()
            }
        )

        await cancelledChecker.checkForUpdates(includePrereleases: false)

        guard case .idle = cancelledChecker.state else {
            preconditionFailure("Expected idle after cancellation")
        }

        assert(!cancelledChecker.isChecking)

        // MARK: - UpdateChecker: URLError.cancelled

        let urlCancelledChecker = UpdateChecker(
            currentVersion: "0.1.0",
            fetchReleases: {
                throw URLError(.cancelled)
            }
        )

        await urlCancelledChecker.checkForUpdates(includePrereleases: false)

        guard case .idle = urlCancelledChecker.state else {
            preconditionFailure("Expected idle after URL cancellation")
        }

        assert(!urlCancelledChecker.isChecking)

        // MARK: - UpdateChecker: Concurrent Requests

        var requestCount = 0
        var finishRequest: CheckedContinuation<[GitHubRelease], Never>?

        let (started, startSignal) = AsyncStream<Void>.makeStream()

        let concurrentChecker = UpdateChecker(
            currentVersion: "0.1.0",
            fetchReleases: {
                requestCount += 1

                return await withCheckedContinuation { continuation in
                    finishRequest = continuation
                    startSignal.yield(())
                }
            }
        )

        let firstTask = Task { @MainActor in
            await concurrentChecker.checkForUpdates(includePrereleases: false)
        }

        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()

        assert(concurrentChecker.isChecking)
        assert(requestCount == 1)

        // Second request must be ignored
        await concurrentChecker.checkForUpdates(includePrereleases: false)

        assert(concurrentChecker.isChecking)
        assert(requestCount == 1)

        // Reset must be ignored while checking
        concurrentChecker.reset()

        assert(concurrentChecker.isChecking)
        assert(requestCount == 1)

        guard let continuation = finishRequest else {
            preconditionFailure("Expected a pending request")
        }

        finishRequest = nil

        continuation.resume(returning: [])
        startSignal.finish()

        await firstTask.value

        guard case .upToDate = concurrentChecker.state else {
            preconditionFailure("Expected upToDate after completion")
        }

        assert(!concurrentChecker.isChecking)
        assert(requestCount == 1)

        // MARK: - UpdateChecker: Cancellation During Active Request

        var requestContinuation: CheckedContinuation<[GitHubRelease], Error>?

        let (cancelStarted, cancelStartSignal) = AsyncStream<Void>.makeStream()

        let activeChecker = UpdateChecker(
            currentVersion: "0.1.0",
            fetchReleases: {
                try await withCheckedThrowingContinuation { continuation in
                    requestContinuation = continuation
                    cancelStartSignal.yield(())
                }
            }
        )

        let task = Task { @MainActor in
            await activeChecker.checkForUpdates(includePrereleases: false)
        }

        var cancelIterator = cancelStarted.makeAsyncIterator()
        _ = await cancelIterator.next()

        assert(activeChecker.isChecking)

        guard case .checking = activeChecker.state else {
            preconditionFailure("Expected checking state")
        }

        task.cancel()

        guard let pendingRequest = requestContinuation else {
            preconditionFailure("Expected a pending request")
        }

        requestContinuation = nil

        // Return an update even though the task has been cancelled
        pendingRequest.resume(
            returning: [makeRelease(tag: "v0.2.0")]
        )

        cancelStartSignal.finish()

        await task.value

        guard case .idle = activeChecker.state else {
            preconditionFailure("Expected idle after cancellation")
        }

        assert(!activeChecker.isChecking)

        // Reset after cancellation
        activeChecker.reset()

        guard case .idle = activeChecker.state else {
            preconditionFailure("Expected idle after reset")
        }

        assert(!activeChecker.isChecking)

        print("All UpdateChecker tests passed")
    }
}