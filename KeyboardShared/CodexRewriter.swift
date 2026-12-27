import Foundation

/// Polish on the ChatGPT sign-in, with one of Codex's models.
struct CodexRewriter: TextRewriter {
    /// A late polish is worse than none.
    var timeout: TimeInterval = 8

    struct Unfinished: Error {}
    struct Refused: Error {
        let status: Int
        var mayBeTheModel: Bool { status == 400 || status == 404 }
    }

    func rewrite(system: String, user: String) async throws -> String {
        var tried: [CodexModel] = []
        do { return try await rewrite(system: system, user: user, tried: &tried) } catch let refused as Refused where refused.mayBeTheModel {
            // All of them retired since the list came in: see what there is now.
            try await CodexModels.refresh()
            return try await rewrite(system: system, user: user, tried: &tried)
        }
    }

    private func rewrite(system: String, user: String, tried: inout [CodexModel]) async throws -> String {
        var refused = Refused(status: 404)
        for model in CodexModels.order where !tried.contains(where: { $0.slug == model.slug }) {
            tried.append(model)
            let (data, status) = try await ChatGPTAPI.post("codex/responses", json: Self.body(model: model, system: system, user: user),
                                                           timeout: timeout)
            if status == 200 { return try Self.text(from: data) }
            refused = Refused(status: status)
            // Only an unknown model is worth asking the next one about.
            guard refused.mayBeTheModel else { break }
        }
        throw refused
    }

    private static func body(model: CodexModel, system: String, user: String) throws -> Data {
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
        return try JSONEncoder().encode(Body(model: model.slug, instructions: system,
                                             input: [.init(content: [.init(text: user)])], reasoning: .init(effort: model.effort)))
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
