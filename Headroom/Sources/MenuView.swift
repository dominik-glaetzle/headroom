import ServiceManagement
import SwiftUI

struct MenuView: View {
    @ObservedObject var model: UsageModel
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Headroom").font(.headline)
                Spacer()
                if model.isRefreshing { ProgressView().controlSize(.small) }
            }

            if model.enabledProviders.isEmpty {
                Text("No services enabled. Turn one on in the settings menu below.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ForEach(Array(model.enabledProviders.enumerated()), id: \.element) { index, provider in
                if index > 0 { Divider() }
                ProviderSection(provider: provider, model: model)
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
        .task { await model.refresh() }
    }

    private var footer: some View {
        HStack {
            if let updated = model.lastUpdated {
                Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh") { Task { await model.refresh() } }
                .keyboardShortcut("r")
            Menu {
                Section("Services") {
                    ForEach(Provider.allCases) { provider in
                        Toggle(provider.name, isOn: Binding(
                            get: { model.isEnabled(provider) },
                            set: { model.setEnabled(provider, $0) }
                        ))
                    }
                }
                Section("Accounts") {
                    ForEach(Provider.allCases) { provider in
                        Button("Reconnect \(provider.name)…") { model.connect(provider) }
                    }
                }
                Section {
                    Toggle("Show weekly usage in menu bar", isOn: $model.showWeeklyInMenuBar)
                    Toggle("Launch at login", isOn: $launchAtLogin)
                }
                Divider()
                Button("Quit Headroom") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .controlSize(.small)
        .onChange(of: launchAtLogin) { _, enabled in
            do {
                try enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            } catch {
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }
}

struct ProviderSection: View {
    let provider: Provider
    @ObservedObject var model: UsageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let icon = StatusLabel.icon(provider) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 14, height: 14)
                }
                Text(provider.name).font(.subheadline.weight(.semibold))
                if let plan = model.snapshots[provider]?.plan {
                    Text(plan)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
                Spacer()
            }

            switch model.states[provider] {
            case .notConnected:
                ConnectPrompt(provider: provider, model: model,
                              message: "Sign in with the \(provider.cliName) CLI to see your limits.")
            case .failed(let message):
                ConnectPrompt(provider: provider, model: model, message: message)
                if let snapshot = model.snapshots[provider] { windows(snapshot) }
            case .loaded(let snapshot):
                windows(snapshot)
            case .loading, nil:
                ProgressView().controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private func windows(_ snapshot: UsageSnapshot) -> some View {
        if snapshot.windows.isEmpty {
            Text("No limits reported for this account.").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(snapshot.windows) { UsageRow(window: $0) }
        if !snapshot.breakdown.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Weekly breakdown").font(.caption).foregroundStyle(.secondary)
                ForEach(snapshot.breakdown) { item in
                    HStack {
                        Text(item.name)
                        Spacer()
                        Text("\(item.percent)%").monospacedDigit()
                    }
                    .font(.caption)
                }
            }
        }
    }
}

struct ConnectPrompt: View {
    let provider: Provider
    @ObservedObject var model: UsageModel
    let message: String

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if model.connecting.contains(provider) {
                ProgressView().controlSize(.small)
            } else {
                Button("Connect") { model.connect(provider) }
                    .controlSize(.small)
            }
        }
    }
}

struct UsageRow: View {
    let window: LimitWindow

    private var tint: Color {
        switch window.percent {
        case ..<60: .green
        case ..<85: .orange
        default: .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(window.title).font(.subheadline)
                Spacer()
                Text("\(Int(window.percent.rounded()))%").font(.subheadline.bold()).monospacedDigit()
            }
            ProgressView(value: min(max(window.percent, 0), 100), total: 100).tint(tint)
            if let reset = window.resetsAt {
                Text("Resets \(reset, format: .relative(presentation: .named)) · \(reset.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
