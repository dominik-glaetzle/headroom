import Foundation

/// Reads generic passwords that other tools stored in the login Keychain.
/// Goes through /usr/bin/security so each item's existing access list
/// applies: macOS asks once, and "Always Allow" keeps it quiet afterwards.
enum Keychain {
    static func read(service: String, account: String? = nil) -> Data? {
        var arguments = ["find-generic-password", "-s", service]
        if let account { arguments += ["-a", account] }
        return run(arguments + ["-w"])
    }

    static func exists(service: String, account: String? = nil) -> Bool {
        var arguments = ["find-generic-password", "-s", service]
        if let account { arguments += ["-a", account] }
        return run(arguments) != nil
    }

    private static func run(_ arguments: [String]) -> Data? {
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
