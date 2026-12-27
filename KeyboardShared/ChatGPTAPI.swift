import Foundation

/// Requests to ChatGPT's own server on the Codex sign-in.
enum ChatGPTAPI {
    /// Fixed, or a sign-in could be sent anywhere.
    static let base = URL(string: SpeechEndpoint.chatGPTBaseURL)!

    static func request(_ path: String, _ login: ChatGPTTokens, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: timeout)
        request.setValue("Bearer " + login.access, forHTTPHeaderField: "Authorization")
        if let account = login.account { request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-ID") }
        request.setValue("stick", forHTTPHeaderField: "originator")
        request.setValue("Stick", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Runs `send`, and once more with renewed tokens when they were refused.
    static func signedIn(_ send: (ChatGPTTokens) async throws -> (Data, Int)) async throws -> (Data, Int) {
        let login = try await ChatGPTLogin.shared.tokens()
        let first = try await send(login)
        guard first.1 == 401 else { return first }
        let second = try await send(ChatGPTLogin.shared.renewed(after: login))
        if second.1 == 401 { throw ChatGPTLogin.Failure.expired }
        return second
    }

    static func get(_ path: String, query: [String: String] = [:], timeout: TimeInterval = 10) async throws -> (Data, Int) {
        try await signedIn { login in
            var request = request(path, login, timeout: timeout)
            if !query.isEmpty { request.url?.append(queryItems: query.map { URLQueryItem(name: $0, value: $1) }) }
            return try await data(for: request)
        }
    }

    static func post(_ path: String, json: Data, timeout: TimeInterval) async throws -> (Data, Int) {
        try await signedIn { login in
            var request = request(path, login, timeout: timeout)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.httpBody = json
            return try await data(for: request)
        }
    }

    private static func data(for request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await ChatGPTLogin.session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
