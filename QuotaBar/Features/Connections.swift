import SwiftUI

struct SetupProgress: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    Group {
      if reduceMotion { Image(systemName: "hourglass") } else { ProgressView().controlSize(.small) }
    }.accessibilityHidden(true)
  }
}

struct ReconnectStatus: View {
  let s: Store
  var target: String {
    guard let profile = s.data.accounts.first(where: { $0.id == s.setup.reconnecting }) else {
      return "Account"
    }
    let name = profile.boundEmail ?? profile.name
    return name == profile.product ? name : profile.product + " · " + name
  }
  var actionTitle: String { s.setup.waiting == nil ? "Dismiss" : "Cancel" }
  var action: some View {
    Button(actionTitle) { s.setup.stopWaiting() }
      .accessibilityLabel(
        (s.setup.waiting == nil ? "Dismiss sign-in message for " : "Cancel sign-in for ") + target
      )
      .accessibilityIdentifier("reconnectAction")
  }
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      if s.setup.waiting != nil { SetupProgress() }
      VStack(alignment: .leading, spacing: 3) {
        Text(target).font(.headline).lineLimit(1).truncationMode(.middle).help(target)
        Text(s.setup.note).font(.callout).fixedSize(horizontal: false, vertical: true)
      }.accessibilityElement(children: .combine).accessibilityIdentifier("reconnectStatus")
      Spacer(minLength: 0)
      action
    }
  }
}

extension Product {
  var connection: String {
    switch id {
    case "Tavily": return "Key, plan and pay-as-you-go credits"
    case "Firecrawl": return "Team credit balance and billing period"
    case "ElevenLabs": return "Subscription characters, tier and reset"
    case "Hugging Face": return "Hub credits · personal or organization"
    case "MiniMax": return "5-hour and weekly limits · M Plan or Token Plan"
    case "Azure OpenAI": return "Azure Monitor · resource tokens and requests"
    case "AWS Bedrock": return "CloudWatch tokens and invocations · AWS CLI"
    case "OpenCode": return "Local CLI · daily tokens, prompts and costs"
    case "Grok / xAI": return "Team prepaid credits · management key"
    case "Mistral AI": return "Organization monthly completion limit status"
    case "OpenAI compatible": return "Local llama.cpp or vLLM token counters"
    case "GitHub Copilot": return "Personal AI credits · GitHub token"
    case "Cursor": return "Member on-demand spend · team key"
    case "Vercel AI Gateway": return "Team credit balance and consumption"
    case "Together AI": return "Organization billing · hourly usage"
    case "OpenAI API", "Anthropic API": return "Organization costs · admin key"
    case "ChatGPT": return "Shared limits reported by Codex"
    case "Claude": return "Shared limits via Claude Code or Enterprise reports"
    case "Gemini": return "CLI response tokens or Workspace activity"
    case "Claude Code": return "Session limits and context tokens"
    case "Gemini CLI": return "AfterModel hook · response tokens"
    case "Codex": return "Usage limits and reset times"
    case "Antigravity": return "Remaining quota by model group"
    case "Ollama Local": return "Server · installed and running models"
    default: return automatic ? "API key or manual" : "Manual"
    }
  }
  var command: String? {
    ["Codex": "codex", "Antigravity": "agy", "Claude Code": "claude", "Gemini CLI": "gemini"][id]
  }
}
struct Connections: View {
  let s: Store
  var available: [LoginCandidate] {
    s.logins.available(s.data.accounts).filter {
      !$0.email.isEmpty && ($0.tool == .codex || $0.tool == .agy)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        Text("CLI logins").font(.title2.bold())
        Spacer()
        if available.count > 1 {
          Button("Track \(available.count) logins") { s.track(available) }.buttonStyle(
            .borderedProminent)
        }
        Button {
          s.checkLogins()
        } label: {
          Label("Check logins", systemImage: "arrow.clockwise")
        }.disabled(!s.logins.checking.isEmpty)
      }
      Text(
        "Track a signed-in account, or choose separate CLI folders for work and personal profiles."
      ).foregroundStyle(.secondary)
      if !s.setup.note.isEmpty {
        HStack {
          if s.setup.waiting != nil || s.setup.installing != nil {
            SetupProgress()
          }
          Text(s.setup.note).font(.callout).textSelection(.enabled)
          Spacer()
          if s.setup.waiting != nil {
            Button("Cancel sign-in") { s.setup.stopWaiting() }
          } else if s.setup.installing == nil {
            Button("Dismiss") { s.setup.note = "" }
          }
        }
      }
      Text(
        "Install uses Homebrew for Claude Code, Codex and Antigravity. Gemini CLI uses npm in QuotaBar’s private tools folder. Supported sign-ins open in your browser."
      ).font(.caption).foregroundStyle(.secondary)
      ForEach(s.logins.candidates) { candidate in row(candidate) }
      if let count = s.logins.localModelCount, !Ollama.hasDefault(s.data.accounts) {
        HStack {
          Label("Ollama Local", systemImage: "desktopcomputer").bold()
          Text("Port 11434 · \(count) models").foregroundStyle(.secondary)
          Spacer()
          Button("Track") {
            s.attempt {
              try s.save(
                Account(
                  product: "Ollama Local", name: "Local Ollama", interval: 5, automatic: true),
                key: "")
            }
          }
        }
      }
      if s.logins.openCodeInstalled
        && !s.data.accounts.contains(where: { $0.product == "OpenCode" && $0.automatic })
      {
        HStack {
          Label("OpenCode detected", systemImage: "terminal").bold()
          Text("Daily totals for this Mac").foregroundStyle(.secondary)
          Spacer()
          OpenCodeSetup(s: s)
        }
      }
      HStack {
        Menu("New login…") {
          ForEach([LoginTool.codex, .claude, .gemini], id: \.self) { tool in
            Button(tool.label + "…") { createProfile(tool) }.disabled(
              CLI.locate(tool.rawValue) == nil)
          }
        }.disabled(s.setup.waiting != nil || s.setup.installing != nil)
        Menu("Add profile folders…") {
          ForEach([LoginTool.codex, .claude, .gemini], id: \.self) { tool in
            Button(tool.label + "…") { choose(tool) }
          }
        }.fixedSize()
        Spacer()
        Text("Use separate folders for work and personal accounts.").font(.caption).foregroundStyle(
          .secondary)
      }
      Text(
        "For personal Google accounts use Antigravity. Gemini CLI requires an eligible account and reports CLI tokens only."
      ).font(.caption)
      HStack {
        Link(
          "Google account changes",
          destination: URL(
            string:
              "https://developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals"
          )!)
        if CLI.locate("brew") == nil {
          Link("Get Homebrew", destination: URL(string: "https://brew.sh/")!)
        }
        if CLI.locate("npm") == nil {
          Link("Get Node.js", destination: URL(string: "https://nodejs.org/en/download")!)
        }
      }.font(.caption)
      Divider()
      HStack {
        Text("App accounts").font(.headline)
        Spacer()
        ForEach(["ChatGPT", "Claude", "Gemini"], id: \.self) { name in
          Button(name) { openConsumer(name) }
        }
      }
      Text(
        "Link ChatGPT or Claude only for a confirmed shared plan. Personal Gemini limits are separate from CLI tokens and Workspace activity."
      ).font(.caption).foregroundStyle(.secondary)
    }.panel()
  }
  func row(_ item: LoginCandidate) -> some View {
    let current = s.logins.existing(item, in: s.data.accounts)
    let checking = s.logins.checking.contains(item.id)
    return HStack(spacing: 12) {
      Image(
        systemName: item.state == .connected ? "person.crop.circle.badge.checkmark" : "terminal"
      ).font(.title2).foregroundStyle(item.state == .connected ? Color.green : .secondary)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(item.tool.label).bold()
        Text(checking ? "Checking…" : item.description).lineLimit(1).truncationMode(.middle)
          .foregroundStyle(.secondary)
        if !item.directory.isEmpty && item.state != .unavailable {
          Text((item.directory as NSString).abbreviatingWithTildeInPath).lineLimit(1)
            .truncationMode(.middle).font(.caption2).foregroundStyle(.secondary).help(
              item.directory)
        }
      }.accessibilityElement(children: .combine)
      Spacer()
      if item.tool == .gemini, let current, let last = s.current(current).first?.time {
        Text("Tokens " + last.formatted(.relative(presentation: .numeric))).font(.caption)
          .foregroundStyle(.secondary)
      }
      if checking {
        SetupProgress()
      } else if item.state == .unavailable {
        Button(item.tool == s.setup.installing ? "Installing…" : "Install") {
          s.setup.install(item, store: s)
        }
        .disabled(s.setup.installing != nil || s.setup.waiting != nil)
        Link("Guide", destination: item.tool.guide)
      } else {
        if item.tool != .gemini && (item.state == .signedOut || item.state == .unknown) {
          Button("Sign in") {
            s.setup.signIn(item, store: s)
          }
          .disabled(s.setup.installing != nil || s.setup.waiting != nil)
        }
        if let current {
          if let expected = current.boundEmail ?? (current.email.isEmpty ? nil : current.email),
            !item.email.isEmpty, expected.caseInsensitiveCompare(item.email) != .orderedSame
          {
            Text("Login changed").foregroundStyle(.orange)
          } else if item.state == .connected && ["Codex", "Claude Code"].contains(current.product)
            && !s.data.accounts.contains(where: { $0.poolSource == nil && $0.linked == current.id })
          {
            Button(current.product == "Codex" ? "Link ChatGPT" : "Link Claude") {
              s.editor = .account(s.sharedDraft(current))
            }
          }
          Button(current.enabled ? "Edit" : "Paused") { s.editor = .account(current) }
        } else if item.canConnect {
          if available.contains(where: { $0.id == item.id }) { Button("Track") { s.track([item]) } }
          Button(item.tool == .gemini ? "Enable reporting" : "Set Up") {
            s.editor = .account(item.draft())
          }
        } else if item.state != .unavailable && item.state != .signedOut {
          Button("Check") { s.logins.check(item.tool, folder: item.directory) }
        }
      }
    }
  }
  func choose(_ tool: LoginTool) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = true
    panel.showsHiddenFiles = true
    panel.message =
      "Select trusted " + tool.label
      + " configuration folders. QuotaBar will check supported logins."
    if panel.runModal() == .OK { for url in panel.urls { s.logins.check(tool, folder: url.path) } }
  }
  func openConsumer(_ name: String) {
    var a = Account(product: name, automatic: true, sourceMode: ConsumerSource.preferred(name))
    if let tool = a.loginTool {
      let sources = s.data.accounts.filter { $0.product == a.shareProduct && $0.automatic }
      if sources.count == 1, let source = sources.first,
        !s.data.accounts.contains(where: { $0.poolSource == nil && $0.linked == source.id })
      {
        s.editor = .account(s.sharedDraft(source))
        return
      }
      let matches = s.logins.available(s.data.accounts).filter { $0.tool == tool }
      if matches.count == 1, let match = matches.first {
        a = match.draft()
        a.product = name
        a.sourceMode = ConsumerSource.preferred(name)
      }
    }
    s.editor = .account(a)
  }
}

extension Connections {
  func createProfile(_ tool: LoginTool) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.showsHiddenFiles = true
    panel.prompt = "Use Folder"
    panel.message =
      "Create or choose an empty private folder for " + tool.label
      + ". The CLI manages its own login here. Use Add profile folders for existing profiles."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    s.attempt {
      let files = try FileManager.default.contentsOfDirectory(atPath: url.path)
      guard files.filter({ $0 != ".DS_Store" }).isEmpty else {
        throw Failure("Choose an empty folder for a new login.")
      }
      let directory = tool == .gemini ? url.appending(path: ".gemini") : url
      if tool == .gemini {
        try FileManager.default.createDirectory(
          at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      }
      let item = LoginCandidate(
        tool: tool, directory: LoginDiscovery.canonical(directory.path),
        state: tool == .gemini ? .unknown : .signedOut)
      guard s.logins.existing(item, in: s.data.accounts) == nil else {
        throw Failure("This folder belongs to a saved profile. Edit that account instead.")
      }
      s.logins.accept(item)
      if tool == .gemini {
        s.editor = .account(item.draft())
      } else {
        s.setup.signIn(item, store: s, another: s.data.accounts.contains { $0.loginTool == tool })
      }
    }
  }
}

struct OpenCodeSetup: View {
  let s: Store
  var body: some View {
    Button("Set up OpenCode") {
      s.editor = .account(Account(product: "OpenCode", name: "OpenCode · Local", automatic: true))
    }.accessibilityIdentifier("openCodeSetup")
  }
}

extension Connections {
  func openProduct(_ name: String) {
    if !s.demo && ["ChatGPT", "Claude", "Gemini"].contains(name) {
      openConsumer(name)
      return
    }
    let matches = s.logins.available(s.data.accounts).filter { $0.tool.label == name }
    if !s.demo, matches.count == 1, let match = matches.first {
      s.editor = .account(match.draft())
    } else {
      let automatic = Product.catalog.first { $0.id == name }?.automatic == true
      s.editor = .account(Account(product: name, automatic: automatic && !s.demo))
    }
  }
}

struct AntigravityConnect: View {
  let s: Store
  var probe: () async -> LoginCandidate = { await LoginDiscovery().probe(.agy) }
  @Environment(\.dismiss) var dismiss
  @State private var login: LoginCandidate?
  @State private var attempt = 0
  @State private var started = false
  @State private var error = ""
  var saved: [Account] { s.data.accounts.filter { $0.loginTool == .agy } }
  var busy: Bool { s.setup.waiting != nil || s.setup.installing != nil }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Add Antigravity account").font(.title2.bold()).accessibilityAddTraits(.isHeader)
      if !saved.isEmpty {
        Text("Already connected").foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
        ScrollView {
          VStack(alignment: .leading) {
            ForEach(saved) { profile in
              Label(
                profile.boundEmail ?? profile.name,
                systemImage: "person.crop.circle.badge.checkmark"
              ).lineLimit(1).truncationMode(.middle)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: CGFloat(min(saved.count, 3)) * 24)
      }
      Text(
        "Antigravity reports usage for the active login only. Your other accounts keep their history."
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      if started && !s.setup.note.isEmpty {
        Text(s.setup.note).fixedSize(horizontal: false, vertical: true)
      }
      if let login, !busy {
        if login.state == .unavailable {
          Button("Install Antigravity CLI with Homebrew") {
            started = true
            s.setup.install(login, store: s)
          }.buttonStyle(.borderedProminent)
        } else {
          let canAdd =
            login.state == .connected && !login.email.isEmpty
            && s.logins.connectedAccount(login, in: s.data.accounts) == nil
          if canAdd {
            Text(login.description).font(.headline)
            Button("Add this account") { add(login) }.buttonStyle(.borderedProminent)
              .keyboardShortcut(.defaultAction)
          }
          let signIn = Button(
            saved.isEmpty && !canAdd
              ? "Sign in to Antigravity" : "Sign in with another Google account"
          ) {
            started = true
            error = ""
            s.setup.signIn(login, store: s, another: !saved.isEmpty || canAdd) { result in
              self.login = result
              if saved.isEmpty && !canAdd { add(result) }
            }
          }
          if canAdd {
            signIn.buttonStyle(.link)
          } else {
            signIn.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          }
          Text(
            saved.isEmpty && !canAdd
              ? "Opens your browser." : "Check the email before adding the account."
          ).font(
            .caption
          ).foregroundStyle(.secondary)
        }
      } else {
        HStack {
          SetupProgress()
          Text(busy ? "Waiting for setup…" : "Checking current login…")
        }
      }
      Divider()
      HStack {
        if !busy { Button("Check again") { attempt += 1 }.disabled(login == nil) }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }.padding(24).frame(width: 440)
      .task(id: attempt) {
        login = nil
        error = ""
        let result = await probe()
        if !Task.isCancelled {
          login = result
          if !busy && result.tool == .agy && result.state != .unknown {
            s.logins.accept(result)
            if let returned = s.observeLogin(result) {
              await s.refresh(returned.id, waitForCompletion: false)
            }
          }
        }
      }
      .onChange(of: s.setup.installing) { if started && s.setup.installing == nil { attempt += 1 } }
      .onDisappear { if started, let login, s.setup.waiting == login.id { s.setup.stopWaiting() } }
  }
  func add(_ result: LoginCandidate) {
    guard result.state == .connected, result.tool == .agy, !result.email.isEmpty,
      s.logins.existing(result, in: s.data.accounts) == nil
    else {
      error = "Check the current login and choose a different account."
      return
    }
    do {
      var account = result.draft()
      account.color = palette.keys.sorted()[s.data.accounts.count % palette.count]
      try s.save(account, key: "")
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
