import Foundation

/// A value type representing a specialized agent persona.
/// Each mode configures the Claude CLI session with a custom system prompt.
struct AgentMode: Equatable, Identifiable {
    let id: String
    let name: String
    let systemPrompt: String?
    let icon: String
    let description: String

    // MARK: - Registry

    /// All available agent modes. Add new modes here and drop a matching .md file
    /// in LilAgents/AgentPrompts/ — that's the entire integration surface.
    static let allModes: [AgentMode] = [
        .general,
        .designTranslator
    ]

    static let general = AgentMode(
        id: "general",
        name: "General",
        systemPrompt: nil,
        icon: "bubble.left.and.bubble.right",
        description: "Default Claude session"
    )

    static let designTranslator = AgentMode(
        id: "design-translator",
        name: "Design Translator",
        systemPrompt: loadPrompt(named: "design-translator"),
        icon: "paintpalette",
        description: "Design interview agent"
    )

    // MARK: - Persistence

    private static let defaultsKey = "selectedAgentModeId"

    /// The currently selected mode, persisted across launches.
    static var current: AgentMode {
        get {
            let savedId = UserDefaults.standard.string(forKey: defaultsKey) ?? "general"
            return allModes.first { $0.id == savedId } ?? .general
        }
        set {
            UserDefaults.standard.set(newValue.id, forKey: defaultsKey)
        }
    }

    // MARK: - Prompt Loading

    /// Loads a system prompt from the app bundle's AgentPrompts directory.
    /// Returns nil if the file doesn't exist (graceful fallback to general mode).
    private static func loadPrompt(named name: String) -> String? {
        guard let url = Bundle.main.url(
            forResource: name,
            withExtension: "md",
            subdirectory: "AgentPrompts"
        ) else {
            // Fallback: try without subdirectory (flat bundle)
            guard let flatUrl = Bundle.main.url(forResource: name, withExtension: "md") else {
                print("[AgentMode] Warning: prompt file '\(name).md' not found in bundle")
                return nil
            }
            return try? String(contentsOf: flatUrl, encoding: .utf8)
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
