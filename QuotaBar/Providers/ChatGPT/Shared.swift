import Foundation

enum ConsumerSource: String, Codable, Sendable {
  case codex, status, enterprise, workspace
  static func preferred(_ product: String) -> Self? {
    ["ChatGPT": Self.codex, "Claude": .status, "Gemini": .workspace][product]
  }
  var product: String {
    switch self {
    case .codex: return "ChatGPT"
    case .status, .enterprise: return "Claude"
    case .workspace: return "Gemini"
    }
  }
  var title: String {
    switch self {
    case .codex: return "Shared plan via Codex"
    case .status: return "Shared plan via Claude Code"
    case .enterprise: return "Enterprise member activity"
    case .workspace: return "Google Workspace activity"
    }
  }
  var provenance: String {
    switch self {
    case .codex: return "Codex CLI"
    case .status: return "Claude Code status"
    case .enterprise: return "Claude Enterprise API"
    case .workspace: return "Workspace Reports API"
    }
  }
  var reader: any AIProvider {
    switch self {
    case .codex: return Codex()
    case .status: return Capture()
    case .enterprise: return ClaudeEnterprise()
    case .workspace: return GeminiWorkspace()
    }
  }
}
extension Account {
  var usesCodex: Bool { product == "Codex" || automatic && sourceMode == .codex }
  var organizationReport: Bool {
    automatic && (sourceMode == .workspace || sourceMode == .enterprise)
  }
  var minimumMinutes: Int {
    if ["Azure OpenAI", "Hugging Face", "AWS Bedrock", "Grok / xAI", "Mistral AI"].contains(product)
      || billingMember != nil
    {
      return 15
    }
    if ["Tavily", "Firecrawl", "ElevenLabs", "MiniMax"].contains(product)
      || product == "Vercel AI Gateway"
    {
      return 5
    }
    if costReport { return 60 }
    if organizationReport { return sourceMode == .workspace ? 15 : 60 }
    return usesCodex || product == "Antigravity" ? 5 : 1
  }
  func allowsShared(_ r: Reading) -> Bool {
    if product == "Claude" {
      return r.source == "Claude Code status" && ["Weekly", "5 hours"].contains(r.window)
        && r.metric == "Utilization %"
    }
    return product == "ChatGPT" && r.source == "Codex CLI" && r.metric.lowercased() == "codex %"
  }
}
