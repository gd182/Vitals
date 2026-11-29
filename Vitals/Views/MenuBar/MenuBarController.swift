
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
final class MenuBarController: NSObject, NSPopoverDelegate, NSViewToolTipOwner {
    private let systemViewModel: SystemViewModel
    private let languageManager: LanguageManager
    private let updateChecker: UpdateChecker
    private let notificationCenter: NotificationCenter

    private let observedPreferenceKeys = [
        PreferenceKeys.menuBarOrder, PreferenceKeys.menuBarCPU, PreferenceKeys.menuBarRAM,
        PreferenceKeys.menuBarGPU, PreferenceKeys.menuBarANE
    ]
    private var observesDefaults = false
    private var started = false
    private var lastAppliedPreferences: MenuBarPreferences? = nil

    private(set) var statusItem: NSStatusItem?
    private(set) var layout = MenuBarLayout(modules: [])
    private var renderScheduled = false
    private var renderedSegments: [DisplayedSegment] = []

    private struct DisplayedSegment: Equatable {
        let module: MenuBarModule
        let percent: Int?
    }

    private var lifecycleObservers = Set<AnyCancellable>()
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    private var requestedModule: MenuBarModule?
    private var closingModules = Set<MenuBarModule>()
    @MainActor
    private final class ModuleState {
        let popover: NSPopover

        var percent: Int?
        var image: NSImage?
        var imagePercent: Int?
        var subscription: AnyCancellable?
        var sizeGeneration: UInt = 0
        var pendingSize: (generation: UInt, value: CGSize)?
        var sizeUpdateScheduled = false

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

    private let moduleOrder = MenuBarModule.allCases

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

    deinit {
        if observesDefaults {
            for key in observedPreferenceKeys {
                UserDefaults.standard.removeObserver(self, forKeyPath: key)
            }
        }
    }

    override nonisolated func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                          change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard let keyPath, observedPreferenceKeys.contains(keyPath) else {
            super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
            return
        }
        DispatchQueue.main.async { [weak self] in self?.updatePreferences() }
    }

    func segmentRect(for module: MenuBarModule) -> NSRect? {
        guard let button = statusItem?.button else { return nil }
        return layout.rect(for: module, in: button.bounds)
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
            state.popover.behavior = .applicationDefined
            state.popover.contentSize = state.initialSize
        }

        // KVO also receives changes made by the external defaults utility.
        for key in observedPreferenceKeys {
            UserDefaults.standard.addObserver(self, forKeyPath: key, options: [], context: nil)
        }
        observesDefaults = true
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

        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: 0)
            item.autosaveName = "Vitals.ModuleGroup"
            item.button?.imagePosition = .imageOnly
            item.button?.target = self
            item.button?.action = #selector(statusItemClicked(_:))
            statusItem = item
        }

        layout = MenuBarLayout(modules: preferences.enabledModules)
        if let module = requestedModule, !layout.modules.contains(module) {
            requestedModule = nil
        }
        statusItem?.length = layout.width
        if let button = statusItem?.button {
            button.removeAllToolTips()
            for module in layout.modules {
                if let rect = segmentRect(for: module) {
                    button.addToolTip(rect, owner: self, userData: nil)
                }
            }
        }

        for module in moduleOrder {
            guard let state = modules[module] else { continue }
            if !layout.modules.contains(module) {
                state.popover.close()
                state.subscription?.cancel()
                state.subscription = nil
                continue
            }
            if state.popover.isShown, let rect = segmentRect(for: module) {
                state.popover.positioningRect = rect
            }
            guard module != .ane, state.subscription == nil else { continue }
            let metric: MenuBarMetric
            switch module {
            case .cpu: metric = systemViewModel.menuBarMetrics.cpu
            case .ram: metric = systemViewModel.menuBarMetrics.ram
            case .gpu: metric = systemViewModel.menuBarMetrics.gpu
            case .ane: continue
            }
            state.subscription = metric.$value.removeDuplicates().sink { [weak self, weak state] percent in
                state?.percent = percent
                self?.scheduleRender()
            }
        }
        scheduleRender()
    }

    private func scheduleRender() {
        guard !renderScheduled else { return }
        renderScheduled = true
        // Metrics publish sequentially; compose their final values once on the next main-queue turn.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.renderScheduled = false
            self.renderIfChanged()
        }
    }

    private func renderIfChanged() {
        guard started, let button = statusItem?.button else { return }
        let segments = layout.modules.map { DisplayedSegment(module: $0, percent: modules[$0]?.percent) }
        guard segments != renderedSegments else { return }
        renderedSegments = segments
        let images = segments.compactMap { segment -> NSImage? in
            guard let state = modules[segment.module] else { return nil }
            if state.image == nil || state.imagePercent != segment.percent {
                state.image = MenuBarImageRenderer.render(module: segment.module, percent: segment.percent)
                state.imagePercent = segment.percent
            }
            return state.image
        }
        button.image = MenuBarImageRenderer.compose(images)
        button.setAccessibilityLabel(layout.modules.map { label(for: $0) }.joined(separator: ", "))
    }

    private func label(for module: MenuBarModule) -> String {
        if module == .ane { return "Apple Neural Engine" }
        let value = modules[module]?.percent.map { "\($0)%" } ?? NSLocalizedString("N/A", comment: "")
        return "\(module.title) \(value)"
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag,
              point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        guard let module = layout.module(at: point, in: view.bounds) else { return "" }
        return label(for: module)
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let module: MenuBarModule?
        if let event = NSApp.currentEvent,
                event.type == .leftMouseUp || event.type == .leftMouseDown {
            guard let window = sender.window else { return }

            let point = sender.convert(
                window.mouseLocationOutsideOfEventStream,
                from: nil
            )
            module = layout.module(at: point, in: sender.bounds)
        } else {
            module = layout.modules.first
        }
        if let module { togglePopover(for: module) }
    }

    func togglePopover(for module: MenuBarModule) {
        requestedModule = requestedModule == module ? nil : module
        applyPopoverRequest()
    }

    func closePopovers() {
        requestedModule = nil
        applyPopoverRequest()
    }

    private func sizeChangeHandler(
        for module: MenuBarModule
    ) -> (CGSize) -> Void {
        guard let state = modules[module] else {
            preconditionFailure("Missing module state for \(module)")
        }

        let generation = state.sizeGeneration
        return { [weak self, weak state] size in
            guard let self, let state else { return }

            self.scheduleSizeUpdate(size, for: state, generation: generation)
        }
    }

    private func scheduleSizeUpdate(
        _ size: CGSize,
        for state: ModuleState,
        generation: UInt
    ) {
        guard generation == state.sizeGeneration,
            size.width.isFinite,
            size.height.isFinite,
            size.width > 0,
            size.height > 0 else {
            return
        }
        state.pendingSize = (generation: generation, value: size)

        guard !state.sizeUpdateScheduled else {
            return
        }
        state.sizeUpdateScheduled = true

        DispatchQueue.main.async { [weak state] in
            guard let state = state else {
                return
            }
            state.sizeUpdateScheduled = false
            guard let request = state.pendingSize else {
                return
            }

            state.pendingSize = nil
            guard request.generation == state.sizeGeneration,
                state.popover.isShown else {
                return
            }

            if let animator = state.resizeAnimator {
                animator.resize(to: request.value)
            } else if state.popover.contentSize != request.value {
                state.popover.contentSize = request.value
            }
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

        if let state = modules[module] {
            state.sizeGeneration &+= 1
            state.pendingSize = nil
        }

        closingModules.insert(module)

        if requestedModule == module {
            requestedModule = nil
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
        closingModules.remove(module)

        // Tear down after AppKit finishes handling the close notification
        DispatchQueue.main.async { [weak self, weak popover] in
            if let popover, !popover.isShown {
                popover.contentViewController = nil
            }

            self?.applyPopoverRequest()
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
            // Ignore popover windows
            if self.isPopoverWindow(window) {
                return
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
        stopEventMonitoring()
        if observesDefaults {
            for key in observedPreferenceKeys {
                UserDefaults.standard.removeObserver(self, forKeyPath: key)
            }
            observesDefaults = false
        }
        for state in modules.values {
            state.resizeAnimator?.cancel()
        }

        if popover(for: .ane).isShown {
            systemViewModel.ane.stop()
        }
    }

    private func showPopover(for module: MenuBarModule) {
        guard let state = modules[module] else {
            preconditionFailure("Missing module state for \(module)")
        }

        state.sizeGeneration &+= 1

        let popover = state.popover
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

        if let button = statusItem?.button, let rect = segmentRect(for: module) {
            startEventMonitoring()
            systemViewModel.setPopoverVisible(
                true,
                module: module
            )

            popover.show(
                relativeTo: rect,
                of: button,
                preferredEdge: .minY
            )

            if let window = popover.contentViewController?.view.window {
                window.level = .statusBar

                window.collectionBehavior = [
                    .canJoinAllSpaces,
                    .fullScreenAuxiliary
                ]

                window.makeKey()
            }
        }
    }

    private func applyPopoverRequest() {
        guard closingModules.isEmpty else { return }

        let modulesToClose = moduleOrder.filter {
            $0 != requestedModule && popover(for: $0).isShown
        }

        if !modulesToClose.isEmpty {
            closingModules.formUnion(modulesToClose)
            for module in modulesToClose {
                let popover = popover(for: module)
                let previousAnimates = popover.animates

                if requestedModule != nil {
                    popover.animates = false
                }

                popover.close()
                popover.animates = previousAnimates
            }
            return
        }

        guard let module = requestedModule else {
            stopEventMonitoring()
            return
        }

        guard !popover(for: module).isShown else { return }

        showPopover(for: module)
    }

    private func startEventMonitoring() {
        if localEventMonitor == nil {
            localEventMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .keyDown]
            ) { [weak self] event in
                let shouldConsume = MainActor.assumeIsolated {
                    guard let self else { return false }
                    return self.handleLocalEvent(event) == nil
                }

                return shouldConsume ? nil : event
            }
        }

        if globalEventMonitor == nil {
            globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }

                    if !self.isPointInsideStatusItem(NSEvent.mouseLocation) {
                        self.closePopovers()
                    }
                }
            }
        }
    }

    private func stopEventMonitoring() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
        if let globalEventMonitor {
            NSEvent.removeMonitor(globalEventMonitor)
            self.globalEventMonitor = nil
        }
    }

    private func isPopoverWindow(_ window: NSWindow) -> Bool {
        var ancestor: NSWindow? = window

        while let current = ancestor {
            if modules.values.contains(where: {
                $0.popover.contentViewController?.view.window === current
            }) {
                return true
            }

            ancestor = current.parent
        }

        return false
    }

    private func handleLocalEvent(_ event: NSEvent) -> NSEvent? {
        if event.type == .keyDown {
            guard event.keyCode == 53 else { return event }

            guard let window = event.window else { return event }

            if modules.values.contains(where: {
                $0.popover.contentViewController?.view.window === window
            }) {
                closePopovers()
                return nil
            }

            return event
        }

        if isPointInsideStatusItem(NSEvent.mouseLocation) {
            return event
        }

        if let window = event.window {
            if isPopoverWindow(window) {
                return event
            }

            if window is NSPanel {
                return event
            }
        }

        closePopovers()
        return event
    }

    private func isPointInsideStatusItem(_ point: NSPoint) -> Bool {
        guard let button = statusItem?.button,
            let window = button.window else {
            return false
        }

        let rectInWindow = button.convert(button.bounds, to: nil)
        let rectOnScreen = window.convertToScreen(rectInWindow)

        return rectOnScreen.contains(point)
    }
}
