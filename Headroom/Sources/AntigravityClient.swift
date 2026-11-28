import Foundation

/// Reads the Google login the Antigravity CLI (`agy`) keeps in the login
/// Keychain and asks Google's Code Assist backend for the per-model quotas.
///
/// The access token lives for an hour and only `agy` can refresh it. When it
/// has expired, Headroom runs `agy models` once in the background, which makes
/// the CLI refresh its own login, and then reads the Keychain again.
enum AntigravityClient {
    private static let keychainService = "gemini"
    private static let keychainAccount = "antigravity"
    private static let baseURL = "https://daily-cloudcode-pa.googleapis.com/v1internal:"

    private struct StoredLogin: Decodable {
        struct Token: Decodable {
            let accessToken: String
            let expiry: String?
            enum CodingKeys: String, CodingKey {
                case accessToken = "access_token"
                case expiry
            }
        }
        let token: Token

        var isExpired: Bool {
            guard let expiry = token.expiry, let date = Self.parseDate(expiry) else { return false }
            return date < Date().addingTimeInterval(60)
        }

        static func parseDate(_ string: String) -> Date? {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: string) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: string)
        }
    }

    private struct LoadResponse: Decodable {
        struct Tier: Decodable {
            let id: String?
            let name: String?
        }
        let currentTier: Tier?
        let paidTier: Tier?
        let cloudaicompanionProject: String?
    }

    private struct ModelsResponse: Decodable {
        struct Model: Decodable {
            struct Quota: Decodable {
                let remainingFraction: Double?
                let resetTime: String?
            }
            let displayName: String?
            let quotaInfo: Quota?
        }
        let models: [String: Model]?
    }

    static func fetch() async throws -> UsageSnapshot {
        guard var login = loadLogin() else { throw ProviderError.notConnected }
        if login.isExpired {
            await refreshThroughCLI()
            guard let refreshed = loadLogin(), !refreshed.isExpired else { throw ProviderError.expired }
            login = refreshed
        }

        let account: LoadResponse = try await post("loadCodeAssist", token: login.token.accessToken,
                                                   body: ["metadata": ["ideType": "ANTIGRAVITY"]])
        var body: [String: Any] = [:]
        if let project = account.cloudaicompanionProject { body["project"] = project }
        let models: ModelsResponse = try await post("fetchAvailableModels", token: login.token.accessToken, body: body)

        return UsageSnapshot(plan: plan(account), windows: windows(models))
    }

    // MARK: - Mapping

    /// Antigravity's quotas are pooled per model family, so the per-model
    /// entries are folded into one row per family using the lowest remaining
    /// fraction. Internal models without a display name are skipped.
    private static func windows(_ response: ModelsResponse) -> [LimitWindow] {
        struct Pool { var remaining: Double; var resetsAt: Date? }
        var pools: [String: Pool] = [:]

        for (id, model) in response.models ?? [:] {
            guard model.displayName != nil,
                  let quota = model.quotaInfo,
                  let remaining = quota.remainingFraction,
                  let family = family(of: id)
            else { continue }
            let reset = quota.resetTime.flatMap(StoredLogin.parseDate)
            if let existing = pools[family], existing.remaining <= remaining { continue }
            pools[family] = Pool(remaining: remaining, resetsAt: reset)
        }

        let order = ["Gemini Pro", "Gemini Flash", "Claude & GPT"]
        var windows = pools
            .sorted { (order.firstIndex(of: $0.key) ?? 99, $0.key) < (order.firstIndex(of: $1.key) ?? 99, $1.key) }
            .map { family, pool in
                LimitWindow(id: "antigravity-\(family)", title: family, kind: .other,
                            percent: (1 - pool.remaining) * 100, resetsAt: pool.resetsAt)
            }

        // The menu bar shows the pool that is closest to its limit.
        if let busiest = windows.indices.max(by: { windows[$0].percent < windows[$1].percent }) {
            let window = windows[busiest]
            windows[busiest] = LimitWindow(id: window.id, title: window.title, kind: .session,
                                           percent: window.percent, resetsAt: window.resetsAt)
        }
        return windows
    }

    private static func family(of modelID: String) -> String? {
        let id = modelID.lowercased()
        if id.hasPrefix("claude") || id.hasPrefix("gpt") { return "Claude & GPT" }
        guard id.hasPrefix("gemini"), !id.contains("image") else { return nil }
        return id.contains("flash") ? "Gemini Flash" : "Gemini Pro"
    }

    private static func plan(_ account: LoadResponse) -> String? {
        if let paid = account.paidTier?.name { return paid }
        if account.currentTier?.id == "free-tier" { return "Free" }
        return account.currentTier?.name
    }

    // MARK: - Networking

    private static func post<T: Decodable>(_ method: String, token: String, body: [String: Any]) async throws -> T {
        var request = URLRequest(url: URL(string: baseURL + method)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("antigravity", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        switch HTTPURLResponse.status(of: response) {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 401, 403: throw ProviderError.expired
        case let code: throw ProviderError.http(code)
        }
    }

    // MARK: - Login

    /// The CLI stores its login with go-keyring: "go-keyring-base64:<base64 JSON>".
    private static func loadLogin() -> StoredLogin? {
        guard let data = Keychain.read(service: keychainService, account: keychainAccount),
              let string = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return nil }
        let prefix = "go-keyring-base64:"
        let json = string.hasPrefix(prefix)
            ? Data(base64Encoded: String(string.dropFirst(prefix.count)))
            : string.data(using: .utf8)
        return json.flatMap { try? JSONDecoder().decode(StoredLogin.self, from: $0) }
    }

    /// Lets `agy` refresh its own token. `agy models` only lists models, but
    /// it signs in first, which writes a fresh token back to the Keychain.
    private static func refreshThroughCLI() async {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", "agy models"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return }
            let deadline = Date().addingTimeInterval(45)
            while process.isRunning && Date() < deadline {
                try? await Task.sleep(for: .milliseconds(250))
            }
            if process.isRunning { process.terminate() }
        }.value
    }
}
