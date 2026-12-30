import XCTest
@testable import DuoBrowser

final class UpdateInstallTests: XCTestCase {
    private var server: LocalHTTPServer!
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        server = try LocalHTTPServer()
        root = fm.temporaryDirectory.appendingPathComponent("UpdateInstallTests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        server?.stop()
        server = nil
        if let root = root {
            try? fm.removeItem(at: root)
        }
    }

    // MARK: - Full install path

    func testInstallUpdateDownloadsReplacesAppAndRelaunches() throws {
        let current = try makeApp(name: "Installed/DuoBrowser.app", version: "1.0.0", marker: "old", signed: true)
        let newApp = try makeApp(name: "Build/DuoBrowser.app", version: "1.1.0", marker: "new", signed: true)
        server.addFile("/DuoBrowser-1.1.0.zip", data: try zipApp(newApp))

        let run = install(current: current, zipPath: "/DuoBrowser-1.1.0.zip", releaseVersion: "1.1.0")

        guard case .success(let replaced)? = run.result else {
            return XCTFail("Install failed: \(String(describing: run.result))")
        }
        XCTAssertEqual(replaced, current)
        XCTAssertEqual(run.relaunched, current, "The new app must be relaunched")
        XCTAssertEqual(try version(of: current), "1.1.0")
        XCTAssertEqual(try marker(of: current), "new")
        XCTAssertTrue(
            run.stages.contains(where: { if case .downloading = $0 { return true } else { return false } }),
            "Expected a download progress update: \(run.stages)"
        )
        XCTAssertEqual(run.stages.last, .installing, "The last stage must be installing: \(run.stages)")
        XCTAssertFalse(
            run.stages.drop(while: { $0 != .installing }).contains(where: { if case .downloading = $0 { return true } else { return false } }),
            "Download progress must come before installing"
        )
        XCTAssertNoThrow(try UpdateChecker.verify(app: current, expectedVersion: "1.1.0"))
        XCTAssertFalse(fm.fileExists(atPath: run.workDir.path), "The work folder must be removed")
        XCTAssertGreaterThanOrEqual(server.requestCount("/DuoBrowser-1.1.0.zip"), 1)
    }

    // MARK: - Failing installs must keep the old app

    func testInstallUpdateRejectsWrongVersionAndKeepsOldApp() throws {
        let current = try makeApp(name: "Installed/DuoBrowser.app", version: "1.0.0", marker: "old", signed: true)
        let newApp = try makeApp(name: "Build/DuoBrowser.app", version: "1.0.0", marker: "new", signed: true)
        server.addFile("/DuoBrowser-1.1.0.zip", data: try zipApp(newApp))

        let run = install(current: current, zipPath: "/DuoBrowser-1.1.0.zip", releaseVersion: "1.1.0")

        assertFailed(run, message: "does not match", current: current, marker: "old", version: "1.0.0")
    }

    func testInstallUpdateRejectsUnsignedAppAndKeepsOldApp() throws {
        let current = try makeApp(name: "Installed/DuoBrowser.app", version: "1.0.0", marker: "old", signed: true)
        let newApp = try makeApp(name: "Build/DuoBrowser.app", version: "1.1.0", marker: "new", signed: false)
        server.addFile("/DuoBrowser-1.1.0.zip", data: try zipApp(newApp))

        let run = install(current: current, zipPath: "/DuoBrowser-1.1.0.zip", releaseVersion: "1.1.0")

        assertFailed(run, message: "code signature", current: current, marker: "old", version: "1.0.0")
    }

    func testInstallUpdateRejectsDownloadFailureAndKeepsOldApp() throws {
        let current = try makeApp(name: "Installed/DuoBrowser.app", version: "1.0.0", marker: "old", signed: true)

        let run = install(current: current, url: URL(string: "http://127.0.0.1:1/DuoBrowser-1.1.0.zip")!, releaseVersion: "1.1.0")

        assertFailed(run, message: nil, current: current, marker: "old", version: "1.0.0")
    }

    func testReplaceAppRestoresOldAppWhenMoveFails() throws {
        let current = try makeApp(name: "Installed/DuoBrowser.app", version: "1.0.0", marker: "old", signed: true)
        let missing = root.appendingPathComponent("Missing/DuoBrowser.app")
        let workDir = root.appendingPathComponent("work-restore")
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

        XCTAssertThrowsError(try UpdateChecker.replaceApp(at: current, with: missing, workDir: workDir))

        XCTAssertEqual(try version(of: current), "1.0.0")
        XCTAssertEqual(try marker(of: current), "old")
        XCTAssertNoThrow(try UpdateChecker.verify(app: current, expectedVersion: "1.0.0"))
    }

    // MARK: - Helpers

    private struct InstallRun {
        let result: Result<URL, Error>?
        let relaunched: URL?
        let stages: [UpdateChecker.InstallStage]
        let workDir: URL
    }

    private func install(current: URL, zipPath: String, releaseVersion: String) -> InstallRun {
        install(current: current, url: URL(string: server.url(zipPath))!, releaseVersion: releaseVersion)
    }

    private func install(current: URL, url: URL, releaseVersion: String) -> InstallRun {
        let workDir = root.appendingPathComponent("work-\(UUID().uuidString)")
        try? fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        let done = expectation(description: "install completes")
        var result: Result<URL, Error>?
        var relaunched: URL?
        var stages: [UpdateChecker.InstallStage] = []
        UpdateChecker.installUpdate(
            from: url,
            releaseVersion: releaseVersion,
            replacing: current,
            workDir: workDir,
            onProgress: { stages.append($0) },
            onRelaunch: { relaunched = $0 },
            completion: { outcome in
                result = outcome
                done.fulfill()
            }
        )
        wait(for: [done], timeout: 15)
        return InstallRun(result: result, relaunched: relaunched, stages: stages, workDir: workDir)
    }

    private func assertFailed(
        _ run: InstallRun,
        message: String?,
        current: URL,
        marker: String,
        version: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard case .failure(let error)? = run.result else {
            return XCTFail("Install should fail: \(String(describing: run.result))", file: file, line: line)
        }
        if let message = message {
            XCTAssertTrue(
                error.localizedDescription.contains(message),
                "Unexpected error: \(error.localizedDescription)",
                file: file,
                line: line
            )
        }
        XCTAssertNil(run.relaunched, "The app must not relaunch after a failed install", file: file, line: line)
        XCTAssertEqual(try? self.version(of: current), version, file: file, line: line)
        XCTAssertEqual(try? self.marker(of: current), marker, file: file, line: line)
        XCTAssertNoThrow(try UpdateChecker.verify(app: current, expectedVersion: version), file: file, line: line)
        XCTAssertFalse(fm.fileExists(atPath: run.workDir.path), "The work folder must be removed", file: file, line: line)
    }

    private func version(of app: URL) throws -> String? {
        let plistURL = app.appendingPathComponent("Contents/Info.plist")
        let plist = NSDictionary(contentsOf: plistURL)
        return plist?["CFBundleShortVersionString"] as? String
    }

    private func marker(of app: URL) throws -> String {
        let markerURL = app.appendingPathComponent("Contents/Resources/marker.txt")
        return try String(contentsOf: markerURL, encoding: .utf8)
    }

    private func makeApp(name: String, version: String?, marker: String?, signed: Bool) throws -> URL {
        let app = root.appendingPathComponent(name)
        let macos = app.appendingPathComponent("Contents/MacOS")
        let resources = app.appendingPathComponent("Contents/Resources")
        try fm.createDirectory(at: macos, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        let executable = macos.appendingPathComponent("DuoBrowser")
        try "#!/bin/sh\nexit 0\n".write(to: executable, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        if let marker = marker {
            try marker.write(to: resources.appendingPathComponent("marker.txt"), atomically: true, encoding: .utf8)
        }
        var plist: [String: Any] = [
            "CFBundleExecutable": "DuoBrowser",
            "CFBundleIdentifier": "com.duobrowser.app",
            "CFBundlePackageType": "APPL"
        ]
        if let version = version {
            plist["CFBundleShortVersionString"] = version
        }
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
        if signed {
            try UpdateChecker.run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        }
        return app
    }

    private func zipApp(_ app: URL) throws -> Data {
        let zip = root.appendingPathComponent("\(UUID().uuidString).zip")
        try UpdateChecker.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, zip.path])
        return try Data(contentsOf: zip)
    }
}
