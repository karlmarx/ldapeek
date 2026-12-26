import Foundation
import XCTest
@testable import LDAPCore

final class IntegrationTests: XCTestCase {
    func testPlaceholderSeedBaseEntryReachable() throws {
        let env = ProcessInfo.processInfo.environment
        guard let url = env["LDAP_TEST_URL"], !url.isEmpty else {
            throw XCTSkip("LDAP_TEST_URL is not set; skipping integration tests.")
        }

        let toolPath = "/usr/bin/ldapsearch"
        XCTAssertTrue(
            FileManager.default.isExecutableFile(atPath: toolPath),
            "Expected executable ldapsearch at \(toolPath)"
        )

        var tempDirURL: URL?
        defer {
            if let dir = tempDirURL {
                try? FileManager.default.removeItem(at: dir)
            }
        }

        var args = ["-H", url, "-x"]
        if let bindDN = env["LDAP_TEST_BIND_DN"], !bindDN.isEmpty,
           let password = env["LDAP_TEST_PASSWORD"] {
            let baseTemp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let secretDir = baseTemp.appendingPathComponent("ldapeek-int-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(
                at: secretDir,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
            tempDirURL = secretDir

            let secretFile = secretDir.appendingPathComponent("pw")
            let created = FileManager.default.createFile(
                atPath: secretFile.path,
                contents: Data(password.utf8),
                attributes: [.posixPermissions: 0o600]
            )
            XCTAssertTrue(created, "Failed to create temporary 0600 password file")
            args.append(contentsOf: ["-D", bindDN, "-y", secretFile.path])
        }

        let baseDN = env["LDAP_TEST_BASE_DN"] ?? "dc=example,dc=com"
        args.append(contentsOf: ["-LLL", "-o", "nettimeout=10", "-b", baseDN, "-s", "base", "(objectClass=*)", "dn"])

        let process = Process()
        process.executableURL = URL(fileURLWithPath: toolPath)
        process.arguments = args
        process.environment = [
            "PATH": "/usr/bin:/bin",
            "HOME": NSTemporaryDirectory()
        ]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
        let stderr = String(data: stderrData, encoding: .utf8) ?? ""

        XCTAssertEqual(
            process.terminationStatus,
            0,
            "ldapsearch failed with status \(process.terminationStatus): \(stderr)"
        )
        XCTAssertTrue(
            stdout.lowercased().contains("dn: \(baseDN.lowercased())"),
            "Expected base DN \(baseDN) in output, got: \(stdout)"
        )
    }
}
