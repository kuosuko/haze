import CryptoKit
import Foundation

/// Codex's usual sign-in: OpenAI's own page, which hands its answer to an
/// address on this very phone. The same steps as codex-rs/login/src/server.rs.
/// Unlike the code, it needs nothing switched on in ChatGPT first.
@MainActor
final class CodexBrowserLogin {
    enum Failure: LocalizedError, Equatable {
        case portTaken
        case refused(String)

        var errorDescription: String? {
            switch self {
            case .portTaken: String(localized: "這支手機暫時沒辦法接收登入結果，請改用代碼")
            case .refused(let reason): String(localized: "ChatGPT 沒有讓你登入：\(reason)")
            }
        }
    }

    /// Where to sign in.
    let page: URL
    /// The page has answered; what is left happens without it.
    private(set) var hasAnswer = false

    private let verifier: String
    private let door: SignInDoor
    private var isOver = false

    /// The two OpenAI sends the answer to.
    private static let ports: [UInt16] = [1455, 1457]
    private static let scope = "openid profile email offline_access"

    init() async throws {
        let state = Self.random(), verifier = Self.random()
        guard let door = await Self.open(state: state) else { throw Failure.portTaken }
        self.door = door
        self.verifier = verifier
        page = Self.page(state: state, verifier: verifier, redirect: door.address)
    }

    private static func open(state: String) async -> SignInDoor? {
        for port in ports {
            let door = SignInDoor(port: port, state: state)
            if await door.open() { return door }
        }
        return nil
    }

    /// Waits for the page's answer, then trades it for the sign-in and saves that.
    func finish() async throws {
        defer { door.close() }
        for await answer in door.answers {
            switch answer {
            case .refused(let reason): throw Failure.refused(reason)
            case .code(let code):
                hasAnswer = true
                return try await CodexDeviceLogin.trade(code, verifier: verifier, redirect: door.address)
            }
        }
        throw isOver ? CancellationError() : Failure.portTaken
    }

    /// iOS may have shut the door while the app was away, say to look up a password.
    func reopen() async {
        // One that still opens may have the answer waiting outside.
        guard !isOver, !hasAnswer, await !door.answersKnock(), !isOver, !hasAnswer else { return }
        door.close()
        let isOpen = await door.open()
        // Without the door the page can't say that it is done.
        if isOver || !isOpen {
            door.close()
            door.finish()
        }
    }

    func close() {
        isOver = true
        door.close()
        door.finish()
    }

    static func page(state: String, verifier: String, redirect: String) -> URL {
        var page = URLComponents(url: ChatGPTLogin.issuer.appending(path: "oauth/authorize"), resolvingAgainstBaseURL: false)!
        page.queryItems = [
            "response_type": "code",
            "client_id": ChatGPTLogin.clientID,
            "redirect_uri": redirect,
            "scope": scope,
            "code_challenge": base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))),
            "code_challenge_method": "S256",
            "id_token_add_organizations": "true",
            "codex_cli_simplified_flow": "true",
            "state": state,
            "originator": "stick",
        ].map(URLQueryItem.init)
        return page.url!
    }

    /// 32 bytes nobody can guess.
    private static func random() -> String {
        base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
