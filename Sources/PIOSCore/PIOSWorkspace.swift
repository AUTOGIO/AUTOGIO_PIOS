import Foundation

/// Resolves PIOS workspace directories and parses `.unifi.local.env` cleanly in Swift.
public struct PIOSWorkspace: Sendable {
    public let rootURL: URL

    public init(rootURL: URL? = nil) throws {
        if let rootURL {
            self.rootURL = rootURL
        } else {
            self.rootURL = try PIOSWorkspace.resolveRootURL()
        }
    }

    public var configDirURL: URL { rootURL.appendingPathComponent("config") }
    public var schemaURL: URL { configDirURL.appendingPathComponent("schema.sql") }
    public var unifiEnvURL: URL { configDirURL.appendingPathComponent(".unifi.local.env") }
    public var dataDirURL: URL { rootURL.appendingPathComponent("data") }
    public var reportsDirURL: URL { dataDirURL.appendingPathComponent("reports") }
    public var intelligenceDirURL: URL { dataDirURL.appendingPathComponent("intelligence") }
    public var intelDBURL: URL { intelligenceDirURL.appendingPathComponent("unifi_intel.sqlite") }
    public var haStateURL: URL { intelligenceDirURL.appendingPathComponent("ha_state.json") }

    public static func resolveRootURL(
        explicitPath: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        currentDirectoryPath: String = FileManager.default.currentDirectoryPath,
        executablePath: String = CommandLine.arguments.first ?? ""
    ) throws -> URL {
        let fm = FileManager.default

        if let explicitPath, !explicitPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let url = URL(fileURLWithPath: expandTilde(explicitPath))
            guard fm.fileExists(atPath: url.appendingPathComponent("config/schema.sql").path) else {
                throw PIOSError.workspaceNotFound("No config/schema.sql found under \(url.path)")
            }
            return url
        }

        if let envRoot = environment["PIOS_REPO_ROOT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envRoot.isEmpty {
            let url = URL(fileURLWithPath: expandTilde(envRoot))
            if fm.fileExists(atPath: url.appendingPathComponent("config/schema.sql").path) {
                return url
            }
        }

        if let found = walkUp(from: URL(fileURLWithPath: currentDirectoryPath), fm: fm) {
            return found
        }

        if !executablePath.isEmpty {
            let resolved = URL(fileURLWithPath: executablePath).resolvingSymlinksInPath()
            if let found = walkUp(from: resolved.deletingLastPathComponent(), fm: fm) {
                return found
            }
        }

        let defaultPath = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Workspace/20-29_Projects/22_apple-native/autogio-pios")
        if fm.fileExists(atPath: defaultPath.appendingPathComponent("config/schema.sql").path) {
            return defaultPath
        }

        throw PIOSError.workspaceNotFound("Could not locate AUTOGIO_PIOS workspace (missing config/schema.sql). Pass --repo <path>.")
    }

    private static func walkUp(from start: URL, fm: FileManager) -> URL? {
        var dir = start.standardizedFileURL
        for _ in 0..<8 {
            if fm.fileExists(atPath: dir.appendingPathComponent("config/schema.sql").path) {
                return dir
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        return nil
    }

    public static func expandTilde(_ path: String) -> String {
        if path == "~" { return NSHomeDirectory() }
        if path.hasPrefix("~/") { return NSHomeDirectory() + "/" + path.dropFirst(2) }
        return path
    }

    /// Parses key=value `.env` text without spawning a shell.
    public static func parseDotEnv(_ content: String) -> [String: String] {
        var values: [String: String] = [:]
        for rawLine in content.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") {
                line = String(line.dropFirst("export ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let eqIdx = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eqIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            var val = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if (val.hasPrefix("\"") && val.hasSuffix("\"")) || (val.hasPrefix("'") && val.hasSuffix("'")) {
                if val.count >= 2 {
                    val = String(val.dropFirst().dropLast())
                }
            }
            if !key.isEmpty {
                values[key] = val
            }
        }
        return values
    }

    public func loadUniFiCredentials(environment: [String: String] = ProcessInfo.processInfo.environment) -> UniFiCredentials {
        var envValues: [String: String] = [:]
        if let fileText = try? String(contentsOf: unifiEnvURL, encoding: .utf8) {
            envValues = PIOSWorkspace.parseDotEnv(fileText)
        }

        func pick(_ key: String, fallback: String = "") -> String {
            if let proc = environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !proc.isEmpty {
                return proc
            }
            if let fileVal = envValues[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !fileVal.isEmpty {
                return fileVal
            }
            return fallback
        }

        let certRaw = pick("UNIFI_CA_CERT")
        return UniFiCredentials(
            host: pick("UNIFI_HOST", fallback: "192.168.0.1"),
            site: pick("UNIFI_SITE", fallback: "default"),
            username: pick("UNIFI_USERNAME"),
            password: pick("UNIFI_PASSWORD"),
            caCertPath: certRaw.isEmpty ? nil : PIOSWorkspace.expandTilde(certRaw)
        )
    }
}
