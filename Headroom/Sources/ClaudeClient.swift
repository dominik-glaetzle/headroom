import Foundation

/// Reads the OAuth login that Claude Code stores on this Mac and asks
/// Anthropic for the account's plan usage. Headroom never stores or
/// refreshes the token itself; it only reuses Claude Code's login.
enum ClaudeClient {
    private struct Credentials: Decodable {
        let claudeAiOauth: OAuth?

        struct OAuth: Decodable {
            let accessToken: String
            let expiresAt: Double?
            let subscriptionType: String?
        }
    }

    private struct Response: Decodable {
        struct Window: Decodable {
            let utilization: Double
            let resetsAt: Date?
            enum CodingKeys: String, CodingKey {
                case utilization
                case resetsAt = "resets_at"
            }
        }
        struct Breakdown: Decodable {
            struct Row: Decodable {
                let key: String
                let displayName: String
                let percent: Int
                enum CodingKeys: String, CodingKey {
                    case key, percent
                    case displayName = "display_name"
                }
            }
            let rows: [Row]
        }

        let fiveHour: Window?
        let sevenDay: Window?
        let sevenDayOpus: Window?
        let sevenDaySonnet: Window?
        let sevenDayBreakdown: Breakdown?

        enum CodingKeys: String, CodingKey {
            case fiveHour = "five_hour"
            case sevenDay = "seven_day"
            case sevenDayOpus = "seven_day_opus"
            case sevenDaySonnet = "seven_day_sonnet"
            case sevenDayBreakdown = "seven_day_breakdown"
        }
    }

    /// True when a Claude Code login exists, without reading the secret.
    static var hasLogin: Bool {
        if FileManager.default.fileExists(atPath: credentialsFile.path) { return true }
        return runSecurity(["find-generic-password", "-s", keychainService]) != nil
    }

    static func fetch() async throws -> UsageSnapshot {
        guard let oauth = loadCredentials()?.claudeAiOauth else { throw ProviderError.notConnected }
        if let expiresAt = oauth.expiresAt, Date(timeIntervalSince1970: expiresAt / 1000) < Date() {
            throw ProviderError.expired
        }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(oauth.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        switch HTTPURLResponse.status(of: response) {
        case 200: break
        case 401: throw ProviderError.expired
        case let code: throw ProviderError.http(code)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: string) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: string) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(string)"))
        }
        let usage = try decoder.decode(Response.self, from: data)

        var windows: [LimitWindow] = []
        func add(_ window: Response.Window?, _ id: String, _ title: String, _ kind: LimitWindow.Kind) {
            guard let window else { return }
            windows.append(LimitWindow(id: id, title: title, kind: kind, percent: window.utilization, resetsAt: window.resetsAt))
        }
        add(usage.fiveHour, "five_hour", "Session (5h)", .session)
        add(usage.sevenDay, "seven_day", "Weekly (all models)", .weekly)
        add(usage.sevenDayOpus, "seven_day_opus", "Weekly (Opus)", .other)
        add(usage.sevenDaySonnet, "seven_day_sonnet", "Weekly (Sonnet)", .other)

        let breakdown = (usage.sevenDayBreakdown?.rows ?? [])
            .filter { $0.percent > 0 }
            .map { BreakdownItem(id: $0.key, name: $0.displayName, percent: $0.percent) }

        return UsageSnapshot(plan: oauth.subscriptionType?.capitalized, windows: windows, breakdown: breakdown)
    }

    // MARK: - Credentials

    private static let keychainService = "Claude Code-credentials"

    private static var credentialsFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/.credentials.json")
    }

    /// Claude Code keeps its login in the login Keychain on macOS (and in
    /// ~/.claude/.credentials.json on some setups). The Keychain item is read
    /// through /usr/bin/security so the item's existing access list applies:
    /// macOS asks once and "Always Allow" keeps it quiet afterwards.
    private static func loadCredentials() -> Credentials? {
        if let data = runSecurity(["find-generic-password", "-s", keychainService, "-w"]),
           let credentials = try? JSONDecoder().decode(Credentials.self, from: data),
           credentials.claudeAiOauth != nil {
            return credentials
        }
        if let data = try? Data(contentsOf: credentialsFile) {
            return try? JSONDecoder().decode(Credentials.self, from: data)
        }
        return nil
    }

    private static func runSecurity(_ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
}
