import AppKit
import CryptoKit
import Security
import SwiftUI

@MainActor
final class GmailConnection: ObservableObject {
    private struct Account: Codable {
        let email: String
        var refreshToken: String
    }

    private struct Preferences: Codable {
        let client: GmailDesktopClient
        var account: Account?
    }

    private struct AccessToken {
        let value: String
        let expiresAt: Date
    }

    @Published private(set) var hasClient = false
    @Published private(set) var accountEmail: String?
    @Published private(set) var signingIn = false
    @Published private(set) var saving = false
    @Published var issue: String?

    private var preferences: Preferences?
    private var access: AccessToken?
    private var signInTask: Task<Void, Never>?
    private let session = URLSession(configuration: .ephemeral, delegate: GoogleRedirectGuard(), delegateQueue: nil)
    private let loopback = GmailLoopback()

    init() {
        do {
            let stored = try Self.load()
            if let url = Bundle.main.url(forResource: "GmailDesktopOAuth", withExtension: "json") {
                let client = try GmailDesktopClient.imported(from: Data(contentsOf: url))
                let account = stored?.client.clientID == client.clientID ? stored?.account : nil
                apply(Preferences(client: client, account: account))
            } else {
                apply(stored)
            }
        } catch { issue = error.localizedDescription }
    }

    func connect() {
        guard !signingIn, !saving, let client = preferences?.client, accountEmail == nil else { return }
        signingIn = true
        issue = nil
        signInTask = Task {
            defer { signingIn = false; signInTask = nil }
            do {
                let verifier = try Self.randomToken()
                let state = try Self.randomToken()
                let challenge = GmailProtocol.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
                let approval = try await loopback.authenticate(client: client, state: state, challenge: challenge)
                let token = try await exchange(client, fields: ["grant_type": "authorization_code", "code": approval.code,
                                                                 "redirect_uri": approval.redirect.absoluteString, "code_verifier": verifier])
                guard let refresh = token.refresh_token, !refresh.isEmpty,
                      token.scope?.split(separator: " ").contains(Substring(GmailProtocol.scope)) == true else {
                    throw GmailFailure.message("Approve Gmail access in Google’s consent screen to finish connecting.")
                }
                let (data, status) = try await send(GmailProtocol.profileRequest(token: token.access_token))
                guard status == 200, let profile = try? JSONDecoder().decode(GmailProtocol.Profile.self, from: data), profile.email_verified else {
                    throw GmailFailure.message("Google couldn’t verify the connected email address. Try connecting again.")
                }
                try Task.checkCancellation()
                try persist(Preferences(client: client, account: Account(email: profile.email, refreshToken: refresh)))
                cache(token)
                NSApp.activate(ignoringOtherApps: true)
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { issue = error.localizedDescription }
            }
        }
    }

    func cancelSignIn() { signInTask?.cancel() }

    func disconnect() {
        guard !signingIn, !saving, let client = preferences?.client else { return }
        do { try persist(Preferences(client: client, account: nil)); access = nil; issue = nil }
        catch { issue = error.localizedDescription }
    }

    func saveDraft(recipient: String, subject: String, body: String) async throws -> GmailProtocol.DraftReceipt {
        guard !saving, !signingIn, let email = accountEmail else {
            throw GmailFailure.message("Connect Gmail before saving a draft.")
        }
        saving = true
        defer { saving = false }
        let raw = try GmailProtocol.mime(sender: email, recipient: recipient, subject: subject, body: body)
        do {
            var token = try await currentToken()
            var response = try await sendDraft(raw, token: token)
            if response.1 == 401 {
                access = nil
                token = try await currentToken()
                response = try await sendDraft(raw, token: token)
            }
            switch response.1 {
            case 200...299:
                guard let receipt = try? JSONDecoder().decode(GmailProtocol.DraftReceipt.self, from: response.0), !receipt.id.isEmpty else {
                    throw GmailFailure.message("Gmail returned an incomplete confirmation. Check Drafts before trying again.")
                }
                return receipt
            case 401: throw GmailFailure.reconnect
            case 403: throw GmailFailure.message("Google blocked draft creation. Check that Gmail API is enabled and the connected account is allowed to use it.")
            case 429: throw GmailFailure.message("Gmail is rate-limiting draft creation. Try again in a moment.")
            case 500...599: throw GmailFailure.message("Gmail couldn’t confirm the save. Check Drafts before trying again.")
            default: throw GmailFailure.message("Gmail rejected the draft (HTTP \(response.1)). Check the message and try again.")
            }
        } catch GmailFailure.reconnect {
            access = nil
            if let client = preferences?.client { try persist(Preferences(client: client, account: nil)) }
            throw GmailFailure.reconnect
        }
    }

    private func currentToken() async throws -> String {
        if let access, access.expiresAt > Date.now { return access.value }
        guard var preferences, var account = preferences.account else { throw GmailFailure.reconnect }
        let token = try await exchange(preferences.client, fields: ["grant_type": "refresh_token", "refresh_token": account.refreshToken])
        if let refresh = token.refresh_token, !refresh.isEmpty, refresh != account.refreshToken {
            account.refreshToken = refresh
            preferences.account = account
            try persist(preferences)
        }
        cache(token)
        return token.access_token
    }

    private func cache(_ token: GmailProtocol.Token) {
        access = AccessToken(value: token.access_token, expiresAt: .now.addingTimeInterval(TimeInterval(max(0, token.expires_in - 60))))
    }

    private func exchange(_ client: GmailDesktopClient, fields: [String: String]) async throws -> GmailProtocol.Token {
        let (data, status) = try await send(GmailProtocol.tokenRequest(client, fields: fields))
        if status == 200, let token = try? JSONDecoder().decode(GmailProtocol.Token.self, from: data), !token.access_token.isEmpty { return token }
        let error = try? JSONDecoder().decode(GmailProtocol.APIError.self, from: data).error
        if error == "invalid_grant", fields["grant_type"] == "refresh_token" { throw GmailFailure.reconnect }
        if error == "invalid_client" { throw GmailFailure.message("Google rejected Peeklo’s OAuth client. This build’s Google configuration needs to be updated.") }
        throw GmailFailure.message("Google couldn’t complete sign-in (HTTP \(status)). Try connecting again.")
    }

    private func sendDraft(_ raw: String, token: String) async throws -> (Data, Int) {
        let request = try GmailProtocol.draftRequest(raw: raw, token: token)
        do { return try await send(request) }
        catch { throw GmailFailure.message("Gmail couldn’t confirm the save. Check Drafts before trying again.") }
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw GmailFailure.message("Google returned an unreadable response.") }
        return (data, status)
    }

    private func apply(_ preferences: Preferences?) {
        self.preferences = preferences
        hasClient = preferences != nil
        accountEmail = preferences?.account?.email
    }

    private static let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                              kSecAttrService as String: "app.peeklo.screenshots.gmail",
                                              kSecAttrAccount as String: "Google OAuth"]

    private static func load() throws -> Preferences? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else { throw PeekloError.keychain(status) }
        return try JSONDecoder().decode(Preferences.self, from: data)
    }

    private func persist(_ preferences: Preferences) throws {
        let attributes = [kSecValueData as String: try JSONEncoder().encode(preferences)]
        var status = SecItemUpdate(Self.item as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.item.merging(attributes) { _, data in data } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw PeekloError.keychain(status) }
        apply(preferences)
    }

    private static func randomToken() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw PeekloError.keychain(status) }
        return GmailProtocol.base64URL(Data(bytes))
    }
}

private final class GoogleRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
