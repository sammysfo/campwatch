import Foundation
import Security

/// Optional email alerts through Gmail. The app password lives in the Keychain.
enum Email {
    private static let service = "com.sammysfo.campwatch.gmail"

    static var address: String {
        get { UserDefaults.standard.string(forKey: "emailAddress") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "emailAddress") }
    }
    static var isOn: Bool { !address.isEmpty }

    /// Google's app passwords are 16 letters, often shown with spaces. Normal passwords almost never are.
    static func isAppPassword(_ text: String) -> Bool {
        let clean = text.filter { !$0.isWhitespace }
        return clean.count == 16 && clean.allSatisfy { $0.isASCII && $0.isLetter }
    }

    static func savePassword(_ password: String) throws {
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
        SecItemDelete(query as CFDictionary)
        // Google displays app passwords with spaces in them
        let clean = password.filter { !$0.isWhitespace }
        guard !clean.isEmpty else { return }
        var item = query
        item[kSecValueData] = Data(clean.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw CampError("Couldn't save the password to your Keychain (\(status))")
        }
    }

    private static func password() throws -> String {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecReturnData: true,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let password = String(data: data, encoding: .utf8)
        else { throw CampError("Couldn't read the email password from your Keychain") }
        return password
    }

    static func send(subject: String, body: String) async throws {
        let address = self.address
        try await Task.detached { try sendNow(address, subject, body) }.value
    }

    /// macOS has no SMTP API, but it ships with curl, which speaks SMTP.
    private static func sendNow(_ address: String, _ subject: String, _ body: String) throws {
        let message = [
            "From: Campwatch <\(address)>",
            "To: \(address)",
            "Subject: =?utf-8?B?\(Data(subject.utf8).base64EncodedString())?=",
            "MIME-Version: 1.0",
            "Content-Type: text/plain; charset=utf-8",
            "Content-Transfer-Encoding: base64",
            "",
            Data(body.utf8).base64EncodedString(options: [.lineLength76Characters]),
            "",
        ].joined(separator: "\r\n")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(message.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        func quote(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        // Passed on stdin, so the password never shows up in the process list
        let config = """
        url = "smtp://smtp.gmail.com:587"
        ssl-reqd
        silent
        max-time = 60
        user = \(quote("\(address):\(try password())"))
        mail-from = \(quote(address))
        mail-rcpt = \(quote(address))
        upload-file = \(quote(file.path))
        """

        let curl = Process()
        curl.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        curl.arguments = ["-q", "--config", "-"]
        let input = Pipe()
        curl.standardInput = input
        curl.standardOutput = FileHandle.nullDevice
        curl.standardError = FileHandle.nullDevice
        try curl.run()
        try input.fileHandleForWriting.write(contentsOf: Data(config.utf8))
        try input.fileHandleForWriting.close()
        curl.waitUntilExit()

        switch curl.terminationStatus {
        case 0: return
        case 67: throw CampError("Gmail rejected the address or app password")
        default: throw CampError("Couldn't send email (curl error \(curl.terminationStatus))")
        }
    }
}
