import Foundation
import Network

/// The address on this phone that OpenAI's page goes to when it is done. Only
/// the phone itself can reach it, it is open only while signing in, and an
/// answer counts only with the `state` this sign-in began with.
@MainActor
final class SignInDoor {
    enum Answer: Equatable, Sendable {
        case code(String)
        case refused(String)
    }

    /// What a visit is worth.
    enum Visit: Equatable {
        case answer(Answer)
        case notOurs
    }

    let address: String
    let answers: AsyncStream<Answer>

    private let port: UInt16
    private let state: String
    private let visits: AsyncStream<Answer>.Continuation
    private var listener: NWListener?
    private var guests: [NWConnection] = []

    private static let path = "/auth/callback"
    /// A visit is one short line and the browser's headers.
    private static let longest = 16 * 1024
    /// A browser brings one or two.
    private static let mostGuests = 8

    init(port: UInt16, state: String) {
        self.port = port
        self.state = state
        address = "http://localhost:\(port)\(Self.path)"
        (answers, visits) = AsyncStream.makeStream()
    }

    /// False when something else has the port.
    func open() async -> Bool {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: port), let listener = try? NWListener(using: parameters, on: port) else { return false }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                if let self { self.receive(connection) } else { connection.cancel() }
            }
        }
        let (states, change) = AsyncStream<NWListener.State>.makeStream()
        listener.stateUpdateHandler = { change.yield($0) }
        listener.start(queue: .main)
        for await state in states {
            switch state {
            case .ready: return true
            case .failed, .waiting, .cancelled:
                listener.cancel()
                return false
            default: continue
            }
        }
        // Called off before it was ready.
        listener.cancel()
        return false
    }

    /// Whether a visitor still gets in: iOS takes the port from an app that
    /// has been away, and doesn't always say so.
    func answersKnock() async -> Bool {
        guard listener != nil, let port = NWEndpoint.Port(rawValue: port) else { return false }
        let knock = NWConnection(host: "localhost", port: port, using: .tcp)
        defer { knock.cancel() }
        let (states, change) = AsyncStream<NWConnection.State>.makeStream()
        knock.stateUpdateHandler = { change.yield($0) }
        knock.start(queue: .main)
        let patience = Task {
            try? await Task.sleep(for: .seconds(1))
            change.finish()
        }
        defer { patience.cancel() }
        for await state in states {
            switch state {
            case .ready: return true
            case .failed, .waiting, .cancelled: return false
            default: continue
            }
        }
        return false
    }

    func close() {
        listener?.cancel()
        listener = nil
        guests.forEach { $0.cancel() }
        guests = []
    }

    /// Nobody is coming any more.
    func finish() { visits.finish() }

    private func receive(_ connection: NWConnection) {
        guests.append(connection)
        if guests.count > Self.mostGuests { guests.removeFirst().cancel() }
        connection.start(queue: .main)
        read(connection, so: Data())
    }

    private func read(_ connection: NWConnection, so far: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.longest) { data, _, isComplete, error in
            MainActor.assumeIsolated {
                let request = far + (data ?? Data())
                if let end = request.range(of: Data("\r\n\r\n".utf8)) {
                    self.answer(connection, request: String(decoding: request[..<end.lowerBound], as: UTF8.self))
                } else if isComplete || error != nil || request.count > Self.longest {
                    connection.cancel()
                } else {
                    self.read(connection, so: request)
                }
            }
        }
    }

    private func answer(_ connection: NWConnection, request: String) {
        let visit = Self.visit(request, state: state)
        connection.send(content: Self.reply(to: visit), completion: .contentProcessed { _ in connection.cancel() })
        if case .answer(let answer) = visit { visits.yield(answer) }
    }

    /// Reads the first line of a request, such as "GET /auth/callback?code=… HTTP/1.1".
    static func visit(_ request: String, state: String) -> Visit {
        let line = request.prefix { $0 != "\r\n" && $0 != "\n" }.split(separator: " ")
        guard line.count == 3, line[0] == "GET", let url = URLComponents(string: "http://localhost" + line[1].replacing("+", with: "%20")), url.path == path else { return .notOurs }
        func value(_ name: String) -> String? { url.queryItems?.first { $0.name == name }?.value }
        guard value("state") == state else { return .notOurs }
        if let error = value("error") { return .answer(.refused(value("error_description") ?? error)) }
        guard let code = value("code"), !code.isEmpty else { return .notOurs }
        return .answer(.code(code))
    }

    /// Seen for a moment, while Haze puts the page away.
    private static func reply(to visit: Visit) -> Data {
        let (status, words) = switch visit {
        case .answer(.code): ("200 OK", String(localized: "馬上帶你回去"))
        case .answer(.refused): ("200 OK", String(localized: "沒有登入成功"))
        case .notOurs: ("404 Not Found", "")
        }
        let body = """
            <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Haze</title>\
            <body style="margin:0;height:80vh;display:grid;place-items:center;background:#bed3ea;color:#14263d;\
            font:600 22px -apple-system">\(words)</body>
            """
        let head = ["HTTP/1.1 \(status)", "Content-Type: text/html; charset=utf-8", "Content-Length: \(body.utf8.count)",
                    "Cache-Control: no-store", "Referrer-Policy: no-referrer", "Connection: close"]
        return Data((head.joined(separator: "\r\n") + "\r\n\r\n" + body).utf8)
    }
}
