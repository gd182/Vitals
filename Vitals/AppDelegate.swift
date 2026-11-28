//
//  AppDelegate.swift
//  Vitals
//
//  Created by gd182 on 6/17/26.
//

import Cocoa
import SwiftUI
import Combine

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    var statusItemCPU: NSStatusItem? {
        menuBarController.statusItem(for: .cpu)
    }

    var statusItemRAM: NSStatusItem? {
        menuBarController.statusItem(for: .ram)
    }

    var statusItemGPU: NSStatusItem? {
        menuBarController.statusItem(for: .gpu)
    }

    var statusItemANE: NSStatusItem? {
        menuBarController.statusItem(for: .ane)
    }

    var popoverCPU: NSPopover {
        menuBarController.popover(for: .cpu)
    }

    var popoverRAM: NSPopover {
        menuBarController.popover(for: .ram)
    }

    var popoverGPU: NSPopover {
        menuBarController.popover(for: .gpu)
    }

    var popoverANE: NSPopover {
        menuBarController.popover(for: .ane)
    }

    let vm = SystemViewModel()
    let langManager = LanguageManager()

    let updateChecker: UpdateChecker = {
        let preferences = UpdatePreferences()

        return UpdateChecker(
            currentVersion: Bundle.main.infoDictionary?[
                "CFBundleShortVersionString"
            ] as? String,
            recordSuccessfulCheck: preferences.recordSuccessfulCheck,
            fetchReleases: {
                try await GitHubReleaseService().fetchReleases()
            },
            cachedRelease: preferences.cachedRelease,
            includePrereleases: UserDefaults.standard.bool(
                forKey: PreferenceKeys.includePrereleaseUpdates
            ),
            recordAvailableRelease: { release in
                preferences.cachedRelease = release
            },
            skippedVersion: preferences.skippedVersion,
            recordSkippedVersion: { version in
                preferences.skippedVersion = version
            }
        )
    }()

    private lazy var menuBarController = MenuBarController(
        systemViewModel: vm,
        languageManager: langManager,
        updateChecker: updateChecker,
        notificationCenter: workspaceNotificationCenter
    )

    private lazy var automaticUpdateScheduler = AutomaticUpdateScheduler(
        checker: updateChecker,
        preferences: UpdatePreferences()
    )

    private var defaultsObserver: AnyCancellable?
    private var setupObserver: AnyCancellable?
    private var lifecycleObservers = Set<AnyCancellable>()

    private let workspaceNotificationCenter: NotificationCenter

    private(set) var setupWindow: NSWindow?
    private(set) var releaseNotesWindow: NSWindow?

    private var updatePreferencesSnapshot: (
        enabled: Bool,
        prereleases: Bool,
        interval: UpdateCheckInterval
    )?

    override convenience init() {
        self.init(
            workspaceNotificationCenter: NSWorkspace.shared.notificationCenter
        )
    }

    init(workspaceNotificationCenter: NotificationCenter) {
        self.workspaceNotificationCenter = workspaceNotificationCenter

        super.init()

        _ = menuBarController
    }

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        menuBarController.start()

        defaultsObserver = NotificationCenter.default.publisher(
            for: UserDefaults.didChangeNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.menuBarController.updatePreferences()
            self?.updateAutomaticUpdatePreferences()
        }

        setupObserver = NotificationCenter.default.publisher(
            for: .vitalsShowSetup
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.showSetup()
        }

        NotificationCenter.default.publisher(
            for: .vitalsShowReleaseNotes
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.showReleaseNotes()
        }
        .store(in: &lifecycleObservers)

        if !UserDefaults.standard.bool(forKey: PreferenceKeys.hasCompletedSetup) {
            showSetup()
        }

        workspaceNotificationCenter.publisher(
            for: NSWorkspace.didWakeNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.refreshAutomaticUpdates()
        }
        .store(in: &lifecycleObservers)

        updateChecker.$state
            .map { state -> Bool in
                if case .checking = state {
                    return true
                }

                return false
            }
            .removeDuplicates()
            .dropFirst()
            .filter { !$0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshAutomaticUpdates()
            }
            .store(in: &lifecycleObservers)

        updateAutomaticUpdatePreferences()
    }

    func applicationWillTerminate(_ notification: Notification) {
        menuBarController.shutdown()
        automaticUpdateScheduler.stop()
    }

    @objc func toggleCPUPopover() {
        menuBarController.togglePopover(for: .cpu)
    }

    @objc func toggleRAMPopover() {
        menuBarController.togglePopover(for: .ram)
    }

    @objc func toggleGPUPopover() {
        menuBarController.togglePopover(for: .gpu)
    }

    @objc func toggleANEPopover() {
        menuBarController.togglePopover(for: .ane)
    }

    private func closePopovers() {
        menuBarController.closePopovers()
    }

    func showSetup() {
        closePopovers()

        if let setupWindow {
            NSApp.activate(ignoringOtherApps: true)
            setupWindow.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: 600,
                height: 540
            ),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        window.title = "Vitals"
        window.isReleasedWhenClosed = false
        window.delegate = self

        let content = SetupView { [weak self] in
            UserDefaults.standard.set(
                true,
                forKey: PreferenceKeys.hasCompletedSetup
            )

            self?.setupWindow?.close()
        }
        .environmentObject(langManager)

        window.contentViewController = NSHostingController(
            rootView: LocalizedRoot(langManager: langManager) {
                content
            }
        )

        setupWindow = window

        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else {
            return
        }

        if window === setupWindow {
            setupWindow = nil
        }

        if window === releaseNotesWindow {
            releaseNotesWindow = nil
        }
    }

    private func refreshAutomaticUpdates() {
        automaticUpdateScheduler.refresh(
            includePrereleases: UserDefaults.standard.bool(
                forKey: PreferenceKeys.includePrereleaseUpdates
            )
        )
    }

    private func updateAutomaticUpdatePreferences() {
        let defaults = UserDefaults.standard

        let enabled = defaults.bool(
            forKey: PreferenceKeys.automaticUpdateChecks
        )

        let prereleases = defaults.bool(
            forKey: PreferenceKeys.includePrereleaseUpdates
        )

        let interval = UpdatePreferences(
            defaults: defaults
        ).checkInterval

        if let snapshot = updatePreferencesSnapshot,
           snapshot.enabled == enabled,
           snapshot.prereleases == prereleases,
           snapshot.interval == interval {
            return
        }

        updatePreferencesSnapshot = (
            enabled: enabled,
            prereleases: prereleases,
            interval: interval
        )

        refreshAutomaticUpdates()
    }

    private func showReleaseNotes() {
        if let window = releaseNotesWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        guard let release = updateChecker.availableRelease else {
            return
        }

        closePopovers()

        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: 520,
                height: 420
            ),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )

        window.contentMinSize = NSSize(
            width: 440,
            height: 300
        )

        window.isReleasedWhenClosed = false
        window.delegate = self
        window.title = "Vitals"

        window.contentViewController = NSHostingController(
            rootView: LocalizedRoot(langManager: langManager) { [weak self] in
                ReleaseNotesView(release: release) { [weak self] in
                    self?.releaseNotesWindow?.close()
                }
            }
        )

        releaseNotesWindow = window

        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
