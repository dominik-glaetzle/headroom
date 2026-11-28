import Foundation

/// Reads the ChatGPT login the Codex CLI stores in ~/.codex/auth.json and
/// asks ChatGPT for the account's Codex rate limits.
enum CodexClient {
    private struct Credentials: Decodable {
        let tokens: Tokens?

        struct Tokens: Decodable {
            let accessToken: String?
            let idToken: String?
            let accountId: String?
            enum CodingKeys: String, CodingKey {
                case accessToken = "access_token"
                case idToken = "id_token"
                case accountId = "account_id"
            }
        }
    }

    private struct Response: Decodable {
        struct Window: Decodable {
            let usedPercent: Double
            let limitWindowSeconds: Int?
            let resetAt: Date?
            enum CodingKeys: String, CodingKey {
                case usedPercent = "used_percent"
                case limitWindowSeconds = "limit_window_seconds"
                case resetAt = "reset_at"
            }
        }
        struct RateLimit: Decodable {
            let primary: Window?
            let secondary: Window?
            enum CodingKeys: String, CodingKey {
                case primary = "primary_window"
                case secondary = "secondary_window"
            }
        }

        let planType: String?
        let rateLimit: RateLimit?

        enum CodingKeys: String, CodingKey {
            case planType = "plan_type"
            case rateLimit = "rate_limit"
        }
    }

    static var authFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/auth.json")
    }

    static var hasLogin: Bool { loadCredentials()?.tokens?.accessToken != nil }

    static func fetch() async throws -> UsageSnapshot {
        guard let tokens = loadCredentials()?.tokens, let token = tokens.accessToken else {
            throw ProviderError.notConnected
        }

        var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let accountId = tokens.accountId {
            request.setValue(accountId, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        switch HTTPURLResponse.status(of: response) {
        case 200: break
        case 401, 403: throw ProviderError.expired
        case let code: throw ProviderError.http(code)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let usage = try decoder.decode(Response.self, from: data)

        let windows = [usage.rateLimit?.primary, usage.rateLimit?.secondary]
            .compactMap { $0 }
            .enumerated()
            .map { index, window in
                let (title, kind) = describe(window, fallbackKind: index == 0 ? .session : .weekly)
                return LimitWindow(id: "codex-\(index)", title: title, kind: kind, percent: window.usedPercent, resetsAt: window.resetAt)
            }

        let plan = usage.planType ?? tokens.idToken.flatMap(planFromIDToken)
        return UsageSnapshot(plan: plan.map(prettyPlan), windows: windows)
    }

    private static func describe(_ window: Response.Window, fallbackKind: LimitWindow.Kind) -> (String, LimitWindow.Kind) {
        guard let seconds = window.limitWindowSeconds else {
            return (fallbackKind == .session ? "Session" : "Weekly", fallbackKind)
        }
        let hours = seconds / 3600
        if hours >= 24 * 6 { return ("Weekly", .weekly) }
        if hours >= 24 { return ("\(hours / 24)-day window", .other) }
        if hours >= 1 { return ("Session (\(hours)h)", .session) }
        return ("Session (\(seconds / 60)m)", .session)
    }

    private static func loadCredentials() -> Credentials? {
        guard let data = try? Data(contentsOf: authFile) else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    /// The id_token is a JWT whose payload carries the ChatGPT plan.
    private static func planFromIDToken(_ jwt: String) -> String? {
        let parts = jwt.split(separator: ".")
        guard parts.count > 1 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64),
              let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let auth = payload["https://api.openai.com/auth"] as? [String: Any]
        else { return nil }
        return auth["chatgpt_plan_type"] as? String
    }

    private static func prettyPlan(_ plan: String) -> String {
        plan.replacingOccurrences(of: "_", with: " ").capitalized
    }
}
