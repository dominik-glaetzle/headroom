import Foundation

/// A service whose usage limits Headroom can display.
enum Provider: String, CaseIterable, Identifiable {
    case claude, codex, antigravity

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }

    /// Name of the bundled SVG in Resources/ProviderIcons.
    var iconName: String {
        switch self {
        case .antigravity: "agy"
        default: rawValue
        }
    }

    /// CLI binary that owns the login Headroom reads.
    var cliName: String {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .antigravity: "agy"
        }
    }

    /// Command that signs the user in to the CLI.
    var loginArguments: [String] {
        switch self {
        case .claude: ["auth", "login"]
        case .codex: ["login"]
        case .antigravity: []
        }
    }

    /// Shown in Terminal above the login command.
    var loginHint: String? {
        switch self {
        case .antigravity: "Sign in with Google when asked, then quit with Ctrl+C."
        default: nil
        }
    }

    var installURL: URL {
        switch self {
        case .claude: URL(string: "https://docs.anthropic.com/en/docs/claude-code/setup")!
        case .codex: URL(string: "https://github.com/openai/codex#installation")!
        case .antigravity: URL(string: "https://antigravity.google")!
        }
    }

    func fetch() async throws -> UsageSnapshot {
        switch self {
        case .claude: try await ClaudeClient.fetch()
        case .codex: try await CodexClient.fetch()
        case .antigravity: try await AntigravityClient.fetch()
        }
    }
}

/// One rate-limit window, e.g. the 5-hour session or the 7-day week.
struct LimitWindow: Identifiable {
    enum Kind { case session, weekly, other }

    let id: String
    let title: String
    let kind: Kind
    let percent: Double
    let resetsAt: Date?
}

struct BreakdownItem: Identifiable {
    let id: String
    let name: String
    let percent: Int
}

struct UsageSnapshot {
    var plan: String?
    var windows: [LimitWindow]
    var breakdown: [BreakdownItem] = []

    var session: LimitWindow? { windows.first { $0.kind == .session } }
    var weekly: LimitWindow? { windows.first { $0.kind == .weekly } }
}

enum ProviderError: LocalizedError {
    case notConnected
    case expired
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .notConnected: "Not connected."
        case .expired: "Login expired. Reconnect to refresh it."
        case .http(let code): "Usage request failed (HTTP \(code))."
        }
    }
}

extension HTTPURLResponse {
    static func status(of response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 0
    }
}
