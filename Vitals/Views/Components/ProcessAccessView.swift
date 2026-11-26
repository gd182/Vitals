import SwiftUI
import ServiceManagement

struct ProcessAccessSettings: View {
    @ObservedObject private var access: ProcessAccessController

    init(access: ProcessAccessController? = nil) { self.access = access ?? .shared }

    var body: some View {
        Section("process_access_title") {
            Text("process_access_explanation")
                .font(.caption).foregroundStyle(.secondary)
            if access.busy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("process_access_configuring")
                }
            }
            Text(LocalizedStringKey(access.state.rawValue))
                .foregroundStyle(access.state == .failed ? Color.orange : Color.secondary)
            VStack(alignment: .leading, spacing: 8) {
                Button("process_access_enable") {
                    Task { await access.setExpanded(true) }
                }
                .disabled(access.busy || access.usesHelper || access.state == .signingUnavailable)
                if access.state == .approval {
                    Button("process_access_open_settings") { SMAppService.openSystemSettingsLoginItems() }
                }
                if access.serviceRegistered {
                    Button("process_access_disable") {
                        Task { await access.setExpanded(false) }
                    }
                    .disabled(access.busy)
                }
            }
            if let message = access.errorMessage {
                Text(verbatim: message).font(.caption).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .onAppear { access.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access.refresh()
        }
    }
}

struct ProcessAccessNotice: View {
    @ObservedObject private var access = ProcessAccessController.shared
    @State private var showingAccess = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(access.state == .connected ? "process_access_protected_note" : "process_access_partial")
                .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button("process_access_title") { showingAccess.toggle() }
                .font(.caption).buttonStyle(.link)
                .popover(isPresented: $showingAccess) {
                    Form { ProcessAccessSettings() }
                        .formStyle(.grouped).frame(width: 400, height: 260)
                }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }
}
