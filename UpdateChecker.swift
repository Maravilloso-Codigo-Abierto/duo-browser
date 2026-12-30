import AppKit

enum UpdateError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

final class UpdateChecker {
    static let shared = UpdateChecker()

    static let repository = "Maravilloso-Codigo-Abierto/duo-browser"
    static let latestReleaseURL = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    private static let lastCheckKey = "duoLastUpdateCheck"
    private static let checkInterval: TimeInterval = 24 * 60 * 60

    private var checking = false

    private init() {}

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    // MARK: - Version comparison

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = versionParts(candidate)
        let b = versionParts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func versionParts(_ version: String) -> [Int] {
        var s = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        s = s.split(separator: "-").first.map(String.init) ?? s
        return s.split(separator: ".").map { Int($0.prefix(while: { $0.isNumber })) ?? 0 }
    }

    // MARK: - Check

    func checkForUpdates(silent: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.checking else { return }
            self.checking = true
            self.fetchLatestRelease { result in
                self.checking = false
                switch result {
                case .failure(let error):
                    if !silent {
                        self.showAlert(title: "Update check failed", message: error.localizedDescription)
                    }
                case .success(let release):
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
                    if Self.isNewer(release.version, than: self.currentVersion) {
                        self.promptForUpdate(release)
                    } else if !silent {
                        self.showAlert(
                            title: "You're up to date",
                            message: "Duo Browser \(self.currentVersion) is the latest version."
                        )
                    }
                }
            }
        }
    }

    func checkForUpdatesIfNeeded() {
        let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        let now = Date().timeIntervalSince1970
        if last > 0 && now - last < Self.checkInterval { return }
        checkForUpdates(silent: true)
    }

    struct Release {
        let version: String
        let releaseURL: URL
        let zipURL: URL?
    }

    private func fetchLatestRelease(completion: @escaping (Result<Release, Error>) -> Void) {
        var request = URLRequest(url: Self.latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DuoBrowser/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            let result: Result<Release, Error>
            if let error = error {
                result = .failure(error)
            } else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                result = .failure(UpdateError.message("GitHub returned status \(http.statusCode)."))
            } else if let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String {
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let fallbackURL = URL(string: "https://github.com/\(Self.repository)/releases")!
                let releaseURL = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? fallbackURL
                let assets = json["assets"] as? [[String: Any]] ?? []
                let zips = assets.compactMap { asset -> (String, URL)? in
                    guard let name = asset["name"] as? String, name.hasSuffix(".zip"),
                          let url = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)) else {
                        return nil
                    }
                    return (name, url)
                }
                let zipURL = zips.first(where: { $0.0 == "DuoBrowser-\(version).zip" })?.1 ?? zips.first?.1
                result = .success(Release(version: version, releaseURL: releaseURL, zipURL: zipURL))
            } else {
                result = .failure(UpdateError.message("Could not read the latest release."))
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    // MARK: - Install

    private func promptForUpdate(_ release: Release) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Duo Browser \(release.version) is available"
        alert.informativeText = "You have version \(currentVersion). Install the update and relaunch Duo Browser?"
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "View Release")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            install(release)
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(release.releaseURL)
        default:
            break
        }
    }

    private func install(_ release: Release) {
        guard let zipURL = release.zipURL else {
            showAlert(title: "Update failed", message: "The release does not include an update file.")
            return
        }
        let currentApp = Bundle.main.bundleURL
        guard currentApp.pathExtension == "app" else {
            showAlert(
                title: "Update failed",
                message: "Duo Browser is not running from an app bundle. Download the new version from GitHub."
            )
            return
        }
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("DuoBrowserUpdate-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            showAlert(title: "Update failed", message: error.localizedDescription)
            return
        }

        URLSession.shared.downloadTask(with: zipURL) { [weak self] tempURL, response, error in
            let result: Result<URL, Error>
            if let error = error {
                result = .failure(error)
            } else if let tempURL = tempURL, (response as? HTTPURLResponse)?.statusCode == 200 {
                let zipFile = workDir.appendingPathComponent("update.zip")
                let unzipDir = workDir.appendingPathComponent("unpacked")
                do {
                    try fm.moveItem(at: tempURL, to: zipFile)
                    try fm.createDirectory(at: unzipDir, withIntermediateDirectories: true)
                    try Self.run("/usr/bin/ditto", ["-x", "-k", zipFile.path, unzipDir.path])
                    let contents = try fm.contentsOfDirectory(at: unzipDir, includingPropertiesForKeys: nil)
                    if let app = contents.first(where: { $0.pathExtension == "app" }) {
                        try Self.verify(app: app, expectedVersion: release.version)
                        result = .success(app)
                    } else {
                        result = .failure(UpdateError.message("The update file does not contain Duo Browser."))
                    }
                } catch {
                    result = .failure(error)
                }
            } else {
                result = .failure(UpdateError.message("The update download failed."))
            }

            DispatchQueue.main.async {
                switch result {
                case .success(let newApp):
                    self?.replaceApp(at: currentApp, with: newApp, workDir: workDir)
                case .failure(let error):
                    try? fm.removeItem(at: workDir)
                    self?.showAlert(title: "Update failed", message: error.localizedDescription)
                }
            }
        }.resume()
    }

    static func verify(app: URL, expectedVersion: String) throws {
        let plistURL = app.appendingPathComponent("Contents/Info.plist")
        guard let plist = NSDictionary(contentsOf: plistURL),
              let version = plist["CFBundleShortVersionString"] as? String else {
            throw UpdateError.message("The update has no version information.")
        }
        guard version == expectedVersion else {
            throw UpdateError.message("The update version (\(version)) does not match the release (\(expectedVersion)).")
        }
        do {
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        } catch {
            throw UpdateError.message("The update has an invalid code signature.")
        }
    }

    private func replaceApp(at currentApp: URL, with newApp: URL, workDir: URL) {
        let fm = FileManager.default
        let backup = workDir.appendingPathComponent("backup/DuoBrowser.app")
        do {
            try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: currentApp, to: backup)
            do {
                try fm.moveItem(at: newApp, to: currentApp)
            } catch {
                try? fm.moveItem(at: backup, to: currentApp)
                throw error
            }
            _ = try? Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", currentApp.path])
            try? fm.removeItem(at: workDir)
            relaunch(currentApp)
        } catch {
            showAlert(
                title: "Update failed",
                message: "Could not replace the app at \(currentApp.path). \(error.localizedDescription)"
            )
        }
    }

    private func relaunch(_ appURL: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", appURL.path]
        try? process.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            NSApp.terminate(nil)
        }
    }

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw UpdateError.message("\(URL(fileURLWithPath: tool).lastPathComponent) failed.")
        }
        return process.terminationStatus
    }

    private func showAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
