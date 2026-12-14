import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct GmailDesktopClient: Codable, Equatable {
    let clientID: String
    let clientSecret: String

    private enum CodingKeys: String, CodingKey { case clientID = "client_id", clientSecret = "client_secret" }
    private struct Download: Decodable { let installed: GmailDesktopClient }

    static func imported(from data: Data) throws -> Self {
        guard data.count <= 64_000, let client = try? JSONDecoder().decode(Download.self, from: data).installed,
              client.clientID.hasSuffix(".apps.googleusercontent.com"), !client.clientSecret.isEmpty,
              !client.clientID.contains(where: \.isWhitespace), !client.clientSecret.contains(where: \.isWhitespace) else {
            throw GmailFailure.message("Peeklo needs a valid Google Desktop OAuth client configuration.")
        }
        return client
    }
}

enum GmailFailure: LocalizedError {
    case message(String), reconnect

    var errorDescription: String? {
        switch self {
        case .message(let text): text
        case .reconnect: "Google access expired or was revoked. Connect Gmail again to save this draft."
        }
    }
}

enum GmailProtocol {
    static let scope = "https://www.googleapis.com/auth/gmail.compose"
    static let callbackPath = "/oauth2/callback"

    struct Token: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
        let scope: String?
    }

    struct Profile: Decodable {
        let email: String
        let email_verified: Bool
    }

    struct DraftReceipt: Decodable { let id: String }

    struct APIError: Decodable { let error: String }

    static func authorization(client: GmailDesktopClient, redirect: URL, state: String, challenge: String) -> URL? {
        var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        url.queryItems = [
            .init(name: "client_id", value: client.clientID), .init(name: "redirect_uri", value: redirect.absoluteString),
            .init(name: "response_type", value: "code"), .init(name: "scope", value: "openid email \(scope)"),
            .init(name: "access_type", value: "offline"), .init(name: "prompt", value: "consent select_account"),
            .init(name: "state", value: state), .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256")
        ]
        return url.url
    }

    static func callback(_ header: String, state: String) -> Result<String, Error>? {
        guard let requestLine = header.components(separatedBy: "\r\n").first else { return nil }
        let pieces = requestLine.split(separator: " ")
        guard pieces.count == 3, pieces[0] == "GET", pieces[2].hasPrefix("HTTP/1."), pieces[1].hasPrefix("/"),
              let url = URLComponents(string: String(pieces[1])), url.path == callbackPath, url.host == nil else { return nil }
        let items = url.queryItems ?? []
        let states = items.filter { $0.name == "state" }
        guard states.count == 1, states.first?.value == state else { return nil }
        if items.contains(where: { $0.name == "error" }) {
            return .failure(GmailFailure.message("Google sign-in didn’t grant access to Gmail drafts."))
        }
        let codes = items.filter { $0.name == "code" }
        guard codes.count == 1, let code = codes.first?.value, !code.isEmpty else { return nil }
        return .success(code)
    }

    static func tokenRequest(_ client: GmailDesktopClient, fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let parameters = fields.merging(["client_id": client.clientID, "client_secret": client.clientSecret]) { current, _ in current }
        let alphabet = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        request.httpBody = Data(parameters.sorted { $0.key < $1.key }.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: alphabet) ?? "")"
        }.joined(separator: "&").utf8)
        return request
    }

    static func profileRequest(token: String) -> URLRequest {
        authorized("https://openidconnect.googleapis.com/v1/userinfo", token: token)
    }

    static func draftRequest(raw: String, token: String) throws -> URLRequest {
        var request = authorized("https://gmail.googleapis.com/gmail/v1/users/me/drafts", token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["message": ["raw": raw]])
        return request
    }

    private static func authorized(_ endpoint: String, token: String) -> URLRequest {
        var request = URLRequest(url: URL(string: endpoint)!, timeoutInterval: 30)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func draftsURL(email: String) -> URL? {
        var url = URLComponents(string: "https://mail.google.com/mail/")!
        url.queryItems = [.init(name: "authuser", value: email)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        url.fragment = "drafts"
        return url.url
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func mime(sender: String, recipient: String, subject: String, body: String) throws -> String {
        guard validEmail(sender), !recipient.contains(where: \.isNewline) else {
            throw GmailFailure.message("Check the sender and recipient addresses.")
        }
        let trimmed = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        let addresses = trimmed.isEmpty ? [] : trimmed.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard addresses.count <= 25, addresses.allSatisfy(validEmail) else {
            throw GmailFailure.message("Enter email addresses separated by commas, or leave To blank.")
        }
        let cleanSubject = subject.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard cleanSubject.utf8.count <= 512 && body.utf8.count <= 500_000 else {
            throw GmailFailure.message("Shorten the subject or message before saving this draft.")
        }
        var headers = ["From: \(sender)"]
        if let first = addresses.first {
            headers.append("To: \(first)" + addresses.dropFirst().map { ",\r\n \($0)" }.joined())
        }
        headers.append(contentsOf: ["Subject: \(encodedSubject(cleanSubject))", "MIME-Version: 1.0",
                                    "Content-Type: text/plain; charset=UTF-8", "Content-Transfer-Encoding: base64"])
        let normalizedBody = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: "\r\n")
        let payload = Data(normalizedBody.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        return base64URL(Data((headers.joined(separator: "\r\n") + "\r\n\r\n" + payload).utf8))
    }

    private static func encodedSubject(_ subject: String) -> String {
        var chunks: [Data] = []
        var current = Data()
        for scalar in subject.unicodeScalars {
            let bytes = Data(String(scalar).utf8)
            if current.count + bytes.count > 42 { chunks.append(current); current = Data() }
            current.append(bytes)
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks.map { "=?UTF-8?B?\($0.base64EncodedString())?=" }.joined(separator: "\r\n ")
    }

    private static func validEmail(_ value: String) -> Bool {
        guard value.utf8.count <= 254 else { return false }
        let pattern = #"\A[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+)*@[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)+\z"#
        return value.range(of: pattern, options: .regularExpression) != nil
    }
}
