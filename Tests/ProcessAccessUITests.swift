import AppKit
import SwiftUI
import ServiceManagement

@main
struct ProcessAccessUITests {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("vitals-process-access-ui")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for language in ["en", "ru", "de"] {
            for dark in [false, true] {
                for mode in ["ordinary", "unsigned", "installation", "approval", "approved"] {
                    let suite = "VitalsProcessAccessUI-" + UUID().uuidString
                    let defaults = UserDefaults(suiteName: suite)!
                    defaults.set(mode != "ordinary", forKey: "expandedProcessAccess")
                    let access = ProcessAccessController(defaults: defaults,
                        capability: { mode == "unsigned" ? nil : #"cdhash H"0123456789abcdef0123456789abcdef01234567""# },
                        installationMatches: { mode != "installation" }, status: { mode == "approval" ? .requiresApproval : mode == "approved" ? .enabled : .notRegistered },
                        register: { _ in assertionFailure("UI test must not install a daemon") })
                    let content = Form { ProcessAccessSettings(access: access) }
                        .formStyle(.grouped).frame(width: 400, height: 300)
                        .environment(\.locale, Locale(identifier: language))
                        .environment(\.colorScheme, dark ? .dark : .light)
                    let host = NSHostingView(rootView: content)
                    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                                          styleMask: [.titled], backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    window.contentView = host
                    window.orderFront(nil)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.08))
                    host.layoutSubtreeIfNeeded()
                    assert(host.fittingSize.width <= 401)
                    let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    try! bitmap.representation(using: .png, properties: [:])!.write(to:
                        dir.appendingPathComponent("\(language)-\(dark ? "dark" : "light")-\(mode).png"))
                    window.close()
                    defaults.removePersistentDomain(forName: suite)
                }
            }
        }
        print("Process access settings rendered in RU/EN/DE, Light/Dark, ordinary/invalid-signature/install/approval/approved states: \(dir.path)")
    }
}
