import Foundation

/// ChatGPT's dictation, the endpoint Codex sends recordings to. It takes a
/// file and nothing else: no model, no language.
enum ChatGPTSpeech {
    static let name = "ChatGPT"

    static func transcribe(_ audio: Data, filename: String, traditionalChinese: Bool,
                           timeout: TimeInterval, retriesOnce: Bool, trace: NetworkTrace?) async throws -> String {
        let (data, status) = try await ChatGPTAPI.signedIn { login in
            let boundary = "stick-\(UUID().uuidString)"
            var request = ChatGPTAPI.request("transcribe", login, timeout: timeout)
            request.httpMethod = "POST"
            request.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
            return try await Transcriber.send(
                request, body: Transcriber.multipart(fields: [:], file: audio, filename: filename, boundary: boundary),
                attempts: retriesOnce ? 2 : 1, trace: trace, session: ChatGPTLogin.session)
        }
        guard status == 200 else {
            throw Transcriber.Failure.http(name, status, HTTPURLResponse.localizedString(forStatusCode: status))
        }
        return try Transcriber.text(from: data, traditionalChinese: traditionalChinese)
    }
}

extension SpeechEndpoint {
    static let chatGPTBaseURL = "https://chatgpt.com/backend-api"

    /// Goes through the ChatGPT sign-in instead of an API key.
    var isChatGPT: Bool { baseURL == Self.chatGPTBaseURL }

    static func chatGPT() -> SpeechEndpoint {
        SpeechEndpoint(name: ChatGPTSpeech.name, baseURL: chatGPTBaseURL, model: "",
                       keychainAccount: ChatGPTLogin.keychainAccount)
    }
}
