import Foundation

struct Product: Identifiable, Sendable {
  let company: String, id: String, site: String
  init(_ company: String, _ id: String, _ site: String) {
    self.company = company
    self.id = id
    self.site = site
  }
  var automatic: Bool {
    [
      "ChatGPT", "Codex", "Claude", "Claude Code", "Gemini", "Gemini CLI", "Antigravity",
      "Ollama Local", "OpenRouter", "DeepSeek", "Kimi", "Vercel AI Gateway", "Together AI",
      "OpenAI API", "Anthropic API", "GitHub Copilot", "Cursor", "Grok / xAI", "Mistral AI",
      "Tavily", "Firecrawl", "ElevenLabs", "OpenAI compatible", "OpenCode", "AWS Bedrock",
      "MiniMax", "Hugging Face", "Azure OpenAI",
    ].contains(id)
  }
  static let catalog = [
    Product("OpenAI", "ChatGPT", "chatgpt.com"),
    Product("OpenAI", "Codex", "chatgpt.com/codex/settings/usage"),
    Product("Google", "Antigravity", "antigravity.google"),
    Product("Google", "Gemini CLI", "geminicli.com"),
    Product("Google", "Gemini", "gemini.google.com"),
    Product("Anthropic", "Claude", "claude.ai/settings/usage"),
    Product("Anthropic", "Claude Code", "claude.ai/settings/usage"),
    Product("Ollama", "Ollama Local", "ollama.com"),
    Product("Command Code", "Command Code", "commandcode.ai"),
    Product("Cursor", "Cursor", "cursor.com/dashboard"),
    Product("GitHub", "GitHub Copilot", "github.com/settings/billing"),
    Product("Windsurf", "Windsurf", "windsurf.com"),
    Product("OpenRouter", "OpenRouter", "openrouter.ai/activity"),
    Product("OpenAI", "OpenAI API", "platform.openai.com/usage"),
    Product("Anthropic", "Anthropic API", "platform.claude.com"),
    Product("Google", "Google AI Studio", "aistudio.google.com"),
    Product("Perplexity", "Perplexity", "perplexity.ai"),
    Product("xAI", "Grok / xAI", "console.x.ai"),
    Product("DeepSeek", "DeepSeek", "platform.deepseek.com"),
    Product("Mistral", "Mistral AI", "console.mistral.ai"),
    Product("Moonshot", "Kimi", "platform.moonshot.ai"),
    Product("Alibaba", "Qwen", "modelstudio.console.alibabacloud.com"),
    Product("Z.ai", "Z.ai / GLM", "z.ai"),
    Product("Tavily", "Tavily", "app.tavily.com"),
    Product("Firecrawl", "Firecrawl", "firecrawl.dev/app"),
    Product("ElevenLabs", "ElevenLabs", "elevenlabs.io/app/subscription"),
    Product("MiniMax", "MiniMax", "platform.minimax.io"),
    Product("Cline", "Cline", "app.cline.bot"),
    Product("Roo Code", "Roo Code", "roocode.com"),
    Product("OpenCode", "OpenCode", "opencode.ai"),
    Product("AWS", "Amazon Q Developer", "console.aws.amazon.com"),
    Product("AWS", "Kiro", "kiro.dev"),
    Product("JetBrains", "JetBrains AI", "account.jetbrains.com"),
    Product("Vercel", "Vercel AI Gateway", "vercel.com/dashboard"),
    Product("Together", "Together AI", "api.together.ai"),
    Product("Groq", "Groq", "console.groq.com"),
    Product("Hugging Face", "Hugging Face", "huggingface.co/settings/billing"),
    Product("Microsoft", "Azure OpenAI", "portal.azure.com"),
    Product("AWS", "AWS Bedrock", "console.aws.amazon.com"),
    Product("Google", "Google Vertex AI", "console.cloud.google.com"),
    Product("Ollama", "Ollama Cloud", "ollama.com/settings"),
    Product("Custom", "OpenAI compatible", "localhost"),
    Product("Custom", "Custom", "localhost"),
  ]
}
struct Account: Codable, Identifiable, Sendable, Equatable {
  var id = UUID(), product = "ChatGPT", name = "", email = "", identity = "", group = "",
    color = "Indigo", tier = "", endpoint = "", interval = 15
  var automatic = false, pinned = false, enabled = true, alerts = true
  var lowUSD: Decimal?, spendUSD: Decimal?
  var thresholds = "50,75,90,95,100", plan: UUID?
  var awsProfile: String?, awsRegion: String?, awsModel: String?
  var sharedAccount: UUID?
  var poolSource: UUID?, poolModel: String?
  var sourceMode: ConsumerSource?
  var hookFolder: String?, boundEmail: String?, boundOrganization: String?
  var keyRequired: Bool {
    organizationReport
      || (automatic
        && (billingMember != nil || costReport
          || [
            "Tavily", "Firecrawl", "ElevenLabs", "MiniMax", "Hugging Face", "Grok / xAI",
            "Mistral AI", "OpenRouter", "DeepSeek", "Kimi",
            "Vercel AI Gateway",
          ]
          .contains(product)))
  }
  var metadata: Product? { Product.catalog.first { $0.id == product } }
  var link: URL? {
    guard let site = metadata?.site, site != "localhost" else { return nil }
    return URL(string: "https://" + site)
  }
}
struct Plan: Codable, Identifiable, Sendable {
  var id = UUID(), name = "", currency = "USD", price: Decimal = 0, months = 1, renewal: Date?,
    trial: Date?, start = Date(), cancelled = false, payment = "", notes = ""
  var monthly: Decimal { cancelled || months < 1 ? 0 : price / Decimal(months) }
}
enum UsagePercent {
  static func label(_ value: Double, spoken: Bool = false) -> String {
    guard value.isFinite, (0...100).contains(value) else { return spoken ? "Unavailable" : "—" }
    if value > 0 && value < 1 { return spoken ? "Less than one percent" : "<1%" }
    if value > 99 && value < 100 { return spoken ? "More than 99 percent" : ">99%" }
    return String(Int(value.rounded())) + (spoken ? " percent" : "%")
  }
}

struct Reading: Codable, Identifiable, Sendable {
  var id = UUID()
  var account: UUID
  var time = Date(), source = "Manual", metric = "Messages", window = "Weekly", model = "",
    used: Decimal?, limit: Decimal?, balance: Decimal?, reset: Date?
  func isReplay(of head: Reading, screenshot: Bool) -> Bool {
    if id == head.id { return true }
    guard account == head.account, source == head.source, metric == head.metric,
      window == head.window, model == head.model
    else { return false }
    return time < head.time || (screenshot && time == head.time)
  }
  var reportDate: String?
  var reportedPlan: String?
  var unlimited: Bool?
  var remaining: Decimal? { balance ?? limit.flatMap { cap in used.map { max(0, cap - $0) } } }
  var percent: Double? {
    guard let limit, limit > 0, let remaining else { return nil }
    return max(0, min(100, NSDecimalNumber(decimal: remaining / limit * 100).doubleValue))
  }
  var series: String { [metric, window, model].filter { !$0.isEmpty }.joined(separator: " · ") }
  var accuracy: String {
    if source == "Manual" { return "User entered" }
    if source == Screenshot.source { return "Estimated" }
    if source == "Fictional" { return "Demo" }
    if source == "Codex CLI export" { return "Export" }
    return "Reported"
  }
  var provenance: String {
    ([source, accuracy] + (reportDate.map { [$0 + " UTC"] } ?? []) + [
      time.formatted(date: .abbreviated, time: .shortened)
    ]).joined(
      separator: " · ")
  }
  var summary: String {
    if source == "Mistral Admin API" { return used == 1 ? "Reached" : "Not reached" }
    if unlimited == true { return "Unlimited" }
    if limit == 100 && metric.hasSuffix("%"), let remaining {
      return remaining.formatted() + "% left"
    }
    if let remaining { return remaining.formatted() + " left" }
    if let used { return used.formatted() + " used" }
    return "Unavailable"
  }
}
struct Archive: Codable, Sendable {
  var accounts: [Account] = [], plans: [Plan] = [], history: [Reading] = []
  func validate() throws {
    for a in accounts where a.poolSource != nil { try a.validateSource(in: accounts) }
    let ids = Set(accounts.map(\.id))
    let plansSet = Set(plans.map(\.id))
    guard ids.count == accounts.count, plansSet.count == plans.count,
      Set(history.map(\.id)).count == history.count,
      accounts.allSatisfy({
        !$0.name.isEmpty && $0.metadata != nil && (!$0.automatic || $0.metadata?.automatic == true)
          && (0...1440).contains($0.interval) && ($0.plan.map(plansSet.contains) ?? true)
      }),
      plans.allSatisfy({ $0.price >= 0 && $0.months >= 0 }),
      history.allSatisfy({ ids.contains($0.account) })
    else { throw Failure("Invalid or duplicate records.") }
  }
}
struct Failure: LocalizedError, Sendable {
  let message: String
  var retry: Double?
  init(_ message: String, _ retry: Double? = nil) {
    self.message = message
    self.retry = retry
  }
  var errorDescription: String? { message }
}
extension Reading {
  var validPercent: Double? { (reset ?? .distantFuture) > .now ? percent : nil }
}
enum Editor: Identifiable {
  case account(Account)
  case reading(Reading)
  var id: UUID {
    switch self {
    case .account(let a): a.id
    case .reading(let r): r.id
    }
  }
}
extension Account {
  var isHook: Bool { product == "Claude Code" || product == "Gemini CLI" || sourceMode == .status }
  var consumer: Bool { ["ChatGPT", "Claude", "Gemini"].contains(product) }
  var shareProduct: String? {
    product == "ChatGPT" ? "Codex" : product == "Claude" ? "Claude Code" : nil
  }
  var linked: UUID? {
    if let poolSource { return poolSource }
    return automatic && sourceMode == nil && shareProduct != nil ? sharedAccount : nil
  }
  var screenshot: Bool { automatic && consumer && linked == nil && sourceMode == nil }
  var loopbackServer: Bool {
    if product == "OpenAI compatible" { return (try? LocalTokens.origin(endpoint)) != nil }
    guard product == "Ollama Local", let host = (try? Ollama.base(endpoint))?.host else {
      return false
    }
    return ["127.0.0.1", "localhost", "[::1]"].contains(host.lowercased())
  }
  var local: Bool {
    isHook || screenshot || product == "OpenCode" || loopbackServer
      || product == "OpenAI compatible"
  }
  func shares(_ reading: Reading) -> Bool {
    guard linked == reading.account else { return false }
    if poolSource != nil {
      return reading.limit != nil && (poolModel == nil || poolModel == reading.model)
    }
    return allowsShared(reading)
  }
  var signalSource: String {
    if let sourceMode { return sourceMode.provenance }
    switch product {
    case "Azure OpenAI": return "Azure Monitor"
    case "OpenCode": return "OpenCode CLI"
    case "AWS Bedrock": return "Bedrock CloudWatch"
    case "OpenAI compatible": return "Local metrics API"
    case "Codex": return "Codex CLI"
    case "Antigravity": return "Antigravity CLI"
    case "Claude Code": return "Claude Code status"
    case "Gemini CLI": return "Gemini CLI hook"
    default: return Screenshot.source
    }
  }
  func validateSource(in accounts: [Account]) throws {
    if let poolSource {
      guard !automatic, sharedAccount == nil, sourceMode == nil, poolSource != id,
        accounts.contains(where: { $0.id == poolSource && $0.linked == nil }),
        !accounts.contains(where: { $0.linked == id })
      else { throw Failure("Select an independent quota source. A pool member cannot own a pool.") }
      return
    }
    guard automatic else { return }
    guard sourceMode == nil || sourceMode?.product == product && sharedAccount == nil else {
      throw Failure("Choose a compatible data source.")
    }
    if product == "Azure OpenAI" { _ = try AzureMetrics.subscription(self) }
    if product == "Hugging Face" { _ = try HubCredits.namespace(self) }
    if product == "AWS Bedrock" { try BedrockUsage.validate(self) }
    if product == "OpenCode",
      accounts.contains(where: { $0.id != id && $0.product == product && $0.automatic })
    {
      throw Failure("The local OpenCode database is already monitored.")
    }
    if product == "Grok / xAI" {
      let team = try TeamCredits.team(self)
      guard
        !accounts.contains(where: {
          $0.id != id && $0.product == product && $0.automatic
            && UUID(uuidString: $0.identity) == team
        })
      else { throw Failure("This team is already monitored.") }
    }
    if product == "OpenAI compatible" {
      let url = try LocalTokens.origin(endpoint)
      guard
        !accounts.contains(where: {
          $0.id != id && $0.product == product && $0.automatic
            && (try? LocalTokens.origin($0.endpoint).port) == url.port
        })
      else { throw Failure("This local port is already monitored.") }
    }
    if product == "Vercel AI Gateway", !identity.isEmpty,
      identity.wholeMatch(of: /[A-Za-z0-9_-]+/) == nil
    {
      throw Failure("Enter a Vercel team ID or slug.")
    }
    if costReport && identity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      throw Failure("Enter the organization ID to keep each billing account separate.")
    }
    if sourceMode == .enterprise && identity.wholeMatch(of: /user_[A-Za-z0-9_-]+/) == nil {
      throw Failure("Enter the tagged Enterprise member ID (user_…).")
    }
    if sourceMode == .workspace && email.wholeMatch(of: /[a-zA-Z0-9._+-]+@[a-zA-Z0-9.-]+/) == nil {
      throw Failure("Enter the Workspace member email.")
    }
    let peers = accounts.filter { $0.id != id && $0.automatic }
    if isHook, let hookFolder {
      var directory: ObjCBool = false
      guard hookFolder.hasPrefix("/"),
        FileManager.default.fileExists(atPath: hookFolder, isDirectory: &directory),
        directory.boolValue
      else { throw Failure("Choose an existing CLI configuration folder.") }
      guard
        !peers.contains(where: {
          $0.isHook && $0.hookFolder != nil && $0.loginDirectory == loginDirectory
        })
      else {
        throw Failure("That configuration folder is already monitored. Choose a separate profile.")
      }
    }
    if let linked {
      guard peers.contains(where: { $0.id == linked && $0.product == shareProduct }),
        !peers.contains(where: { $0.linked == linked })
      else { throw Failure("Choose an unlinked automatic account with the same allowance.") }
    } else if screenshot {
      var folder: ObjCBool = false
      guard endpoint.hasPrefix("/"),
        FileManager.default.fileExists(atPath: endpoint, isDirectory: &folder), folder.boolValue
      else { throw Failure("Choose a dedicated screenshot folder.") }
      let path = URL(fileURLWithPath: endpoint).resolvingSymlinksInPath()
      guard
        !peers.contains(where: {
          $0.screenshot && URL(fileURLWithPath: $0.endpoint).resolvingSymlinksInPath() == path
        })
      else { throw Failure("Choose a separate folder for each account.") }
    } else if usesCodex {
      let path = try Codex.home(endpoint)
      guard !email.isEmpty else { throw Failure("Enter the expected Codex login email.") }
      guard
        !peers.contains(where: { $0.usesCodex && (try? Codex.home($0.endpoint)) == path })
      else {
        throw Failure(
          "This CLI home is already monitored. Link the existing allowance or use another home.")
      }
    } else if product == "Antigravity" {
      for other in peers where other.product == "Antigravity" {
        guard let mine = boundEmail, let theirs = other.boundEmail,
          mine.caseInsensitiveCompare(theirs) != .orderedSame
        else {
          throw Failure("Verify a different Antigravity login before adding another profile.")
        }
      }
    }
  }
}
