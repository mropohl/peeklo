import AppKit
import Network

@MainActor
final class GmailLoopback {
    struct Approval {
        let code: String
        let redirect: URL
    }

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var pending: CheckedContinuation<Approval, Error>?
    private var timeout: Task<Void, Never>?

    func authenticate(client: GmailDesktopClient, state: String, challenge: String) async throws -> Approval {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                if Task.isCancelled { cancel(); return }
                listener.stateUpdateHandler = { [weak self, weak listener] status in
                    Task { @MainActor in
                        guard let self, let listener, self.listener === listener else { return }
                        switch status {
                        case .ready:
                            guard let port = listener.port,
                                  let redirect = URL(string: "http://127.0.0.1:\(port.rawValue)\(GmailProtocol.callbackPath)"),
                                  let authorization = GmailProtocol.authorization(client: client, redirect: redirect, state: state, challenge: challenge),
                                  NSWorkspace.shared.open(authorization) else {
                                self.finish(.failure(GmailFailure.message("Peeklo couldn’t open Google sign-in in your browser.")))
                                return
                            }
                        case .failed:
                            self.finish(.failure(GmailFailure.message("Peeklo couldn’t start its local Google sign-in callback.")))
                        default: break
                        }
                    }
                }
                listener.newConnectionHandler = { [weak self, weak listener] connection in
                    Task { @MainActor in
                        guard let self, let listener, self.listener === listener, self.connections.count < 8 else {
                            connection.cancel()
                            return
                        }
                        self.connections[ObjectIdentifier(connection)] = connection
                        connection.start(queue: .main)
                        self.read(connection, buffered: Data(), state: state)
                    }
                }
                timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(180)) } catch { return }
                    self?.finish(.failure(GmailFailure.message("Google sign-in timed out. Select Connect Gmail to try again.")))
                }
                listener.start(queue: .main)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel() }
        }
    }

    func cancel() { finish(.failure(CancellationError())) }

    private func read(_ connection: NWConnection, buffered: Data, state: String) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { [weak self] data, _, done, failure in
            Task { @MainActor in
                guard let self, self.connections[ObjectIdentifier(connection)] != nil else { return }
                var request = buffered
                if let data { request.append(data) }
                if request.count > 8_192 || failure != nil {
                    self.reply(connection, status: "400 Bad Request", message: "Return to Peeklo and try again.")
                } else if request.range(of: Data("\r\n\r\n".utf8)) != nil {
                    self.callback(connection, request: request, state: state)
                } else if done {
                    self.connections.removeValue(forKey: ObjectIdentifier(connection))
                    connection.cancel()
                } else {
                    self.read(connection, buffered: request, state: state)
                }
            }
        }
    }

    private func callback(_ connection: NWConnection, request: Data, state: String) {
        guard let text = String(data: request, encoding: .utf8), let result = GmailProtocol.callback(text, state: state),
              let port = listener?.port, let redirect = URL(string: "http://127.0.0.1:\(port.rawValue)\(GmailProtocol.callbackPath)") else {
            reply(connection, status: "400 Bad Request", message: "This request did not match the current Peeklo sign-in.")
            return
        }
        switch result {
        case .success(let code):
            reply(connection, status: "200 OK", message: "Google sign-in received. Return to Peeklo to finish connecting Gmail.")
            finish(.success(Approval(code: code, redirect: redirect)))
        case .failure(let error):
            reply(connection, status: "200 OK", message: "Gmail access wasn’t granted. You can close this tab and return to Peeklo.")
            finish(.failure(error))
        }
    }

    private func reply(_ connection: NWConnection, status: String, message: String) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\nContent-Length: \(message.utf8.count)\r\n\r\n\(message)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    private func finish(_ result: Result<Approval, Error>) {
        guard let pending else { return }
        self.pending = nil
        timeout?.cancel()
        timeout = nil
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        pending.resume(with: result)
    }
}
