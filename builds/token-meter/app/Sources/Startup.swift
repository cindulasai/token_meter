import Foundation

enum StartupRegistration {
    static let label = "com.cindulasai.TokenMeter.login"
    static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist") }
    static var enabled: Bool { FileManager.default.fileExists(atPath: file.path) }
    static func setEnabled(_ enabled: Bool, app: URL = Bundle.main.bundleURL) throws {
        if enabled {
            guard app.pathExtension == "app", FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/TokenMeter").path) else {
                throw NSError(domain: label, code: 1, userInfo: [NSLocalizedDescriptionKey: "Build and launch the installed Token Meter.app before enabling startup."])
            }
            let config: [String: Any] = ["Label": label, "ProgramArguments": ["/usr/bin/open", "-g", app.path], "RunAtLoad": true, "ProcessType": "Interactive"]
            let data = try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } else if self.enabled { try FileManager.default.removeItem(at: file) }
    }
}
