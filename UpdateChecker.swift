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

    enum InstallStage: Equatable {
        case downloading(Double?)
        case installing
    }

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

        let panel = UpdateProgressPanel()
        panel.show()
        Self.installUpdate(
            from: zipURL,
            releaseVersion: release.version,
            replacing: currentApp,
            workDir: workDir,
            onProgress: { stage in
                switch stage {
                case .downloading(let fraction):
                    panel.setDownloadProgress(fraction)
                case .installing:
                    panel.setInstalling()
                }
            },
            onRelaunch: { [weak self] app in
                panel.close()
                self?.relaunch(app)
            },
            completion: { [weak self] result in
                if case .failure(let error) = result {
                    panel.close()
                    self?.showAlert(title: "Update failed", message: error.localizedDescription)
                }
            }
        )
    }

    private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
        private let destination: URL
        private let onProgress: (Double?) -> Void
        private let onFinish: (Result<URL, Error>) -> Void
        private var finished = false

        init(
            destination: URL,
            onProgress: @escaping (Double?) -> Void,
            onFinish: @escaping (Result<URL, Error>) -> Void
        ) {
            self.destination = destination
            self.onProgress = onProgress
            self.onFinish = onFinish
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            let fraction: Double? = totalBytesExpectedToWrite > 0
                ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
                : nil
            onProgress(fraction)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            guard !finished else { return }
            finished = true
            if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
                onFinish(.failure(UpdateError.message("The update download failed (status \(http.statusCode)).")))
                return
            }
            do {
                let fm = FileManager.default
                try? fm.removeItem(at: destination)
                try fm.moveItem(at: location, to: destination)
                onFinish(.success(destination))
            } catch {
                onFinish(.failure(error))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            session.finishTasksAndInvalidate()
            guard !finished else { return }
            finished = true
            onFinish(.failure(error ?? UpdateError.message("The update download failed.")))
        }
    }

    /// Download the release zip, unpack and verify it, then replace `currentApp`.
    /// Calls `onProgress` for each stage and `onRelaunch` with the replaced app on success.
    /// All callbacks run on the main queue.
    static func installUpdate(
        from zipURL: URL,
        releaseVersion: String,
        replacing currentApp: URL,
        workDir: URL,
        onProgress: @escaping (InstallStage) -> Void,
        onRelaunch: @escaping (URL) -> Void,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        let fm = FileManager.default
        let zipFile = workDir.appendingPathComponent("update.zip")
        let delegate = DownloadDelegate(
            destination: zipFile,
            onProgress: { fraction in
                DispatchQueue.main.async { onProgress(.downloading(fraction)) }
            },
            onFinish: { downloadResult in
                DispatchQueue.global().async {
                    let result: Result<URL, Error>
                    switch downloadResult {
                    case .failure(let error):
                        result = .failure(error)
                    case .success(let zipFile):
                        do {
                            DispatchQueue.main.async { onProgress(.installing) }
                            let newApp = try unpack(
                                zipFile: zipFile,
                                into: workDir.appendingPathComponent("unpacked"),
                                expectedVersion: releaseVersion
                            )
                            try replaceApp(at: currentApp, with: newApp, workDir: workDir)
                            result = .success(currentApp)
                        } catch {
                            result = .failure(error)
                        }
                    }

                    DispatchQueue.main.async {
                        if case .failure = result {
                            let backup = workDir.appendingPathComponent("backup/DuoBrowser.app")
                            if !fm.fileExists(atPath: backup.path) {
                                try? fm.removeItem(at: workDir)
                            }
                        }
                        switch result {
                        case .success(let app):
                            onRelaunch(app)
                            completion(.success(app))
                        case .failure(let error):
                            completion(.failure(error))
                        }
                    }
                }
            }
        )
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        session.downloadTask(with: zipURL).resume()
    }

    static func unpack(zipFile: URL, into unzipDir: URL, expectedVersion: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: unzipDir, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", zipFile.path, unzipDir.path])
        let contents = try fm.contentsOfDirectory(at: unzipDir, includingPropertiesForKeys: nil)
        guard let app = contents.first(where: { $0.pathExtension == "app" }) else {
            throw UpdateError.message("The update file does not contain Duo Browser.")
        }
        try verify(app: app, expectedVersion: expectedVersion)
        return app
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

    static func replaceApp(at currentApp: URL, with newApp: URL, workDir: URL) throws {
        let fm = FileManager.default
        let backup = workDir.appendingPathComponent("backup/DuoBrowser.app")
        try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try fm.moveItem(at: currentApp, to: backup)
        } catch {
            throw UpdateError.message("Could not replace the app at \(currentApp.path). \(error.localizedDescription)")
        }
        do {
            try fm.moveItem(at: newApp, to: currentApp)
        } catch let moveError {
            do {
                try fm.moveItem(at: backup, to: currentApp)
            } catch {
                throw UpdateError.message("Could not restore the old app. A copy is at \(backup.path).")
            }
            throw UpdateError.message("Could not replace the app at \(currentApp.path). \(moveError.localizedDescription)")
        }
        _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", currentApp.path])
        try? fm.removeItem(at: workDir)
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

final class UpdateProgressPanel {
    private let panel: NSPanel
    private let indicator: NSProgressIndicator
    private let label: NSTextField

    init() {
        let width: CGFloat = 340
        let height: CGFloat = 92
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Duo Browser Update"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.hidesOnDeactivate = false

        let label = NSTextField(labelWithString: "Downloading update…")
        label.font = .systemFont(ofSize: 13)
        label.alignment = .center
        label.frame = NSRect(x: 20, y: 48, width: width - 40, height: 20)

        let indicator = NSProgressIndicator()
        indicator.style = .bar
        indicator.isIndeterminate = true
        indicator.minValue = 0
        indicator.maxValue = 1
        indicator.frame = NSRect(x: 20, y: 20, width: width - 40, height: 20)
        indicator.startAnimation(nil)

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.addSubview(label)
        content.addSubview(indicator)
        panel.contentView = content

        self.panel = panel
        self.label = label
        self.indicator = indicator
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        panel.center()
        panel.orderFrontRegardless()
    }

    func close() {
        panel.orderOut(nil)
    }

    func setDownloadProgress(_ fraction: Double?) {
        if let fraction = fraction {
            indicator.stopAnimation(nil)
            indicator.isIndeterminate = false
            indicator.doubleValue = fraction
            label.stringValue = "Downloading update… \(Int((fraction * 100).rounded()))%"
        } else {
            indicator.isIndeterminate = true
            indicator.startAnimation(nil)
            label.stringValue = "Downloading update…"
        }
    }

    func setInstalling() {
        indicator.isIndeterminate = true
        indicator.startAnimation(nil)
        label.stringValue = "Installing update…"
    }
}
