import AppKit
import SwiftUI

@MainActor
final class UsageModel: ObservableObject {
    enum State {
        case loading
        case notConnected
        case loaded(UsageSnapshot)
        case failed(String)
    }

    @Published private(set) var states: [Provider: State] = [:]
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isRefreshing = false
    @Published private(set) var connecting: Set<Provider> = []
    /// Last good snapshot, kept so a transient error doesn't blank the menu.
    @Published private(set) var snapshots: [Provider: UsageSnapshot] = [:]

    @AppStorage("enabled.claude") var claudeEnabled = true { willSet { objectWillChange.send() } }
    @AppStorage("enabled.codex") var codexEnabled = true { willSet { objectWillChange.send() } }
    @AppStorage("enabled.antigravity") var antigravityEnabled = true { willSet { objectWillChange.send() } }
    @AppStorage("menuBar.showWeekly") var showWeeklyInMenuBar = true { willSet { objectWillChange.send() } }

    private var timer: Timer?
    private static let refreshInterval: TimeInterval = 300

    init() {
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    var enabledProviders: [Provider] {
        Provider.allCases.filter(isEnabled)
    }

    func isEnabled(_ provider: Provider) -> Bool {
        switch provider {
        case .claude: claudeEnabled
        case .codex: codexEnabled
        case .antigravity: antigravityEnabled
        }
    }

    func setEnabled(_ provider: Provider, _ enabled: Bool) {
        switch provider {
        case .claude: claudeEnabled = enabled
        case .codex: codexEnabled = enabled
        case .antigravity: antigravityEnabled = enabled
        }
        if enabled { Task { await refresh(provider) } }
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        await withTaskGroup(of: Void.self) { group in
            for provider in enabledProviders {
                group.addTask { _ = await self.refresh(provider) }
            }
        }
        lastUpdated = Date()
    }

    @discardableResult
    func refresh(_ provider: Provider) async -> Bool {
        if states[provider] == nil { states[provider] = .loading }
        do {
            let snapshot = try await provider.fetch()
            snapshots[provider] = snapshot
            states[provider] = .loaded(snapshot)
            return true
        } catch ProviderError.notConnected {
            snapshots[provider] = nil
            states[provider] = .notConnected
        } catch {
            states[provider] = .failed(error.localizedDescription)
        }
        return false
    }

    // MARK: - Connecting accounts

    /// Opens Terminal with the provider's own login command, then polls until
    /// the new login shows up. Headroom never sees the password; the CLI does
    /// the OAuth flow in the browser and stores the token where we read it.
    func connect(_ provider: Provider) {
        Task {
            guard await CLI.isInstalled(provider.cliName) else {
                NSWorkspace.shared.open(provider.installURL)
                return
            }
            CLI.openInTerminal(provider.cliName, provider.loginArguments,
                               title: "Connect \(provider.name) to Headroom", hint: provider.loginHint)
            connecting.insert(provider)
            defer { connecting.remove(provider) }
            for _ in 0..<60 {  // ~5 minutes
                try? await Task.sleep(for: .seconds(5))
                if await refresh(provider) { break }
            }
        }
    }

    // MARK: - Menu bar

    func menuBarText(for provider: Provider) -> String {
        guard let snapshot = snapshots[provider] else {
            switch states[provider] {
            case .notConnected: return "–"
            case .failed: return "!"
            default: return "…"
            }
        }
        let format = { (window: LimitWindow?) in window.map { "\(Int($0.percent.rounded()))%" } ?? "–" }
        let session = format(snapshot.session ?? snapshot.windows.first)
        guard showWeeklyInMenuBar, let weekly = snapshot.weekly else { return session }
        return "\(session) · \(format(weekly))"
    }
}

/// Finds and launches the provider CLIs. GUI apps don't inherit the shell's
/// PATH, so lookups go through a login shell.
enum CLI {
    static func isInstalled(_ name: String) async -> Bool {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", "command -v \(name)"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return false }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }.value
    }

    /// Writes a small .command file and opens it, which runs it in Terminal
    /// without needing Automation permissions.
    static func openInTerminal(_ name: String, _ arguments: [String], title: String, hint: String? = nil) {
        let command = ([name] + arguments).joined(separator: " ")
        let script = """
        #!/bin/zsh -l
        clear
        echo "\(title)"
        echo "Running: \(command)"
        \(hint.map { "echo \"\($0)\"" } ?? "")
        echo
        \(command)
        echo
        echo "Done. Headroom picks up the login automatically. You can close this window."
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-\(name)-login.command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
        } catch {
            NSLog("Headroom: could not open Terminal: \(error)")
        }
    }
}
