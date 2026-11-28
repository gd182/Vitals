//
//  GeneralSettingsView.swift
//  Vitals
//
//  Created by gd182 on 8/23/26.
//

import SwiftUI
import ServiceManagement

struct GeneralSettingsView: View {
    @AppStorage(PreferenceKeys.updateInterval)
    private var updateInterval: Double = PreferenceDefaults.updateInterval
    @AppStorage(PreferenceKeys.backgroundUpdateInterval)
    private var backgroundInterval: Double?
    @AppStorage(PreferenceKeys.processUpdateInterval)
    private var processInterval: Double = PreferenceDefaults.processUpdateInterval
    @AppStorage(PreferenceKeys.temperatureUpdateInterval)
    private var temperatureInterval: Double = PreferenceDefaults.temperatureUpdateInterval
    @AppStorage(PreferenceKeys.includePrereleaseUpdates)
    private var includePrereleaseUpdates = PreferenceDefaults.includePrereleaseUpdates
    @AppStorage(PreferenceKeys.automaticUpdateChecks)
    private var automaticUpdateChecks = PreferenceDefaults.automaticUpdateChecks
    @AppStorage(PreferenceKeys.automaticUpdateCheckInterval)
    private var automaticCheckInterval: UpdateCheckInterval = UpdateCheckInterval.defaultValue
    @EnvironmentObject var langManager: LanguageManager
    @StateObject private var loginItem = LoginItemSettings()
    @EnvironmentObject private var updateChecker: UpdateChecker

    @State private var updateTask: Task<Void, Never>?
    private let appBuildInfo = AppBuildInfo()
    private let updatePreferences = UpdatePreferences()

    var body: some View {
        Form {
            Section {
                Toggle("settings_launch_at_login", isOn: Binding(
                    get: { loginItem.isRegistered }, set: { loginItem.setEnabled($0) }
                ))
                if loginItem.status == .requiresApproval {
                    Button("settings_login_approval") {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
            }
            ProcessAccessSettings()
            Section("settings_sampling") {
                intervalPicker("settings_update_interval", selection: $updateInterval)
                intervalPicker("settings_background_interval", selection: Binding(
                    get: { backgroundInterval ?? MonitoringPreferences().backgroundInterval },
                    set: { backgroundInterval = $0 }
                ))
                intervalPicker("settings_process_interval", selection: $processInterval)
                intervalPicker("settings_temperature_interval", selection: $temperatureInterval)
            }
            Section {
                Picker("settings_language", selection: $langManager.appLanguage) {
                    Text("English").tag("en")
                    Text("Русский").tag("ru")
                    Text("Deutsch").tag("de")
                }
                .pickerStyle(.menu)
            }
            Section("settings_updates") {
                LabeledContent("settings_app_version") {
                    Text(verbatim: appBuildInfo.version ?? "N/A")
                        .textSelection(.enabled)
                }
                LabeledContent("settings_app_build") {
                    Text(verbatim: appBuildInfo.build ?? "N/A")
                        .textSelection(.enabled)
                }
                Picker(
                    "updates_check_interval",
                    selection: $automaticCheckInterval
                ) {
                    ForEach(UpdateCheckInterval.allCases) { interval in
                        Text(LocalizedStringKey(interval.titleKey))
                            .tag(interval)
                    }
                }
                .pickerStyle(.menu)
                .disabled(!automaticUpdateChecks)
                Toggle(
                    "updates_automatic_checks",
                    isOn: $automaticUpdateChecks
                )
                Toggle(
                    "updates_include_prereleases",
                    isOn: $includePrereleaseUpdates
                )
                .disabled(updateTask != nil || updateChecker.isChecking)
                HStack {
                    Button("updates_check") {
                        guard updateTask == nil && !updateChecker.isChecking else {
                            return
                        }
                        
                        let includePrereleases = includePrereleaseUpdates

                        updateTask = Task { @MainActor in
                            defer { updateTask = nil }

                            guard !Task.isCancelled,
                                !updateChecker.isChecking else {
                                return
                            }

                            let preferences = UpdatePreferences()
                            if preferences.automaticChecksEnabled {
                                preferences.recordAttempt(at: Date())
                            }

                            await updateChecker.checkForUpdates(
                                includePrereleases: includePrereleases
                            )
                        }
                    }
                    .disabled(updateTask != nil || updateChecker.isChecking)

                    if updateChecker.isChecking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                updateStatus
                    .font(.caption)
                if updateChecker.availableRelease != nil {
                    Button("updates_release_notes") {
                        NotificationCenter.default.post(
                            name: .vitalsShowReleaseNotes,
                            object: nil
                        )
                    }
                    Button("updates_skip_version") {
                        updateChecker.skipAvailableRelease()
                    }
                    .disabled(updateChecker.isChecking)
                }
                LabeledContent("updates_last_successful_check") {
                    if let date = updatePreferences.lastSuccessfulCheck {
                        Text(date, format: .dateTime.day().month().year().hour().minute())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("updates_no_successful_check")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button("setup_reopen") {
                    NotificationCenter.default.post(name: .vitalsShowSetup, object: nil)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            updatePreferences.checkInterval = updatePreferences.checkInterval
            loginItem.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
        .alert("settings_login_error", isPresented: Binding(
            get: { loginItem.errorMessage != nil },
            set: { if !$0 { loginItem.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { loginItem.errorMessage = nil }
        } message: {
            Text(verbatim: loginItem.errorMessage ?? "")
        }
        .onDisappear {
            updateTask?.cancel()
        }
        .onChange(of: includePrereleaseUpdates) { _, _ in
            updateChecker.reset()
        }
    }

    @ViewBuilder
    private var updateStatus: some View {
        switch updateChecker.state {
        case .idle:
            EmptyView()

        case .checking:
            Text("updates_checking")
                .foregroundStyle(.secondary)

        case .upToDate:
            Text("updates_up_to_date")
                .foregroundStyle(.secondary)

        case .updateAvailable(let release):
            HStack {
                Text("updates_available")
                Text(verbatim: release.tagName)
                    .monospacedDigit()
                Spacer()
                Link("updates_open_release", destination: release.htmlUrl)
            }

        case .failed:
            Text("updates_failed")
                .foregroundStyle(.red)
        }
    }

    private func intervalPicker(_ title: LocalizedStringKey, selection: Binding<Double>) -> some View {
        Picker(title, selection: selection) {
            ForEach(MonitoringPreferences.intervals, id: \.self) { value in
                (Text(verbatim: value < 1 ? "0.5" : "\(Int(value))") + Text(verbatim: " ") + Text("unit_sec"))
                    .tag(value)
            }
        }
        .pickerStyle(.menu)
    }
}
