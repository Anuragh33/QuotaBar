import SwiftUI

let palette: [String: Color] = [
  "Indigo": .indigo, "Mint": .mint, "Teal": .teal, "Orange": .orange, "Pink": .pink,
  "Purple": .purple, "Blue": .blue,
]
struct OptionalDate: View {
  let label: String
  @Binding var date: Date?
  var body: some View {
    Toggle(label, isOn: Binding(get: { date != nil }, set: { date = $0 ? Date.now : nil }))
    if date != nil {
      DatePicker(label, selection: Binding(get: { date ?? .now }, set: { date = $0 }))
    }
  }
}
struct EditSheet: View {
  let s: Store
  let item: Editor
  @State var a = Account()
  @State var r = Reading(account: UUID())
  @State var key = ""
  @State var error = ""
  @State var notice = ""
  @State var connectionTask: Task<Void, Never>?
  enum AccountTab: String, CaseIterable {
    case profile = "Profile"
    case connection = "Connection"
    case monitoring = "Monitoring"
  }
  @State var tab = AccountTab.profile
  @State var deleting = false
  @State var connectOnSave = false
  var probeLogin: (LoginTool, String) async -> LoginCandidate = { tool, path in
    await LoginDiscovery().probe(tool, folder: path)
  }
  @State var advancedSetup = false
  @State var detected: LoginCandidate?
  @State var pendingProfile: LoginCandidate?
  @State var checkNumber = 0
  @State var installingTool = false
  @Environment(\.dismiss) var dismiss
  var exists: Bool { s.data.accounts.contains { $0.id == a.id } }
  var other: [Account] { s.data.accounts.filter { $0.product == a.product && $0.id != a.id } }
  var title: String {
    switch item {
    case .reading: return "Record usage"
    case .account:
      return exists ? "Edit account" : other.isEmpty ? "Add account" : "Add another account"
    }
  }
  var adding: Bool {
    if case .account = item { return !exists }
    return false
  }
  var quick: Bool { adding && a.automatic }
  var body: some View {
    if quick && a.product == "Antigravity" && !s.demo {
      AntigravityConnect(s: s)
    } else if quick, !advancedSetup, !s.demo, let tool = setupTool {
      simpleSetup(tool)
    } else {
      editorForm
    }
  }
  var editorForm: some View {
    VStack(alignment: .leading) {
      Text(exists ? "Edit " + a.product : quick ? "Connect " + a.product : title)
        .font(.title2.bold()).accessibilityAddTraits(.isHeader).padding([.top, .horizontal])
      if exists {
        Picker("Account settings", selection: $tab) {
          ForEach(AccountTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().accessibilityLabel("Account settings")
          .accessibilityIdentifier("accountSettings").padding(.horizontal)
          .disabled(connectionTask != nil)
      }
      Form {
        switch item {
        case .account:
          if !exists || tab == .connection {
            profile
          } else if tab == .profile {
            personalSettings
          } else {
            monitoringSettings
          }
        case .reading: usage
        }
      }.formStyle(.grouped).disabled(connectionTask != nil)
      if !notice.isEmpty { Text(notice).padding(.horizontal).foregroundStyle(.secondary) }
      if !error.isEmpty {
        Label(error, systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(.red).padding(.horizontal).textSelection(.enabled)
      }
      HStack {
        if connectionTask == nil && exists {
          Button("Remove account…", role: .destructive) { deleting = true }
            .confirmationDialog(
              "Remove " + a.name + " from QuotaBar?", isPresented: $deleting,
              titleVisibility: .visible
            ) {
              Button("Remove account and history", role: .destructive) { save(true) }
            } message: {
              Text(removalMessage)
            }
        }
        if quick && advancedSetup && setupTool != nil {
          Button("Back to sign-in") {
            restoreOriginal()
            key = ""
            notice = ""
            advancedSetup = false
          }.disabled(connectionTask != nil)
        }
        Spacer()
        Button("Cancel") {
          connectionTask?.cancel()
          dismiss()
        }.keyboardShortcut(.cancelAction)
        Button("Save") { save(false) }.keyboardShortcut(.defaultAction).disabled(
          !ready || connectionTask != nil)
      }.padding()
    }.frame(width: 535, height: exists ? 510 : quick ? 490 : 650).onDisappear {
      connectionTask?.cancel()
    }
  }
  init(s: Store, item: Editor) {
    self.s = s
    self.item = item
    switch item {
    case .account(let value):
      _a = State(initialValue: value)
      _connectOnSave = State(
        initialValue: value.automatic && value.isHook && value.hookFolder != nil
          && !s.data.accounts.contains { $0.id == value.id })
    case .reading(let value): _r = State(initialValue: value)
    }
  }
  var ready: Bool {
    switch item {
    case .account: return quick || !a.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    case .reading:
      return (r.used != nil || r.balance != nil) && (r.limit ?? 1) > 0 && (r.used ?? 0) >= 0
        && (r.balance ?? 0) >= 0
    }
  }
  @ViewBuilder var profile: some View {
    Section("Service") {
      if !quick && !exists {
        Picker("Product", selection: $a.product) {
          ForEach(Product.catalog) { Text($0.id).tag($0.id) }
        }.disabled(exists).onChange(of: a.product) {
          a.automatic = false
          key = ""
          a.endpoint = ""
          a.awsRegion = nil
          a.awsModel = nil
          a.awsProfile = nil
          a.sharedAccount = nil
          a.hookFolder = nil
          a.boundEmail = nil
          a.boundOrganization = nil
          connectOnSave = false
          a.sourceMode = nil
          notice = ""
        }
      }
      if adding && !quick {
        Text(
          a.automatic
            ? "Review the source and identity, then choose how to monitor this account. Saving starts the first check for enabled profiles."
            : "Choose a product. Enable monitoring where available, or save to record usage manually."
        ).font(.caption).foregroundStyle(.secondary)
      }
      if !exists && !other.isEmpty {
        Text("Already connected · " + other.map(\.name).joined(separator: ", ")).foregroundStyle(
          .secondary)
      }
      if !quick && a.metadata?.automatic == true && !s.demo && a.poolSource == nil {
        Toggle(
          "Automatic monitoring",
          isOn: $a.automatic
        ).onChange(of: a.automatic) {
          if a.automatic && a.consumer && !exists && a.sourceMode == nil && a.sharedAccount == nil {
            a.sourceMode = ConsumerSource.preferred(a.product)
          }
          if !a.automatic {
            key = ""
            notice = ""
          }
        }
      }
      if a.automatic && a.consumer { consumerPicker }
      if a.automatic && a.costReport {
        Text("Automatic checks run at most once per hour on schedule.").font(.caption)
      }
      if !exists, let tool = a.loginTool {
        let found = s.logins.available(s.data.accounts).filter { $0.tool == tool }
        if !found.isEmpty {
          Menu("Use detected login…") {
            ForEach(found) { item in
              Button(
                item.description
                  + (item.directory.isEmpty
                    ? "" : " · " + (item.directory as NSString).abbreviatingWithTildeInPath)
              ) {
                let source = item.draft()
                if a.name.isEmpty || a.name == a.email { a.name = source.name }
                a.email = source.email
                a.tier = source.tier
                a.boundEmail = source.boundEmail
                a.boundOrganization = source.boundOrganization
                a.endpoint = source.endpoint
                a.hookFolder = source.hookFolder
                a.interval = source.interval
                connectOnSave = source.isHook
                error = ""
                notice = item.description
              }
            }
          }
        }
      }
      if a.organizationReport {
        organizationOptions
      } else if a.keyRequired {
        if a.product == "Tavily" {
          Text(
            "Use a Tavily API key. Key usage overlaps account usage. Plan and pay-as-you-go totals can be shared by multiple keys."
          )
        } else if a.product == "Firecrawl" {
          Text(
            "Use a Firecrawl API key for one team. Team credits can include extra purchases. Connect each team once."
          )
        } else if a.product == "ElevenLabs" {
          Text(
            "Use an ElevenLabs key with permission to read the subscription. The base character allowance can be exceeded with usage-based billing."
          )
        } else if a.product == "MiniMax" {
          Text(
            "Use an international M Plan or Token Plan key. Reads five-hour and weekly quota windows with reset times. Verify the plan before replacing a key."
          )
        } else if a.product == "Hugging Face" {
          Text(
            "Enter a Hub token with billing read permission. Choose a personal or organization account below. Hub credits cover multiple services."
          )
        } else if a.product == "Grok / xAI" {
          Text(
            "Use an xAI Management API key with billing access. Enter your team UUID below. Reports prepaid API credits only."
          )
        } else if a.product == "Mistral AI" {
          Text(
            "Use an organization admin key. Shows whether the monthly completion limit has been reached. No usage amount or percentage is supplied."
          )
        } else if a.product == "GitHub Copilot" {
          Text(
            "Use a fine-grained token with Plan read permission and enter your GitHub username below. Monthly gross credits cover personally billed Copilot plans only."
          )
        } else if a.product == "Cursor" {
          Text(
            "Enter a team API key with spending access and the member email below. Tracks on-demand spend this billing cycle. Included usage is excluded."
          )
        } else if a.product == "Together AI" {
          Text(
            "Use an organization API key with billing usage access. The organization ID must match the returned report. Only completed UTC hours are included."
          )
        } else if a.product == "Vercel AI Gateway" {
          Text(
            "Use a Gateway API key. Optionally enter the team ID or slug for team-scoped access. Credits consumed are a running total."
          )
        } else if a.costReport {
          Text(
            "Organization-wide API spend for the current UTC month. Use an authorized admin key for one organization. The ID below is a local duplicate check. Verify the key’s scope before saving. Reports can lag."
          ).font(.callout)
        }
        SecureField(exists ? "New API key (blank keeps current)" : "API key", text: $key)
        Text("Stored separately in macOS Keychain. Sync checks access after saving.").font(.caption)
      } else if a.automatic && a.product == "OpenCode" {
        Text(
          "Uses opencode stats --json --days 1 --standalone for this Mac’s local OpenCode database. All projects and sign-ins are combined. Cost is a CLI estimate."
        )
        if CLI.locate("opencode") == nil {
          Text("OpenCode CLI was not found. Install a version with JSON stats support.")
            .foregroundStyle(.orange)
        }
      } else if a.automatic && a.product == "Azure OpenAI" {
        Text(
          "Use an existing Azure CLI login with Monitoring Reader access. Copy the resource ID from Azure Properties. Includes all deployments since UTC midnight. Monitor queries may incur charges."
        )
        if CLI.locate("az") == nil {
          Text("Install Azure CLI and sign in with az login.").foregroundStyle(.orange)
        }
      } else if a.automatic && a.product == "AWS Bedrock" {
        Text(
          "Use a trusted, signed-in AWS CLI v2 profile with CloudWatch read access. Tracks one ModelId since UTC midnight. AWS requests may incur charges."
        )
        TextField(
          "AWS CLI profile", text: Binding(get: { a.awsProfile ?? "" }, set: { a.awsProfile = $0 }))
        TextField(
          "AWS region", text: Binding(get: { a.awsRegion ?? "" }, set: { a.awsRegion = $0 }))
        TextField(
          "CloudWatch ModelId", text: Binding(get: { a.awsModel ?? "" }, set: { a.awsModel = $0 }))
      } else if a.automatic && a.product == "OpenAI compatible" {
        TextField("Local server", text: $a.endpoint, prompt: Text("http://127.0.0.1:8080"))
        Text(
          "Reads /metrics on a trusted loopback port. Enable --metrics for llama.cpp or use vLLM. Server totals can reset after restart."
        ).font(.caption)
      } else if a.automatic && a.product != "Ollama Local" {
        sourceOptions
      } else if a.automatic {
        TextField("Server", text: $a.endpoint, prompt: Text("http://127.0.0.1:11434"))
      } else {
        Text(
          a.poolSource == nil
            ? "Manual tracking · Record a reading from the service dashboard."
            : "Shared allowance · Manage this link in Quota Pools."
        ).foregroundStyle(
          .secondary)
      }
      if !quick, let url = a.link { Link("Open provider", destination: url) }
      if exists && (!needsIdentity || !needsEmail && a.boundEmail == nil) {
        DisclosureGroup("Optional account details") {
          if !needsIdentity { TextField("Provider account ID", text: $a.identity) }
          if !needsEmail && a.boundEmail == nil { TextField("Email", text: $a.email) }
        }
      }
    }
    if adding && !quick || needsIdentity || needsEmail || exists && a.boundEmail != nil {
      Section("Account") {
        if !quick && !exists { TextField("Display name", text: $a.name) }
        if a.product == "Hugging Face" && a.automatic {
          HubScope(identity: $a.identity)
          let org = a.identity.hasPrefix("org/")
          TextField(
            org ? "Organization name" : "Username",
            text: Binding(
              get: {
                org ? String(a.identity.dropFirst(4)) : a.identity
              },
              set: { name in
                a.identity = org && !name.hasPrefix("org/") ? "org/" + name : name
              }))
        } else if needsIdentity {
          TextField(
            a.costReport
              ? "Organization ID"
              : a.product == "Azure OpenAI"
                ? "Azure resource ID"
                : a.product == "AWS Bedrock"
                  ? "AWS account ID"
                  : a.product == "Grok / xAI"
                    ? "Team UUID"
                    : a.product == "GitHub Copilot"
                      ? "GitHub username"
                      : a.product == "Vercel AI Gateway"
                        ? "Team ID or slug" : "Provider account ID",
            text: $a.identity)
        }
        if needsEmail || exists && a.boundEmail != nil {
          TextField("Email", text: $a.email).disabled(a.boundEmail != nil && a.loginTool != nil)
        }
      }
    }
  }
  var removalMessage: String {
    guard exists else { return "Linked accounts and their usage history will be kept." }
    let count = s.data.accounts.filter { $0.linked == a.id }.count
    var message =
      "This deletes the local history and saved key for this account. It does not cancel your subscription or sign you out."
    if count > 0 {
      message +=
        count == 1
        ? " One linked account will switch to manual tracking."
        : " \(count) linked accounts will switch to manual tracking."
    }
    if s.data.accounts.first(where: { $0.id == a.id })?.isHook == true {
      message += " Remove the reporting command in Connection first if you no longer need it."
    }
    return message
  }
  @ViewBuilder var personalSettings: some View {
    Section {
      TextField("Display name", text: $a.name).accessibilityIdentifier("accountName")
      if a.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        Label("Enter a display name to save.", systemImage: "exclamationmark.circle").font(.callout)
      }
      Toggle("Pin to menu bar", isOn: $a.pinned)
      Picker("Color", selection: $a.color) {
        ForEach(palette.keys.sorted(), id: \.self) { name in
          Label {
            Text(name)
          } icon: {
            Image(systemName: "circle.fill").foregroundStyle(palette[name] ?? .indigo)
          }.tag(name)
        }
      }
    }
    Section("Organization") {
      TextField("Group", text: $a.group, prompt: Text("Optional"))
      TextField("Service tier", text: $a.tier, prompt: Text("Optional"))
    }
  }
  @ViewBuilder var monitoringSettings: some View {
    Section {
      Toggle(a.automatic ? "Monitor this account" : "Enable this account", isOn: $a.enabled)
      if let owner = s.owner(a) {
        Text("Refresh and alerts are managed by " + owner.name + ".").foregroundStyle(.secondary)
      } else if a.automatic {
        Picker(
          "Refresh",
          selection: Binding(
            get: { a.interval == 0 ? 0 : max(a.interval, a.minimumMinutes) },
            set: { a.interval = $0 })
        ) {
          ForEach(
            Array(Set([0, 1, 5, 10, 15, 30, 60, max(a.interval, a.minimumMinutes)])).sorted().filter
            { $0 == 0 || $0 >= a.minimumMinutes }, id: \.self
          ) {
            Text($0 == 0 ? "Manually" : "Every \($0) min").tag($0)
          }
        }
      }
    }
    if a.linked == nil {
      Section("Notifications") {
        Toggle("Allow alerts", isOn: $a.alerts)
        if a.alerts {
          TextField("Usage thresholds (%)", text: $a.thresholds)
          Text("Separate percentages with commas.").font(.caption).foregroundStyle(.secondary)
          if !a.automatic || a.keyRequired || a.lowUSD != nil || a.spendUSD != nil {
            DisclosureGroup("Balance and spending alerts") {
              TextField("Low balance (USD)", value: $a.lowUSD, format: .number)
              TextField("Monthly spend (USD)", value: $a.spendUSD, format: .number)
              Text("Applies to reported USD balances and monthly spending only.").font(.caption)
            }
          }
        }
      }
    }
  }
  var needsIdentity: Bool {
    a.costReport || a.sourceMode == .enterprise
      || [
        "Hugging Face", "Azure OpenAI", "AWS Bedrock", "Grok / xAI", "GitHub Copilot",
        "Vercel AI Gateway", "Together AI",
      ].contains(a.product)
  }
  var needsEmail: Bool {
    a.sourceMode == .workspace || a.product == "Cursor" || (a.usesCodex && a.boundEmail == nil)
  }
  @ViewBuilder var usage: some View {
    Section("Snapshot · Enter current totals") {
      Picker("Measure", selection: $r.metric) {
        ForEach(
          [
            "Messages", "Requests", "Input tokens", "Output tokens", "Cached tokens",
            "Reasoning tokens", "Total tokens", "Credits", "Premium requests", "Compute seconds",
            "Utilization %", "Spend USD", "Spend INR", "Spend EUR", "Spend GBP",
          ], id: \.self
        ) { Text($0) }
      }
      Picker("Window", selection: $r.window) {
        ForEach(
          [
            "Minute", "Hour", "Session", "5 hours", "Rolling", "Daily", "Weekly", "Monthly",
            "Billing cycle", "Custom",
          ], id: \.self
        ) { Text($0) }
      }
      TextField("Model (optional)", text: $r.model)
      TextField("Used", value: $r.used, format: .number).disabled(r.balance != nil)
      TextField("Remaining", value: $r.balance, format: .number).disabled(r.used != nil)
      TextField("Limit (optional)", value: $r.limit, format: .number)
      OptionalDate(label: "Known reset", date: $r.reset)
      Text("Leave unknown values blank. A reset date separates notification windows.").font(
        .caption)
    }
  }
  func save(_ delete: Bool) {
    do {
      switch item {
      case .account:
        if delete {
          guard let saved = s.data.accounts.first(where: { $0.id == a.id }) else {
            throw Failure("Account already removed.")
          }
          try s.remove(saved)
        } else {
          if quick {
            if a.name.isEmpty {
              a.name = a.email.isEmpty ? (a.identity.isEmpty ? a.product : a.identity) : a.email
            }
            a.color = palette.keys.sorted()[s.data.accounts.count % palette.count]
          }
          if exists { a.name = a.name.trimmingCharacters(in: .whitespacesAndNewlines) }
          if exists, case .account(var original) = item, key.isEmpty && !connectOnSave {
            original.copyAppearance(from: a)
            if original == a {
              try s.updateAppearance(a)
              dismiss()
              return
            }
          }
          if connectOnSave && a.automatic && a.isHook && a.enabled {
            if a.hookFolder == nil { a.hookFolder = a.loginDirectory }
            if let other = s.duplicate(a) {
              throw Failure("Already connected as " + other.name + ". Edit that profile instead.")
            }
            if a.product == "Gemini CLI"
              && a.loginDirectory == LoginDiscovery.canonical(LoginTool.gemini.home)
              && !FileManager.default.fileExists(atPath: a.loginDirectory)
            {
              let prompt = NSAlert()
              prompt.messageText = "Create the Gemini settings folder?"
              prompt.informativeText = a.loginDirectory
              prompt.addButton(withTitle: "Create")
              prompt.addButton(withTitle: "Cancel")
              guard prompt.runModal() == .alertFirstButtonReturn else { return }
              try FileManager.default.createDirectory(
                atPath: a.loginDirectory, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            }
            try s.validateProfile(a)
            guard try updateCommand(a, install: true) else { return }
            do { try s.save(a, key: key) } catch {
              self.error =
                "The hook was configured but profile save failed. Retry Save. "
                + error.localizedDescription
              return
            }
            s.message =
              a.product == "Gemini CLI"
              ? "Reporting enabled. Use the connected Gemini CLI profile to start tracking responses."
              : "Connected. Start a new Claude Code session to receive usage."
          } else {
            try s.save(a, key: key)
          }
        }
      case .reading:
        r.time = .now
        try s.record([r])
      }
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

extension EditSheet {
  @ViewBuilder var sourceOptions: some View {
    if a.screenshot {
      folder("Screenshot folder")
      Text(
        "Local OCR estimate only. Use a private folder for this account’s cropped PNG or JPEG usage panel. Include the English window name and % used or % remaining. Only new screenshots update usage."
      )
    } else if a.usesCodex {
      folder("Codex home")
      Button("Check CLI login") { identifyLogin() }
      Text(
        "Leave blank for ~/.codex. Uses the installed codex app server with this trusted profile. Check the login to fill in profile details. Background minimum 5 min."
      )
    } else if a.product == "Antigravity" {
      Button("Check current login") { identifyLogin() }
      Text(
        "Only the active CLI login reports usage. Verify each login to keep its history separate. Other profiles wait until you sign back in."
      )
    } else if a.isHook {
      let gemini = a.product == "Gemini CLI"
      Text(
        gemini
          ? "Receive Gemini CLI response token counts. Personal Gemini app quotas are separate."
          : "Receive shared limits when Claude Code runs. Each login needs its own settings folder."
      )
      HStack {
        Text((a.loginDirectory as NSString).abbreviatingWithTildeInPath).lineLimit(1)
          .truncationMode(.middle).help(a.loginDirectory)
        Spacer()
        Button("Choose…") { selectProfile() }
      }
      if !gemini { Button("Check CLI login") { identifyLogin() } }
      Toggle("Connect settings.json when saving", isOn: $connectOnSave).disabled(!a.enabled)
      Text("Review the file path before applying. Restart the CLI after connecting.").font(.caption)
      if let saved = s.data.accounts.first(where: { $0.id == a.id }), saved.isHook {
        HStack {
          Button("Remove command…") {
            do {
              if try updateCommand(saved, install: false) {
                notice = "Command removed. Restart the CLI."
              }
            } catch { self.error = error.localizedDescription }
          }
          Button("Copy setup JSON") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Capture.configuration(saved), forType: .string)
          }
        }
      }
    }
  }
  func folder(_ title: String) -> some View {
    HStack {
      TextField(title, text: $a.endpoint)
      Button("Choose…") {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if panel.runModal() == .OK, let url = panel.url { a.endpoint = url.path }
      }
    }
  }
}

struct HubScope: View {
  @Binding var identity: String
  var body: some View {
    Toggle(
      "Organization billing",
      isOn: Binding(
        get: { identity.hasPrefix("org/") },
        set: { org in
          if org != identity.hasPrefix("org/") {
            identity = org ? "org/" + identity : String(identity.dropFirst(4))
          }
        })
    ).accessibilityIdentifier("hubOrganization")
  }
}
