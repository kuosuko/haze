import Foundation

/// One place speech can go: any server that speaks OpenAI's
/// `/audio/transcriptions` (Groq, OpenAI, a server of your own). The user
/// lists them in the order to try. The key stays in the shared keychain.
struct SpeechEndpoint: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    /// Shown in settings, the keyboard and errors; the host when empty.
    var name: String
    /// The address up to and including `/v1`.
    var baseURL: String
    var model: String
    var isEnabled = true
    /// Endpoints made from a provider share its key, so a key changed in one
    /// place changes in both.
    var keychainAccount: String

    init(name: String, baseURL: String, model: String, keychainAccount: String? = nil) {
        self.name = name
        self.baseURL = baseURL
        self.model = model
        self.keychainAccount = keychainAccount ?? "endpoint.\(id.uuidString)"
    }

    var url: URL? {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" || url.scheme == "http", url.host() != nil else { return nil }
        return url
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? (url?.host() ?? baseURL) : trimmed
    }

    /// Empty for ChatGPT: its sign-in is not a key and goes to ChatGPT only.
    var apiKey: String { keychainAccount == ChatGPTLogin.keychainAccount ? "" : Keychain.read(keychainAccount) ?? "" }

    /// The shape `Transcriber` takes. A missing key is the server's to refuse.
    var provider: SpeechProvider? {
        url.map {
            SpeechProvider(kind: .custom, baseURL: $0, name: displayName, keyPrompt: "",
                           defaultSpeech: model, defaultChat: "", preferredSpeech: [], preferredChat: [])
        }
    }

    /// Can be tried: switched on, with an address that parses.
    var isUsable: Bool { isEnabled && url != nil }
}

extension SharedInbox.State {
    /// The endpoints that can be tried, in the user's order.
    var usableEndpoints: [SpeechEndpoint] { (endpoints ?? []).filter(\.isUsable) }

    /// The endpoint the user picked for now, if it can still be tried.
    var pinnedEndpoint: SpeechEndpoint? {
        pinnedEndpointID.flatMap { id in usableEndpoints.first { $0.id == id } }
    }

    /// What a recording tries, in order: the picked endpoint alone, or every
    /// usable one.
    var speechRoute: [SpeechEndpoint] { pinnedEndpoint.map { [$0] } ?? usableEndpoints }

    /// The endpoint after `id` in the list, wrapping around; nil when there is
    /// no other one to try.
    func endpoint(after id: SpeechEndpoint.ID) -> SpeechEndpoint? {
        let usable = usableEndpoints
        guard usable.count > 1 else { return nil }
        guard let index = usable.firstIndex(where: { $0.id == id }) else { return usable.first }
        return usable[(index + 1) % usable.count]
    }
}

/// Speech to text through the user's endpoints: each in turn until one answers.
enum SpeechRoute {
    struct Answer: Sendable {
        let text: String
        /// The one that answered, with the model it used: different from the
        /// saved one when the saved model was gone and another was picked.
        let endpoint: SpeechEndpoint
    }

    struct NoEndpoint: LocalizedError {
        var errorDescription: String? { String(localized: "還沒有可用的轉寫端點，到 Haze App 的設定加一個") }
    }

    /// Every endpoint failed. Names each one when there was more than one.
    struct AllFailed: LocalizedError {
        let failures: [String]
        var errorDescription: String? { failures.joined(separator: "\n") }
    }

    /// Endpoints with another waiting behind them give up after this many
    /// seconds without progress.
    static let fallbackTimeout: TimeInterval = 5

    static func transcribe(_ audio: Data, filename: String, through endpoints: [SpeechEndpoint],
                           language: String?, traditionalChinese: Bool,
                           trace: NetworkTrace? = nil) async throws -> Answer {
        let usable = endpoints.filter(\.isUsable)
        guard !usable.isEmpty else { throw NoEndpoint() }
        var failures: [String] = []
        for (index, endpoint) in usable.enumerated() {
            let isLast = index == usable.count - 1
            trace?.note("→ \(endpoint.displayName)")
            do {
                return try await transcribe(audio, filename: filename, with: endpoint, apiKey: endpoint.apiKey, language: language,
                                            traditionalChinese: traditionalChinese,
                                            timeout: isLast ? 15 : fallbackTimeout, retriesOnce: isLast, trace: trace)
            } catch Transcriber.Failure.emptyResult {
                // Silence is an answer, not a failure: another endpoint would hear the same.
                throw Transcriber.Failure.emptyResult
            } catch {
                try Task.checkCancellation()
                let message = error.localizedDescription
                failures.append(usable.count > 1 ? "\(endpoint.displayName)：\(message)" : message)
            }
        }
        throw AllFailed(failures: failures)
    }

    /// One endpoint. When it says the model is gone, asks which it offers now
    /// and tries once more with one of those.
    static func transcribe(_ audio: Data, filename: String, with endpoint: SpeechEndpoint, apiKey key: String,
                                   language: String?, traditionalChinese: Bool,
                                   timeout: TimeInterval, retriesOnce: Bool,
                                   trace: NetworkTrace?) async throws -> Answer {
        if endpoint.isChatGPT {
            let text = try await ChatGPTSpeech.transcribe(audio, filename: filename, traditionalChinese: traditionalChinese,
                                                          timeout: timeout, retriesOnce: retriesOnce, trace: trace)
            return Answer(text: text, endpoint: endpoint)
        }
        guard let provider = endpoint.provider else { throw NoEndpoint() }
        var transcriber = Transcriber(provider: provider, apiKey: key, language: language, model: endpoint.model)
        transcriber.traditionalChinese = traditionalChinese
        transcriber.timeout = timeout
        transcriber.retriesOnce = retriesOnce
        do {
            let text = try await transcriber.transcribe(audio: audio, filename: filename, trace: trace)
            return Answer(text: text, endpoint: endpoint)
        } catch Transcriber.Failure.http(let name, let status, let message) where isMissingModel(status: status, message: message) {
            let offered = (try? await speechModels(at: provider.baseURL, apiKey: key)) ?? []
            guard let replacement = offered.first(where: { $0 != endpoint.model }) else {
                throw Transcriber.Failure.http(name, status, message)
            }
            transcriber.model = replacement
            var updated = endpoint
            updated.model = replacement
            let text = try await transcriber.transcribe(audio: audio, filename: filename, trace: trace)
            return Answer(text: text, endpoint: updated)
        }
    }

    /// The usual answer when a model has been retired or never existed.
    static func isMissingModel(status: Int, message: String) -> Bool {
        status == 404 || (status == 400 && message.localizedCaseInsensitiveContains("model"))
    }

    /// The speech-to-text models a server lists at `/models`, sorted.
    static func speechModels(at baseURL: URL, apiKey: String, timeout: TimeInterval = 10) async throws -> [String] {
        var request = URLRequest(url: baseURL.appending(path: "models"))
        request.timeoutInterval = timeout
        if !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ModelListFailed(status: status) }
        struct Response: Decodable {
            struct Model: Decodable { let id: String; let active: Bool? }
            let data: [Model]
        }
        return try JSONDecoder().decode(Response.self, from: data).data
            .filter { $0.active ?? true }
            .map(\.id)
            .filter { id in ["whisper", "transcribe"].contains { id.localizedCaseInsensitiveContains($0) } }
            .sorted()
    }

    struct ModelListFailed: LocalizedError {
        let status: Int
        var errorDescription: String? {
            status == 401 || status == 403 ? String(localized: "Key 無效或沒有權限")
                : String(localized: "伺服器回應 \(status)")
        }
    }

    /// Opens the connection to the first endpoint while the user is still
    /// talking, so the upload doesn't wait for a handshake.
    static func warmUp(_ endpoints: [SpeechEndpoint]) async {
        guard let first = endpoints.first(where: \.isUsable), let provider = first.provider else { return }
        if first.isChatGPT {
            _ = try? await ChatGPTLogin.shared.tokens()
            return
        }
        await Transcriber.warmUp(provider, apiKey: first.apiKey)
    }
}
