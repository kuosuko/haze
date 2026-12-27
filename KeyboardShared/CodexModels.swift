import Foundation

/// A model the ChatGPT plan can use, as OpenAI lists it for Codex.
struct CodexModel: Codable, Hashable, Identifiable, Sendable {
    let slug: String
    let name: String
    let about: String
    /// How hard it thinks at the least.
    let effort: String

    var id: String { slug }
}

/// OpenAI adds and retires models every few months. What is on offer is asked
/// for, so an old version of the app keeps working.
enum CodexModels {
    struct Unavailable: Error {}

    /// Before any list has come in, and when none can.
    private static let builtIn = ["gpt-6-luna", "gpt-5.6-luna"].map {
        CodexModel(slug: $0, name: $0, about: "", effort: "low")
    }

    // MARK: Kept where the app and the keyboard both reach

    private struct Saved: Codable { let models: [CodexModel]; let fetched: Date }
    private static let listKey = "codexModels"
    private static let choiceKey = "codexModel"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: SharedInbox.groupID) }
    private static var saved: Saved? {
        defaults?.data(forKey: listKey).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    }

    static var offered: [CodexModel] { saved?.models ?? [] }

    /// The one picked by hand; nil picks by itself, also once that one is gone.
    static var chosen: String? {
        get {
            guard let slug = defaults?.string(forKey: choiceKey) else { return nil }
            return offered.contains { $0.slug == slug } ? slug : nil
        }
        set { defaults?.set(newValue, forKey: choiceKey) }
    }

    /// Another account may be offered others.
    static func forget() { defaults?.removeObject(forKey: listKey) }

    // MARK: Which one

    /// The newest of the smallest: a sentence or two needs no more, and it
    /// takes the least from the plan. `models` come newest first.
    static func smallest(of models: [CodexModel]) -> CodexModel? {
        models.first { $0.slug.contains("luna") }
            // Should the family get another name.
            ?? models.first { model in ["affordable", "easier", "simpler"].contains { model.about.localizedCaseInsensitiveContains($0) } }
            ?? models.first
    }

    /// In the order to try.
    static var order: [CodexModel] {
        let models = offered
        let first = [models.first { $0.slug == chosen }, smallest(of: models)].compactMap { $0 }
        var seen: Set<String> = []
        return (first + builtIn).filter { seen.insert($0.slug).inserted }
    }

    // MARK: Asking

    static func refresh(ifOlderThan age: TimeInterval) async {
        if let saved, Date.now.timeIntervalSince(saved.fetched) < age { return }
        // The list there was still does.
        try? await refresh()
    }

    static func refresh() async throws {
        // Models that need a newer Codex are left out of the list. What they
        // need it for is not used here, so all of them are asked for first.
        for version in ["99.0.0", "0.179.0"] {
            let (data, status) = try await ChatGPTAPI.get("codex/models", query: ["client_version": version])
            let models = status == 200 ? parse(data) : []
            guard !models.isEmpty else { continue }
            defaults?.set(try JSONEncoder().encode(Saved(models: models, fetched: .now)), forKey: listKey)
            return
        }
        throw Unavailable()
    }

    /// Newest first, without the ones OpenAI keeps out of its own menu.
    static func parse(_ data: Data) -> [CodexModel] {
        struct Answer: Decodable { let models: [Entry] }
        struct Entry: Decodable {
            struct Level: Decodable { let effort: String }
            let slug: String
            let display_name: String?
            let description: String?
            let visibility: String?
            let priority: Int?
            let default_reasoning_level: String?
            let supported_reasoning_levels: [Level]?
        }
        let entries = (try? JSONDecoder().decode(Answer.self, from: data))?.models ?? []
        return entries
            .filter { $0.visibility ?? "list" == "list" }
            .sorted { $0.priority ?? .max < $1.priority ?? .max }
            .map { entry in
                let levels = entry.supported_reasoning_levels?.map(\.effort) ?? []
                let effort = levels.isEmpty || levels.contains("low") ? "low" : entry.default_reasoning_level ?? levels[0]
                return CodexModel(slug: entry.slug, name: entry.display_name ?? entry.slug, about: entry.description ?? "", effort: effort)
            }
    }
}
