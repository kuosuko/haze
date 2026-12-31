import Foundation

/// The one server of the user's own that Haze offers in settings. While it is
/// switched on it hears every recording, instead of ChatGPT or Apple.
extension SpeechEndpoint {
    /// What most servers call their model, or accept as a stand-in for it.
    static let usualModel = "whisper-1"
    static let customKeychainAccount = "endpoint.custom"

    static func custom(baseURL: String = "", model: String = "") -> SpeechEndpoint {
        SpeechEndpoint(name: "", baseURL: baseURL, model: model, keychainAccount: customKeychainAccount)
    }

    /// `usualModel` when the user named none.
    var namingItsModel: SpeechEndpoint {
        var copy = self
        if copy.model.isEmpty { copy.model = Self.usualModel }
        return copy
    }

    // MARK: Kept where the app and the keyboard both reach

    private static let key = "customEndpoint"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: SharedInbox.groupID) }

    /// The one set up, switched on or not.
    static var saved: SpeechEndpoint? {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(SpeechEndpoint.self, from: $0) }
    }

    /// The one to send recordings to, if any.
    static var inUse: SpeechEndpoint? { saved.flatMap { $0.isUsable ? $0.namingItsModel : nil } }

    /// nil forgets it, and its key with it.
    static func save(_ endpoint: SpeechEndpoint?) {
        guard let endpoint else {
            defaults?.removeObject(forKey: key)
            Keychain.write("", for: customKeychainAccount)
            return
        }
        guard let data = try? JSONEncoder().encode(endpoint) else { return }
        defaults?.set(data, forKey: key)
    }
}

/// An address as people type or paste it, made into the one up to and
/// including `/v1`.
enum EndpointAddress {
    enum Problem: LocalizedError {
        case unreadable
        /// The recording and the key would cross the internet for all to read.
        case unencrypted

        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "網址格式不正確")
            case .unencrypted: String(localized: "區域網路以外的網址須使用 https")
            }
        }
    }

    static func parse(_ typed: String) throws(Problem) -> URL {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        // "localhost:8080" would otherwise read as a scheme called localhost.
        let address = typed.contains("://") ? typed : "https://" + typed
        guard !typed.isEmpty, var parts = URLComponents(string: address), let host = parts.host, !host.isEmpty,
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme) else { throw .unreadable }
        // At home a server rarely has a certificate.
        parts.scheme = !typed.contains("://") && isLocal(host) ? "http" : scheme
        guard parts.scheme == "https" || isLocal(host) else { throw .unencrypted }
        // A name and password in the address would be kept, and shown, in the open.
        guard parts.user == nil, parts.password == nil else { throw .unreadable }
        parts.query = nil
        parts.fragment = nil
        var path = parts.path
        while path.hasSuffix("/") { path.removeLast() }
        // The whole address from a server's manual works too.
        let call = "/audio/transcriptions"
        if path.hasSuffix(call) { path.removeLast(call.count) }
        parts.path = path.isEmpty ? "/v1" : path
        guard let url = parts.url else { throw .unreadable }
        return url
    }

    /// Whether both lead to one server, whatever comes after it.
    static func isSameServer(_ one: String, _ other: String) -> Bool {
        guard let one = URLComponents(string: one), let other = URLComponents(string: other) else { return false }
        return one.scheme == other.scheme && one.host?.lowercased() == other.host?.lowercased() && one.port == other.port
    }

    /// On the same network, as iOS sees it: the only place it lets plain http go.
    static func isLocal(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: ["[", "]"])
        if host.contains(":") {
            return host == "::1" || ["fe8", "fe9", "fea", "feb", "fc", "fd"].contains { host.hasPrefix($0) }
        }
        let numbers = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard numbers.count == 4, let first = numbers[0], let second = numbers[1], numbers[2] != nil, numbers[3] != nil else {
            // One bare number is a whole address too, and not a local one.
            let isNumber = host.hasPrefix("0x") || host.allSatisfy(\.isNumber)
            return !host.contains(".") && !isNumber || host.hasSuffix(".local")
        }
        return switch (first, second) {
        case (127, _), (10, _), (192, 168), (169, 254), (172, 16...31): true
        default: false
        }
    }
}

extension SpeechRoute {
    /// A server of one's own may be a slow one.
    static let customTimeout: TimeInterval = 60

    /// The words as the endpoint wrote them: someone who picked their own
    /// model gets what it says, Simplified or Traditional.
    static func transcribe(_ audio: Data, filename: String, with custom: SpeechEndpoint, apiKey: String) async throws -> String {
        try await transcribe(audio, filename: filename, with: custom, apiKey: apiKey, language: nil, traditionalChinese: false,
                             timeout: customTimeout, retriesOnce: true, trace: nil).text
    }

    /// Sends a quiet second. Hearing nothing in it is the right answer.
    static func check(_ custom: SpeechEndpoint, apiKey: String) async throws {
        let quiet = WAV.encode([Int16](repeating: 0, count: 16_000), sampleRate: 16_000)
        do { _ = try await transcribe(quiet, filename: "speech.wav", with: custom, apiKey: apiKey) } catch Transcriber.Failure.emptyResult {}
    }
}
