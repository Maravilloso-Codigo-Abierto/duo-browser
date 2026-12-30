import XCTest
@testable import DuoBrowser

final class UpdateCheckerTests: XCTestCase {
    func testNewerVersions() {
        XCTAssertTrue(UpdateChecker.isNewer("1.0.1", than: "1.0.0"))
        XCTAssertTrue(UpdateChecker.isNewer("1.2.0", than: "1.1.9"))
        XCTAssertTrue(UpdateChecker.isNewer("2.0", than: "1.9.9"))
        XCTAssertTrue(UpdateChecker.isNewer("v1.1.0", than: "1.0.0"))
        XCTAssertTrue(UpdateChecker.isNewer("1.2.1", than: "1.2"))
        XCTAssertTrue(UpdateChecker.isNewer("1.2.0-beta", than: "1.1.9"))
    }

    func testSameOrOlderVersions() {
        XCTAssertFalse(UpdateChecker.isNewer("1.0.0", than: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.2", than: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.1.9", than: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("v1.0.0", than: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.9.9", than: "1.0.0"))
    }

    // MARK: - Update verification

    func testVerifyAcceptsSignedAppWithMatchingVersion() throws {
        let app = try makeApp(version: "1.1.0", signed: true)
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        XCTAssertNoThrow(try UpdateChecker.verify(app: app, expectedVersion: "1.1.0"))
    }

    func testVerifyRejectsVersionMismatch() throws {
        let app = try makeApp(version: "1.0.0", signed: true)
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        XCTAssertThrowsError(try UpdateChecker.verify(app: app, expectedVersion: "1.1.0")) { error in
            XCTAssertTrue(error.localizedDescription.contains("does not match"))
        }
    }

    func testVerifyRejectsUnsignedApp() throws {
        let app = try makeApp(version: "1.1.0", signed: false)
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        XCTAssertThrowsError(try UpdateChecker.verify(app: app, expectedVersion: "1.1.0")) { error in
            XCTAssertTrue(error.localizedDescription.contains("code signature"))
        }
    }

    func testVerifyRejectsAppWithoutVersion() throws {
        let app = try makeApp(version: nil, signed: true)
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        XCTAssertThrowsError(try UpdateChecker.verify(app: app, expectedVersion: "1.1.0"))
    }

    private func makeApp(version: String?, signed: Bool) throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("UpdateVerifyTests-\(UUID().uuidString)")
        let app = root.appendingPathComponent("DuoBrowser.app")
        let macos = app.appendingPathComponent("Contents/MacOS")
        try fm.createDirectory(at: macos, withIntermediateDirectories: true)
        let executable = macos.appendingPathComponent("DuoBrowser")
        try "#!/bin/sh\nexit 0\n".write(to: executable, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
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
}
