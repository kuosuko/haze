import Foundation

/// Codex's sign-in for machines without a browser of their own: ask for a
/// short code, let the user type it on OpenAI's page, and collect the tokens
/// once they have. The same steps as codex-rs/login/src/device_code_auth.rs.
enum CodexDeviceLogin {
    struct Code: Equatable, Sendable {
        let userCode: String
        let page = ChatGPTLogin.issuer.appending(path: "codex/device")
        fileprivate let id: String
        fileprivate let interval: Duration
        fileprivate let ends = Date.now.addingTimeInterval(15 * 60)

        #if DEBUG
        /// Opens nothing: for looking at the page.
        static let sample = Code(userCode: "HAZE-12345", id: "", interval: .seconds(5))

        /// A new one every time, as the real ones are. OpenAI doesn't know it.
        static func madeUp() -> Code {
            Code(userCode: "HAZE-\(Int.random(in: 10_000...99_999))", id: "", interval: .seconds(5))
        }
        #endif
    }

    enum Failure: LocalizedError, Equatable {
        case timedOut
        case http(Int)
        case unreadable
        case notSaved

        var errorDescription: String? {
            switch self {
            case .timedOut: String(localized: "代碼已過期，請重新取得")
            case .http(let status): String(localized: "ChatGPT 登入伺服器回應 \(status)")
            case .unreadable: String(localized: "看不懂 ChatGPT 登入伺服器的回應")
            case .notSaved: String(localized: "登入成功，但無法存進鑰匙圈")
            }
        }
    }

    static func requestCode() async throws -> Code {
        let (data, status) = try await ChatGPTLogin.post("api/accounts/deviceauth/usercode", json: ["client_id": ChatGPTLogin.clientID])
        guard status == 200 else { throw Failure.http(status) }
        guard let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = fields["device_auth_id"] as? String,
              let userCode = (fields["user_code"] ?? fields["usercode"]) as? String else { throw Failure.unreadable }
        // Sent as text; Codex waits as long as it says between questions.
        let seconds = (fields["interval"] as? String).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            ?? fields["interval"] as? Int ?? 5
        return Code(userCode: userCode, id: id, interval: .seconds(max(seconds, 1)))
    }

    /// Waits until the user has typed the code, then saves the sign-in.
    static func finish(_ code: Code) async throws {
        let grant = try await waitForGrant(code)
        try await trade(grant.authorization_code, verifier: grant.code_verifier,
                        redirect: ChatGPTLogin.issuer.appending(path: "deviceauth/callback").absoluteString)
    }

    /// The code OpenAI's page gave, for the sign-in itself, which is saved.
    static func trade(_ code: String, verifier: String, redirect: String) async throws {
        let (data, status) = try await ChatGPTLogin.post("oauth/token", form: [
            "grant_type": "authorization_code",
            "client_id": ChatGPTLogin.clientID,
            "code": code,
            "redirect_uri": redirect,
            "code_verifier": verifier,
        ])
        guard status == 200 else { throw Failure.http(status) }
        guard let response = try? JSONDecoder().decode(ChatGPTTokens.Response.self, from: data),
              let tokens = ChatGPTTokens(response) else { throw Failure.unreadable }
        guard ChatGPTLogin.save(tokens) else { throw Failure.notSaved }
    }

    private struct Grant: Decodable {
        let authorization_code: String
        let code_verifier: String
    }

    private static func waitForGrant(_ code: Code) async throws -> Grant {
        while Date.now < code.ends {
            do {
                let (data, status) = try await ChatGPTLogin.post("api/accounts/deviceauth/token", json: [
                    "device_auth_id": code.id, "user_code": code.userCode,
                ])
                switch status {
                case 200:
                    guard let grant = try? JSONDecoder().decode(Grant.self, from: data) else { throw Failure.unreadable }
                    return grant
                case 403, 404, 429, 500...: break   // Not typed yet, or busy.
                default: throw Failure.http(status)
                }
            } catch is URLError {
                // The app was in the background or the network dropped: ask again.
                try Task.checkCancellation()
            }
            try await Task.sleep(for: code.interval)
        }
        throw Failure.timedOut
    }
}
