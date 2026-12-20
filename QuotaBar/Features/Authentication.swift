import SwiftUI

extension EditSheet {
  var sourceSelection: Binding<String> {
    Binding(
      get: { a.sourceMode?.rawValue ?? a.sharedAccount?.uuidString ?? "ocr" },
      set: { value in
        if !exists {
          a.boundEmail = nil
          a.boundOrganization = nil
          a.hookFolder = nil
        }
        a.sourceMode = ConsumerSource(rawValue: value)
        a.sharedAccount = UUID(uuidString: value)
        key = ""
        a.endpoint = ""
        error = ""
        notice = ""
      })
  }
  @ViewBuilder var consumerPicker: some View {
    Picker("Monitoring source", selection: sourceSelection) {
      ForEach(
        [ConsumerSource.codex, .status, .enterprise, .workspace].filter { $0.product == a.product },
        id: \.rawValue
      ) { source in Text(source.title).tag(source.rawValue) }
      if let product = a.shareProduct {
        ForEach(s.data.accounts.filter { $0.product == product && $0.automatic }) { profile in
          Text("Link " + profile.name + " · " + product).tag(profile.id.uuidString)
        }
      }
      Text("Optional screenshot folder").tag("ocr")
    }
    if a.linked != nil || a.sourceMode == .codex || a.sourceMode == .status {
      Text(
        "Use only with a confirmed shared allowance for this login. If already tracking its CLI, choose Link to reuse its history and alerts."
      ).font(.caption)
    }
  }
  @ViewBuilder var organizationOptions: some View {
    if a.sourceMode == .workspace {
      Text(
        "Workspace administrators only. Reports Gemini app events in the past 24 hours, including a subset for conversations. Personal limits are unavailable."
      )
      Text(
        "Enter the member email below. Choose your Desktop OAuth client JSON, then authorize read-only Workspace audit access in your browser. Credentials are kept in Keychain on Save."
      ).font(.caption)
      Button(exists ? "Reconnect Google Workspace…" : "Authorize Google Workspace…") {
        authorizeGoogle()
      }
      if !key.isEmpty { Text("Authorized · Save to start monitoring").foregroundStyle(.green) }
    } else {
      Text(
        "Claude Enterprise daily activity. Enter the member ID (user_…) below. Reports usually lag by a day."
      )
      SecureField(
        exists ? "New analytics key (blank keeps current)" : "Analytics key · read:analytics",
        text: $key)
    }
  }
  func authorizeGoogle() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let file = panel.url else { return }
    error = ""
    notice = "Waiting for Google sign-in…"
    connectionTask = Task {
      defer {
        connectionTask = nil
        notice = ""
      }
      do {
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 65536
        else { throw Failure("Select a Desktop OAuth client JSON file.") }
        let grant = try await GoogleGrant.authorize(
          Data(contentsOf: file), privateWindow: !exists && !other.isEmpty)
        try Task.checkCancellation()
        key = grant
      } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
  }
  func identifyLogin() {
    guard let tool = a.loginTool else { return }
    let directory = a.loginDirectory
    notice = "Checking " + tool.label + "…"
    error = ""
    connectionTask = Task {
      defer { connectionTask = nil }
      let found = await LoginDiscovery().probe(tool, folder: directory)
      guard !Task.isCancelled else { return }
      guard found.state == .connected else {
        notice = ""
        error = tool.label + " · " + found.description
        return
      }
      if exists, let original = a.boundEmail ?? (a.email.isEmpty ? nil : a.email),
        original.caseInsensitiveCompare(found.email) != .orderedSame
      {
        notice = ""
        error = "This login differs from the saved account. Add a new profile."
        return
      }
      let draft = found.draft()
      a.email = draft.email
      a.boundEmail = draft.boundEmail
      a.boundOrganization = draft.boundOrganization
      if a.name.isEmpty { a.name = draft.name }
      if a.tier.isEmpty { a.tier = draft.tier }
      if a.isHook { a.hookFolder = directory }
      notice = found.description
    }
  }
  func selectProfile() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.showsHiddenFiles = true
    panel.message = "Choose the trusted configuration folder for this CLI login."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    a.hookFolder = LoginDiscovery.canonical(url.path)
    if a.loginTool == .claude { identifyLogin() }
  }
  func updateCommand(_ account: Account, install: Bool) throws -> Bool {
    let file = URL(fileURLWithPath: account.loginDirectory).appending(path: "settings.json")
    let alert = NSAlert()
    alert.messageText =
      install ? "Enable automatic usage reporting?" : "Remove this profile’s reporting command?"
    let field = account.product == "Gemini CLI" ? "AfterModel" : "statusLine"
    alert.informativeText =
      "Update " + field + " for " + account.name + " in " + file.path
      + ". Existing commands are preserved. This reformats the JSON."
    alert.addButton(withTitle: install ? "Connect" : "Remove")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return false }
    try StatusSetup.update(file, account: account, install: install)
    return true
  }
}

extension LoginCandidate {
  static func separate(
    _ tool: LoginTool,
    root: URL = URL.applicationSupportDirectory.appending(path: "QuotaBar/Profiles")
  ) throws -> Self {
    let folder = root.appending(path: tool.rawValue).appending(path: UUID().uuidString)
    let home = tool == .gemini ? folder.appending(path: ".gemini") : folder
    try FileManager.default.createDirectory(
      at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return Self(tool: tool, directory: LoginDiscovery.canonical(home.path), state: .signedOut)
  }

  func trackingDraft(for product: String) throws -> Account {
    var account = draft()
    if tool == .gemini {
      guard product == "Gemini" || product == "Gemini CLI" else {
        throw Failure("Choose a Gemini CLI profile.")
      }
      return account
    }
    guard state == .connected, !email.isEmpty,
      tool == .codex && ["ChatGPT", "Codex"].contains(product)
        || tool == .claude && ["Claude", "Claude Code"].contains(product)
    else { throw Failure("Sign in to the selected service and check again.") }
    account.product = product
    account.sourceMode = ConsumerSource.preferred(product)
    return account
  }
}

extension EditSheet {
  var requestedProduct: String {
    if case .account(let original) = item { return original.product }
    return ""
  }
  var setupTool: LoginTool? {
    switch requestedProduct {
    case "ChatGPT", "Codex": return .codex
    case "Claude", "Claude Code": return .claude
    case "Gemini", "Gemini CLI": return .gemini
    default: return nil
    }
  }
  var linkable: [Account] {
    guard let product = a.shareProduct else { return [] }
    return s.data.accounts.filter { source in
      source.product == product && source.automatic && source.enabled
        && !s.data.accounts.contains { $0.linked == source.id && $0.poolSource == nil }
    }
  }
  func simpleSetup(_ tool: LoginTool) -> some View {
    let waiting = s.setup.waiting != nil || s.setup.installing != nil
    return VStack(alignment: .leading, spacing: 16) {
      Text("Connect " + requestedProduct).font(.title2.bold())
      switch tool {
      case .codex:
        Text(
          requestedProduct == "ChatGPT"
            ? "Uses Codex to check shared plan limits. Separate ChatGPT message limits aren’t available."
            : "QuotaBar checks usage automatically after you sign in with ChatGPT.")
      case .claude:
        Text(
          "Approve Claude Code’s status line once. Usage updates during new Claude Code sessions."
            + (requestedProduct == "Claude" ? " This shows shared limits only." : ""))
      default:
        Text(
          "Eligible Gemini CLI accounts can report tokens after each response. Personal Gemini app limits aren’t available."
        ).foregroundStyle(.secondary)
      }
      if !linkable.isEmpty {
        Text("Use a shared allowance").font(.headline).accessibilityAddTraits(.isHeader)
        if linkable.count <= 3 {
          linkButtons.disabled(waiting)
        } else {
          ScrollView { linkButtons }.frame(height: 100).disabled(waiting)
        }
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
      if (pendingProfile != nil || installingTool) && !s.setup.note.isEmpty {
        Text(s.setup.note).foregroundStyle(.secondary).textSelection(.enabled)
      }
      if waiting || detected == nil {
        HStack {
          SetupProgress()
          Text(waiting ? "Waiting for setup…" : "Checking for an existing login…")
        }
      } else if let result = detected {
        setupActions(result)
      }
      Divider()
      HStack {
        if !waiting {
          Button("Other options") {
            restoreOriginal()
            advancedSetup = true
            error = ""
          }.buttonStyle(.link)
          if detected != nil {
            Button("Check again") { checkNumber += 1 }.buttonStyle(.link)
          }
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }.padding(24).frame(width: 450).fixedSize(horizontal: false, vertical: true)
      .task(id: checkNumber) {
        detected = nil
        error = ""
        let directory =
          pendingProfile?.directory ?? (a.loginTool == tool ? a.loginDirectory : tool.home)
        let result = await probeLogin(tool, directory)
        guard !Task.isCancelled else { return }
        detected = result
      }
      .onChange(of: s.setup.installing) {
        if installingTool && s.setup.installing == nil { checkNumber += 1 }
      }
      .onDisappear {
        if let pendingProfile, s.setup.waiting == pendingProfile.id { s.setup.stopWaiting() }
      }
  }
  var linkButtons: some View {
    VStack(alignment: .leading) {
      ForEach(linkable) { owner in
        Button("Link " + owner.name) {
          do {
            try s.save(s.sharedDraft(owner), key: "")
            dismiss()
          } catch { self.error = error.localizedDescription }
        }
      }
    }
  }
  @ViewBuilder func setupActions(_ result: LoginCandidate) -> some View {
    let tool = result.tool
    let used = s.logins.connectedAccount(result, in: s.data.accounts) != nil
    if result.state == .unavailable {
      Button("Install " + tool.label + (tool == .gemini ? " with npm" : " with Homebrew")) {
        installingTool = true
        s.setup.install(result, store: s)
      }.buttonStyle(.borderedProminent)
    } else if tool == .gemini {
      Button(used ? "Enable reporting for another CLI profile" : "Enable Gemini CLI reporting") {
        do { finishLogin(try used ? LoginCandidate.separate(tool) : result) } catch {
          self.error = error.localizedDescription
        }
      }.buttonStyle(.borderedProminent)
      Text(
        "Requires a signed-in Gemini CLI session. Reporting starts with your next response after restarting the CLI."
      ).font(.caption).foregroundStyle(.secondary)
    } else {
      let addingAnother = s.data.accounts.contains { $0.loginTool == tool }
      let known = result.state == .connected && !result.email.isEmpty
      if known && !used {
        Text(result.description).font(.headline).textSelection(.enabled)
        if let organization = result.organization, !organization.isEmpty {
          Text("Organization: " + organization).font(.caption).textSelection(.enabled)
        }
        Button("Use this account") { finishLogin(result) }.buttonStyle(.borderedProminent)
      }
      let separate =
        addingAnother || used || result.state == .connected || result.state == .unsupported
        || result.state == .unknown && FileManager.default.fileExists(atPath: result.directory)
      let signInButton = Button(
        separate && (addingAnother || known || used)
          ? "Sign in with another account"
          : tool == .codex ? "Sign in with ChatGPT" : "Sign in with Claude"
      ) {
        do {
          let profile = try separate ? LoginCandidate.separate(tool) : result
          pendingProfile = profile
          error = ""
          s.setup.signIn(profile, store: s, another: addingAnother || known || used) { verified in
            detected = verified
            if !addingAnother && !known { finishLogin(verified) }
          }
        } catch { self.error = error.localizedDescription }
      }
      if known && !used || !linkable.isEmpty {
        signInButton.buttonStyle(.link)
      } else {
        signInButton.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
      }
      Text(
        separate
          ? "Uses a separate profile. Another account opens in a private browser window where supported."
          : "Opens your browser."
      ).font(.caption).foregroundStyle(.secondary)
    }
    if requestedProduct == "Gemini" {
      Button("Connect Google Workspace instead…") {
        restoreOriginal()
        advancedSetup = true
      }.buttonStyle(.link)
    }
  }
  func restoreOriginal() {
    if case .account(let original) = item {
      a = original
      connectOnSave = original.isHook && original.hookFolder != nil
      error = ""
    }
  }
  func finishLogin(_ result: LoginCandidate) {
    do {
      let draft = try result.trackingDraft(for: requestedProduct)
      guard s.logins.connectedAccount(result, in: s.data.accounts) == nil else {
        throw Failure("This profile is already connected.")
      }
      if result.tool == .gemini && s.data.accounts.contains(where: { $0.product == "Gemini CLI" }) {
        a = draft
        a.name =
          "Gemini CLI " + String(s.data.accounts.filter { $0.product == "Gemini CLI" }.count + 1)
      } else {
        a = draft
      }
      connectOnSave = draft.isHook
      error = ""
      save(false)
    } catch { self.error = error.localizedDescription }
  }
}
