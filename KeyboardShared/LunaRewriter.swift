import Foundation

/// Polish on the ChatGPT sign-in, with Codex's smallest model: the one every
/// plan, the free one too, lists.
struct LunaRewriter: TextRewriter {
    /// Tried in order, for when OpenAI retires the first.
    static let models = ["gpt-6-luna", "gpt-5.6-luna"]
    /// A late polish is worse than none.
    var timeout: TimeInterval = 8

    struct Unfinished: Error {}
    struct Refused: Error { let status: Int }

    func rewrite(system: String, user: String) async throws -> String {
        var status = 0
        for model in Self.models {
            let (data, code) = try await ChatGPTAPI.post("codex/responses", json: Self.body(model: model, system: system, user: user),
                                                         timeout: timeout)
            if code == 200 { return try Self.text(from: data) }
            status = code
            // Only an unknown model is worth asking the next one about.
            guard code == 400 || code == 404 else { break }
        }
        throw Refused(status: status)
    }

    private static func body(model: String, system: String, user: String) throws -> Data {
        struct Body: Encodable {
            struct Reasoning: Encodable { let effort: String }
            struct Input: Encodable {
                struct Content: Encodable { var type = "input_text"; let text: String }
                var type = "message"
                var role = "user"
                let content: [Content]
            }
            let model: String
            let instructions: String
            let input: [Input]
            let reasoning: Reasoning
            var store = false
            var stream = true
        }
        return try JSONEncoder().encode(Body(model: model, instructions: system,
                                             input: [.init(content: [.init(text: user)])], reasoning: .init(effort: "low")))
    }

    /// The words in a stream of events. One that never says it completed was
    /// cut off, and half a sentence is worse than the transcript.
    static func text(from stream: Data) throws -> String {
        struct Event: Decodable { let type: String; let delta: String? }
        var text = "", completed = false
        for line in String(decoding: stream, as: UTF8.self).split(whereSeparator: \.isNewline) where line.hasPrefix("data:") {
            // A delta of another kind (an object) is not one of ours.
            guard let event = try? JSONDecoder().decode(Event.self, from: Data(line.dropFirst(5).utf8)) else {
                if line.contains("\"type\":\"response.completed\"") { completed = true }
                continue
            }
            if event.type == "response.output_text.delta" { text += event.delta ?? "" }
            if event.type == "response.completed" { completed = true }
        }
        guard completed, !text.isEmpty else { throw Unfinished() }
        return text
    }
}
