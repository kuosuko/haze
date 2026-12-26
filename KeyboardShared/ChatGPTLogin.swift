import Foundation

/// A ChatGPT sign-in made with Codex's own open-source flow
/// (github.com/openai/codex, codex-rs/login). OpenAI offers it for Codex, not
/// for other apps, so it can stop working any day.
struct ChatGPTTokens: Codable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    var access: String
    /// Good for one use: every renewal hands out the next one.
    var refresh: String
    var account: String?
    var email: String?
    var expires: Date

    /// Never shows the tokens, whatever prints or logs this.
    var description: String { "ChatGPTTokens" }
    var debugDescription: String { description }

    func isFresh(for time: TimeInterval) -> Bool { Date.now.addingTimeInterval(time) < expires }
}

extension ChatGPTTokens {
    /// What `auth.openai.com/oauth/token` answers. A renewal may leave out
    /// whatever has not changed.
    struct Response: Decodable {
        var id_token: String?
        var access_token: String?
        var refresh_token: String?
    }

    /// nil when the answer and `previous` together don't make a sign-in.
    init?(_ response: Response, previous: ChatGPTTokens? = nil) {
        guard let access = response.access_token ?? previous?.access,
              let refresh = response.refresh_token ?? previous?.refresh,
              let claims = Self.claims(access), let end = claims["exp"] as? Double else { return nil }
        let identity = response.id_token.flatMap(Self.claims)
        func account(_ claims: [String: Any]?) -> String? {
            (claims?["https://api.openai.com/auth"] as? [String: Any])?["chatgpt_account_id"] as? String
        }
        self.init(access: access, refresh: refresh,
                  account: account(identity) ?? account(claims) ?? previous?.account,
                  email: identity?["email"] as? String ?? previous?.email,
                  expires: Date(timeIntervalSince1970: end))
    }

    /// The middle part of a JWT. Read for its dates and names only; the server
    /// is the one that checks the signature.
    private static func claims(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var body = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        body += String(repeating: "=", count: (4 - body.count % 4) % 4)
        return Data(base64Encoded: body).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}

/// Keeps the sign-in in the keychain the app and the keyboard share, and
/// renews it before it runs out.
actor ChatGPTLogin {
    enum Failure: LocalizedError, Equatable {
        case signedOut
        case expired
        case http(Int)
        case unreadable

        var errorDescription: String? {
            switch self {
            case .signedOut: String(localized: "還沒登入 ChatGPT，請打開 App 登入")
            case .expired: String(localized: "ChatGPT 登入已失效，請打開 App 重新登入")
            case .http(let status): String(localized: "ChatGPT 登入伺服器回應 \(status)")
            case .unreadable: String(localized: "看不懂 ChatGPT 登入伺服器的回應")
            }
        }
    }

    static let shared = ChatGPTLogin()
    static let keychainAccount = "chatgpt.login"

    static let issuer = URL(string: "https://auth.openai.com")!
    /// Codex's public client id, from its source.
    static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"

    /// The app renews this long ahead, so that the keyboard, which iOS may end
    /// at any moment, hardly ever has to. Tokens last about ten days.
    static let early: TimeInterval = 5 * 24 * 3600
    private static let late: TimeInterval = 10 * 60

    /// Follows no redirect, which could carry the tokens elsewhere, and leaves
    /// nothing on disk.
    static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    /// Whoever comes while a renewal runs waits for the same answer.
    private var renewing: Task<ChatGPTTokens, Error>?

    static var saved: ChatGPTTokens? {
        Keychain.read(keychainAccount).flatMap { try? JSONDecoder().decode(ChatGPTTokens.self, from: Data($0.utf8)) }
    }

    @discardableResult
    static func save(_ tokens: ChatGPTTokens) -> Bool {
        guard let data = try? JSONEncoder().encode(tokens) else { return false }
        return Keychain.write(String(decoding: data, as: UTF8.self), for: keychainAccount)
    }

    /// Tokens good for a while, renewed first when they are about to run out.
    func tokens(ahead: TimeInterval = ChatGPTLogin.late) async throws -> ChatGPTTokens {
        guard let saved = Self.saved else { throw Failure.signedOut }
        if saved.isFresh(for: ahead) { return saved }
        do { return try await renew(saved) } catch {
            // Renewing early is only a head start: what is there still works.
            if saved.isFresh(for: Self.late) { return saved }
            throw error
        }
    }

    /// After the server turned `refused` down.
    func renewed(after refused: ChatGPTTokens) async throws -> ChatGPTTokens {
        guard let saved = Self.saved else { throw Failure.signedOut }
        return saved.access == refused.access ? try await renew(saved) : saved
    }

    /// Ends the sign-in at OpenAI, as far as it can be reached, and here.
    func signOut() async {
        guard let saved = Self.saved else { return }
        Keychain.write("", for: Self.keychainAccount)
        await Self.revoke(saved)
    }

    private static func revoke(_ tokens: ChatGPTTokens) async {
        _ = try? await post("oauth/revoke", json: [
            "token": tokens.refresh, "token_type_hint": "refresh_token", "client_id": clientID,
        ])
    }

    private func renew(_ old: ChatGPTTokens) async throws -> ChatGPTTokens {
        if let renewing { return try await renewing.value }
        // Its own task: a cancelled recording must not lose the next refresh token.
        let task = Task { try await Self.uninterrupted { try await Self.requestRenewal(of: old) } }
        renewing = task
        defer { renewing = nil }
        return try await task.value
    }

    /// Asks iOS not to suspend the keyboard halfway: a refresh token traded in
    /// with the new one not yet saved is a lost sign-in.
    private static func uninterrupted<T>(_ work: () async throws -> T) async rethrows -> T {
        let done = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "ChatGPT sign-in") { isExpired in
            if isExpired { done.signal() } else { done.wait() }
        }
        defer { done.signal() }
        return try await work()
    }

    private static func requestRenewal(of old: ChatGPTTokens) async throws -> ChatGPTTokens {
        let (data, status) = try await post("oauth/token", json: [
            "grant_type": "refresh_token", "client_id": clientID, "refresh_token": old.refresh,
        ])
        switch status {
        case 200:
            guard let response = try? JSONDecoder().decode(ChatGPTTokens.Response.self, from: data),
                  let new = ChatGPTTokens(response, previous: old) else { throw Failure.unreadable }
            // Signed out, or in to another account, while this was under way: leave that be.
            let now = saved
            guard now?.refresh == old.refresh else {
                await revoke(new)
                guard let now else { throw Failure.signedOut }
                return now
            }
            save(new)
            return new
        case 400, 401:
            // The app and the keyboard renewed at once and the other one won:
            // its tokens are in the keychain in a moment.
            for _ in 0..<5 {
                try await Task.sleep(for: .seconds(1))
                if let other = saved, other.access != old.access { return other }
            }
            throw Failure.expired
        default:
            throw Failure.http(status)
        }
    }

    /// Posts to OpenAI's sign-in server, the only place a refresh token goes.
    static func post(_ path: String, json: [String: String]) async throws -> (Data, Int) {
        try await post(path, type: "application/json", body: JSONEncoder().encode(json))
    }

    static func post(_ path: String, form: [String: String]) async throws -> (Data, Int) {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let body = form.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&")
        return try await post(path, type: "application/x-www-form-urlencoded", body: Data(body.utf8))
    }

    private static func post(_ path: String, type: String, body: Data) async throws -> (Data, Int) {
        var request = URLRequest(url: issuer.appending(path: path), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        request.setValue("Stick", forHTTPHeaderField: "User-Agent")
        request.httpBody = body
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
