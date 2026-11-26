import Foundation

@main
struct ProcessAuthorizationTests {
    static func run(_ executable: String, _ arguments: [String]) throws -> Data {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.executableRuntimeMismatch) }
        return data
    }

    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("VitalsAuthorizationTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("authorization.applescript")
        try ProcessServiceInstallation.authorizationScript.write(to: source, atomically: true, encoding: .utf8)
        // Compile the real privileged script, but never execute it in an automated test.
        _ = try run("/usr/bin/osacompile", ["-l", "AppleScript", "-o", directory.appendingPathComponent("authorization.scpt").path, source.path])

        let marker = directory.appendingPathComponent("must-not-exist")
        let package = directory.appendingPathComponent("package '; $(touch \(marker.path)); `touch \(marker.path)`\nwith spaces.pkg")
        let prompt = "Vitals: test prompt with \"quotes\" and a newline\n"
        var arguments = ProcessServiceInstallation.authorizationArguments(package: package, prompt: prompt)
        assert(arguments[2] == "--" && arguments[3] == package.path && arguments[4] == prompt)
        let unprivileged = arguments[1].replacingOccurrences(
            of: "do shell script shellCommand with prompt promptText with administrator privileges", with: "return shellCommand")
        guard unprivileged != arguments[1], !unprivileged.contains("administrator privileges"),
              !unprivileged.contains("do shell script") else { throw CocoaError(.featureUnsupported) }
        arguments[1] = unprivileged
        let commandData = try run("/usr/bin/osascript", arguments)
        let command = String(decoding: commandData, as: UTF8.self).trimmingCharacters(in: .newlines)
        // Parse the actual AppleScript quoting with sh, without invoking installer or root.
        let parsed = try run("/bin/sh", ["-c", "set -- " + command + "; printf '%s\\0' \"$@\""])
        let fields = parsed.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        assert(fields == ["/usr/sbin/installer", "-pkg", package.path, "-target", "/"])
        assert(!FileManager.default.fileExists(atPath: marker.path))
        print("Authorization script compilation and hostile-path quoting passed (no authorization dialog or installation)")
    }
}
