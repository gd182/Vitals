
//
//  MenuBarController.swift
//  Vitals
//
//  Created by gd182 on 26/11/26.
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let systemViewModel: SystemViewModel
    private let languageManager: LanguageManager
    private let updateChecker: UpdateChecker
    private let notificationCenter: NotificationCenter

    private var started = false
    private var lastAppliedPreferences: MenuBarPreferences? = nil

    private var lifecycleObservers = Set<AnyCancellable>()

    @MainActor
    private final class ModuleState {
        let popover: NSPopover

        var statusItem: NSStatusItem?
        var subscription: AnyCancellable?

        let resizeAnimator: PopoverResizeAnimator?
        let initialSize: NSSize
        let sizingOptions: NSHostingSizingOptions

        init(
            popover: NSPopover,
            resizeAnimator: PopoverResizeAnimator?,
            initialSize: NSSize,
            sizingOptions: NSHostingSizingOptions
        ) {
            self.popover = popover
            self.resizeAnimator = resizeAnimator
            self.initialSize = initialSize
            self.sizingOptions = sizingOptions
        }
    }

    private let modules: [MenuBarModule: ModuleState]

    private let moduleOrder: [MenuBarModule] = [
        .cpu,
        .ram,
        .gpu,
        .ane
    ]

    init(
        systemViewModel: SystemViewModel,
        languageManager: LanguageManager,
        updateChecker: UpdateChecker,
        notificationCenter: NotificationCenter
    ) {
        self.systemViewModel = systemViewModel
        self.languageManager = languageManager
        self.updateChecker = updateChecker
        self.notificationCenter = notificationCenter

        let cpuPopover = NSPopover()
        let ramPopover = NSPopover()
        let gpuPopover = NSPopover()
        let anePopover = NSPopover()

        self.modules = [
            .cpu: ModuleState(
                popover: cpuPopover,
                resizeAnimator: PopoverResizeAnimator(
                    popover: cpuPopover
                ),
                initialSize: NSSize(width: 360, height: 540),
                sizingOptions: []
            ),
            .ram: ModuleState(
                popover: ramPopover,
                resizeAnimator: PopoverResizeAnimator(
                    popover: ramPopover
                ),
                initialSize: NSSize(width: 360, height: 540),
                sizingOptions: []
            ),
            .gpu: ModuleState(
                popover: gpuPopover,
                resizeAnimator: nil,
                initialSize: NSSize(width: 360, height: 540),
                sizingOptions: [.preferredContentSize]
            ),
            .ane: ModuleState(
                popover: anePopover,
                resizeAnimator: nil,
                initialSize: NSSize(width: 360, height: 600),
                sizingOptions: []
            )
        ]

        super.init()
    }

    func statusItem(for module: MenuBarModule) -> NSStatusItem? {
        return modules[module]?.statusItem
    }

    func popover(for module: MenuBarModule) -> NSPopover {
        guard let state = modules[module] else {
            preconditionFailure("Missing module state for \(module)")
        }

        return state.popover
    }

    private func module(for popover: NSPopover) -> MenuBarModule? {
        modules.first { _, state in
            state.popover === popover
        }?.key
    }

    func start() {
        guard !started else {
            return
        }

        started = true

        for module in moduleOrder {
            guard let state = modules[module] else {
                preconditionFailure("Missing module state for \(module)")
            }

            state.popover.delegate = self
            state.popover.behavior = .transient
            state.popover.contentSize = state.initialSize
        }

        observePanelClosing()
        updatePreferences()
    }

    func updatePreferences() {
        guard started else { return }

        let preferences = MenuBarPreferences()

        if lastAppliedPreferences == preferences {
            return
        }

        lastAppliedPreferences = preferences

        for module in moduleOrder {
            let isEnabled: Bool

            switch module {
            case .cpu:
                isEnabled = preferences.cpu
            case .ram:
                isEnabled = preferences.ram
            case .gpu:
                isEnabled = preferences.gpu
            case .ane:
                isEnabled = preferences.ane
            }

            updateStatusItem(
                for: module,
                isEnabled: isEnabled
            )
        }
    }

    private func updateStatusItem(
        for module: MenuBarModule,
        isEnabled: Bool
    ) {
        guard let state = modules[module] else {
            preconditionFailure("Missing module state for \(module)")
        }

        if !isEnabled {
            state.popover.close()

            state.subscription?.cancel()
            state.subscription = nil

            if let statusItem = state.statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
            }

            state.statusItem = nil
            return
        }

        guard state.statusItem == nil else {
            return
        }

        let statusItem = NSStatusBar.system.statusItem(
            withLength: 36
        )

        guard let button = statusItem.button else {
            NSStatusBar.system.removeStatusItem(statusItem)
            return
        }

        button.toolTip = module.title
        button.imagePosition = .imageOnly

        button.target = self
        button.action = #selector(statusItemClicked(_:))

        if module == .ane {
            button.title = module.title
            button.imagePosition = .noImage
            button.setAccessibilityLabel("Apple Neural Engine")

            state.statusItem = statusItem
            return
        }

        let metric: MenuBarMetric

        switch module {
        case .cpu:
            metric = systemViewModel.menuBarMetrics.cpu
        case .ram:
            metric = systemViewModel.menuBarMetrics.ram
        case .gpu:
            metric = systemViewModel.menuBarMetrics.gpu
        case .ane:
            return
        }

        state.subscription = metric.$value.sink { [weak button] percent in
            guard let button = button else {
                return
            }

            button.image = MenuBarImageRenderer.render(
                module: module,
                percent: percent
            )

            let valueText = percent.map { "\($0)%" }
                ?? NSLocalizedString("N/A", comment: "")

            button.setAccessibilityLabel(
                "\(module.title) \(valueText)"
            )
        }

        state.statusItem = statusItem
    }

    @objc private func statusItemClicked(
        _ sender: NSStatusBarButton
    ) {
        for (module, state) in modules {
            if state.statusItem?.button === sender {
                togglePopover(for: module)
                break
            }
        }
    }

    func togglePopover(for module: MenuBarModule) {
        guard let state = modules[module] else {
            preconditionFailure("Missing module state for \(module)")
        }

        let popover = state.popover

        if popover.isShown {
            popover.performClose(nil)
            return
        }

        closePopovers(except: module)

        let content = panelContent(
            for: module,
            onSizeChange: sizeChangeHandler(for: module)
        )

        let controller = NSHostingController(
            rootView: LocalizedRoot(langManager: languageManager) {
                content
            }
        )

        // The resize animator is the only owner of CPU/RAM popover size updates
        controller.sizingOptions = state.sizingOptions
        popover.contentViewController = controller

        if let button = state.statusItem?.button {
            systemViewModel.setPopoverVisible(
                true,
                module: module
            )

            popover.show(
                relativeTo: button.bounds,
                of: button,
                preferredEdge: .minY
            )

            if let window = popover.contentViewController?.view.window {
                window.level = .statusBar

                window.collectionBehavior = [
                    .canJoinAllSpaces,
                    .fullScreenAuxiliary
                ]
            }
        }
    }

    func closePopovers(
        except excludedModule: MenuBarModule? = nil
    ) {
        for module in moduleOrder {
            guard module != excludedModule else {
                continue
            }

            let popover = popover(for: module)

            if popover.isShown {
                popover.close()
            }
        }
    }

    private func sizeChangeHandler(
        for module: MenuBarModule
    ) -> (CGSize) -> Void {
        guard let state = modules[module] else {
            preconditionFailure("Missing module state for \(module)")
        }

        if let animator = state.resizeAnimator {
            return { [weak animator] size in
                animator?.resize(to: size)
            }
        }

        let popover = state.popover

        return { [weak popover] size in
            popover?.contentSize = size
        }
    }

    @ViewBuilder
    private func panelContent(
        for module: MenuBarModule,
        onSizeChange: @escaping (CGSize) -> Void
    ) -> some View {
        switch module {
        case .cpu:
            CPUView(onSizeChange: onSizeChange)
                .environmentObject(systemViewModel)
                .environmentObject(languageManager)
                .environmentObject(updateChecker)

        case .ram:
            RAMView(onSizeChange: onSizeChange)
                .environmentObject(systemViewModel)
                .environmentObject(languageManager)
                .environmentObject(updateChecker)

        case .gpu:
            GPUView(onSizeChange: onSizeChange)
                .environmentObject(systemViewModel)
                .environmentObject(languageManager)
                .environmentObject(updateChecker)

        case .ane:
            ANEView(
                model: systemViewModel.ane,
                onSizeChange: onSizeChange
            )
            .environmentObject(updateChecker)
        }
    }

    func popoverWillClose(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover,
              let module = module(for: popover) else {
            return
        }

        if module == .ane {
            systemViewModel.setPopoverVisible(
                false,
                module: .ane
            )
        }

        modules[module]?.resizeAnimator?.cancel()
    }

    func popoverDidClose(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover,
              let module = module(for: popover) else {
            return
        }

        systemViewModel.setPopoverVisible(
            false,
            module: module
        )

        // Tear down after AppKit finishes handling the close notification
        DispatchQueue.main.async { [weak popover] in
            guard let popover, !popover.isShown else {
                return
            }

            popover.contentViewController = nil
        }
    }

    private func observePanelClosing() {
        notificationCenter.publisher(
            for: NSWorkspace.didActivateApplicationNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] notification in
            guard let self = self,
                let application = notification.userInfo?[
                    NSWorkspace.applicationUserInfoKey
                ] as? NSRunningApplication else {
                return
            }

            guard application.processIdentifier !=
                    ProcessInfo.processInfo.processIdentifier else {
                return
            }

            self.closePopovers()
        }
        .store(in: &lifecycleObservers)

        notificationCenter.publisher(
            for: NSWorkspace.activeSpaceDidChangeNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.closePopovers()
        }
        .store(in: &lifecycleObservers)

        NotificationCenter.default.publisher(
            for: NSWindow.didBecomeKeyNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] notification in
            guard let self = self,
                let window = notification.object as? NSWindow else {
                return
            }

            // Popover windows can also be titled; identify them by ownership
            var currentWindow: NSWindow? = window

            while let candidate = currentWindow {
                let isPopoverWindow = self.modules.values.contains {
                    $0.popover.isShown &&
                    $0.popover.contentViewController?.view.window === candidate
                }

                if isPopoverWindow {
                    return
                }

                currentWindow = candidate.parent
            }

            guard window.styleMask.contains(.titled),
                !(window is NSPanel) else {
                return
            }

            self.closePopovers()
        }
        .store(in: &lifecycleObservers)
    }

    func shutdown() {
        for state in modules.values {
            state.resizeAnimator?.cancel()
        }

        if popover(for: .ane).isShown {
            systemViewModel.ane.stop()
        }
    }
}
