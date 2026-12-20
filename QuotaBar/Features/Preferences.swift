import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

enum UpdateConfiguration {
  static func valid(feed: String?, key: String?) -> Bool {
    guard let feed, let url = URLComponents(string: feed), url.scheme == "https",
      let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
      url.fragment == nil, url.url != nil, !feed.contains("$("),
      let key, let bytes = Data(base64Encoded: key), bytes.count == 32,
      bytes.contains(where: { $0 != 0 })
    else { return false }
    return true
  }
}
#if canImport(Sparkle)
  import Sparkle
  @MainActor enum Updates {
    static private(set) var controller: SPUStandardUpdaterController?
    static func start() {
      let info = Bundle.main.infoDictionary
      guard controller == nil,
        UpdateConfiguration.valid(
          feed: info?["SUFeedURL"] as? String, key: info?["SUPublicEDKey"] as? String)
      else { return }
      controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }
  }
  private struct UpdateControls: View {
    let controller: SPUStandardUpdaterController
    @State private var automatic = false
    @State private var available = false
    var body: some View {
      Toggle(
        "Automatically check for updates",
        isOn: Binding(
          get: { automatic }, set: { controller.updater.automaticallyChecksForUpdates = $0 })
      )
      .onReceive(controller.updater.publisher(for: \.automaticallyChecksForUpdates)) {
        automatic = $0
      }
      Button("Check for Updates…") { controller.checkForUpdates(nil) }
        .disabled(!available)
        .onReceive(controller.updater.publisher(for: \.canCheckForUpdates)) { available = $0 }
    }
  }
#endif
enum ExportManager {
  static func cell(_ text: String) -> String {
    let prefix = text.first.map { "=+-@\t\r".contains($0) } == true ? "'" : ""
    return "\"" + prefix + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
  }
  static func csv(_ data: Archive) -> Data {
    var lines = [
      "account,product,name,utc,source,accuracy,measure,window,model,used,remaining,limit,reset,report_date,reported_plan,unlimited"
    ]
    let accounts = Dictionary(
      data.accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    for r in data.history {
      let a = accounts[r.account]
      let fields = [
        r.account.uuidString, a?.product ?? "", a?.name ?? "", r.time.ISO8601Format(), r.source,
        r.accuracy,
        r.metric, r.window, r.model, r.used?.description ?? "", r.remaining?.description ?? "",
        r.limit?.description ?? "", r.reset?.ISO8601Format() ?? "", r.reportDate ?? "",
        r.reportedPlan ?? "",
        r.unlimited.map { String($0) } ?? "",
      ]
      lines.append(fields.map(cell).joined(separator: ","))
    }
    return Data(lines.joined(separator: "\r\n").utf8)
  }
}
struct Preferences: View {
  let s: Store
  @AppStorage("widgetFavorite") var widgetFavorite = ""
  @AppStorage("mode") var mode = "Icon"
  @AppStorage("appearance") var appearance = "System"
  @AppStorage("hideDock") var hide = false
  @AppStorage("wake") var wake = true
  @AppStorage("battery") var battery = true
  @AppStorage("detectLogins") var detectLogins = true
  @AppStorage("pinnedOnly") var pinnedOnly = false
  @AppStorage("mini") var mini = true
  @AppStorage("alerts") var alerts = false
  @State var login = SMAppService.mainApp.status == .enabled
  @State var exporting = false
  @State var showBackup = false
  @State var restoring = false
  @State var deletion = ""
  @AppStorage("retentionDays") var retentionDays = 0
  @State var proposedDays = 0
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if s.page == "Settings" {
        Text("General").font(.headline)
        Toggle(
          "Launch at login",
          isOn: Binding(
            get: { login },
            set: { value in
              s.attempt {
                if value {
                  try SMAppService.mainApp.register()
                } else {
                  try SMAppService.mainApp.unregister()
                }
                login = SMAppService.mainApp.status == .enabled
              }
            }))
        Toggle("Hide Dock icon", isOn: $hide).onChange(of: hide) {
          NSApp.setActivationPolicy(hide ? .accessory : .regular)
        }
        Toggle("Start in the menu bar", isOn: $mini)
        DisclosureGroup("Usage checks and login discovery") {
          VStack(alignment: .leading, spacing: 10) {
            Toggle("Discover CLI logins and local Ollama", isOn: $detectLogins).onChange(
              of: detectLogins
            ) {
              if detectLogins {
                s.checkLogins()
              } else {
                s.setup.stopWaiting()
                s.logins.stop()
              }
            }
            Text(
              "Checks CLI profiles and Ollama on 127.0.0.1 at launch, when returning after two minutes and every 15 minutes in the background outside Low Power Mode. Saved profiles still refresh when discovery is off."
            ).font(.caption).foregroundStyle(.secondary)
            ContinuousSwitch(s: s)
            Text(
              "Keeps live checks running while QuotaBar is open and resumes on launch. Uses more power and network requests. Manual schedules, provider minimum intervals and backoff still apply."
            ).font(.caption).foregroundStyle(.secondary)
            Text(
              "For selected profiles only, choose Keep this account live in the account menu. Individual settings remain active when global live monitoring stops."
            ).font(.caption).foregroundStyle(.secondary)
            if !s.liveAccounts.isEmpty { ClearLiveAccounts(s: s) }
            RapidLocalSwitch(s: s)
            Text(
              "Applies to Ollama, llama.cpp and vLLM on this Mac. Unchanged readings are saved once every five minutes."
            ).font(.caption).foregroundStyle(.secondary)
            Toggle("Refresh stale readings after wake", isOn: $wake)
            Toggle("Reduce polling in Low Power Mode", isOn: $battery)
          }.padding(.top, 8)
        }
        Picker("Appearance", selection: $appearance) {
          ForEach(["System", "Dark", "Light"], id: \.self) { Text($0) }
        }
        Picker("Menu bar", selection: $mode) {
          ForEach(["Icon", "Remaining", "Used", "Countdown", "Pinned", "Lowest"], id: \.self) {
            Text($0)
          }
        }
        if let group = Bundle.main.object(forInfoDictionaryKey: "QuotaGroup") as? String,
          !group.isEmpty
        {
          Picker("Favorite widget provider", selection: $widgetFavorite) {
            Text("First pinned").tag("")
            ForEach(Product.catalog) { Text($0.id).tag($0.id) }
          }.onChange(of: widgetFavorite) { s.publishWidget(force: true) }
          Text(
            "Widgets show product names and pin order. Shared accounts appear once. The first pin supplies the single-account widget."
          ).font(.caption)
        }
        Toggle("Show only pinned accounts in the menu when available", isOn: $pinnedOnly)
        Text("Use the account menu to pin an account.").foregroundStyle(
          .secondary)
        Divider()
      }
      Text("Notifications").font(.headline)
      Toggle("Usage, scheduled resets and sync failures", isOn: $alerts).onChange(
        of: alerts
      ) {
        if alerts && Bundle.main.bundleURL.pathExtension == "app" {
          Task {
            do {
              alerts = try await UNUserNotificationCenter.current().requestAuthorization(options: [
                .alert, .sound,
              ])
              if !alerts { s.message = "Allow notifications in System Settings." }
            } catch {
              alerts = false
              s.message = error.localizedDescription
            }
          }
        }
      }
      DisclosureGroup("Notification schedule and limits") { NotificationOptions(s: s) }
      Text("Set usage thresholds in each account. Add reset dates to separate quota windows.")
      if s.page == "Settings" {
        Divider()
        HStack {
          Button("Shared quotas") { s.page = "Quota Pools" }
          Button("Models") { s.page = "Models" }
        }
        Divider()
        DisclosureGroup("Backups, export and storage") {
          VStack(alignment: .leading, spacing: 12) {

            Text(
              "Backups include profile details, endpoints, history and any legacy billing records. API keys stay in Keychain. Restore or merge a backup after reviewing new records."
            ).foregroundStyle(.secondary)
            HStack {
              Button("Export reports…") { exporting = true }
              Button("Encrypted backup…") {
                restoring = false
                showBackup = true
              }.accessibilityIdentifier("encryptBackup").disabled(s.demo)
              Button(s.data.accounts.isEmpty && s.data.plans.isEmpty ? "Restore…" : "Merge backup…")
              {
                restoring = true
                showBackup = true
              }.disabled(
                s.demo)
            }
            HStack {
              Button("Check and rebuild usage index") { Task { await s.repairHistory() } }
                .disabled(s.demo || s.db == nil || s.importing || !s.active.isEmpty)
                .accessibilityIdentifier("repairHistory")
              if s.repairing {
                ProgressView().controlSize(.small)
                Text("Checking history…")
              }
            }
            if let status = s.repairStatus { Text(status).foregroundStyle(.secondary) }
            Picker(
              "Keep history",
              selection: Binding(
                get: { retentionDays },
                set: { value in
                  if value == 0 { retentionDays = 0 } else { proposedDays = value }
                })
            ) {
              Text("Forever").tag(0)
              ForEach([30, 90, 180, 365], id: \.self) { Text("\($0) days").tag($0) }
            }.disabled(s.demo)
              .confirmationDialog(
                "Remove older readings now and daily?",
                isPresented: Binding(
                  get: { proposedDays > 0 }, set: { if !$0 { proposedDays = 0 } }),
                presenting: proposedDays
              ) { days in
                Button("Keep \(days) days", role: .destructive) {
                  s.attempt {
                    try s.prune(days: days)
                    retentionDays = days
                  }
                }
                Button("Cancel", role: .cancel) {}
              } message: { days in
                Text(
                  "Each series keeps its latest reading. Older history beyond \(days) days is permanently removed. Back up first if needed."
                )
              }
            HStack {
              Button("Clear history") { deletion = "Clear history" }
              Button("Delete all data", role: .destructive) { deletion = "Delete all data" }
            }
            .confirmationDialog(
              deletion + "?",
              isPresented: Binding(get: { !deletion.isEmpty }, set: { if !$0 { deletion = "" } }),
              presenting: deletion
            ) { operation in
              Button(operation, role: .destructive) {
                s.attempt {
                  var state = s.data
                  if operation == "Clear history" {
                    state.history = []
                  } else if operation == "Delete all data" {
                    for a in state.accounts where a.keyRequired { try s.vault.set(nil, a.id) }
                    state = Archive()
                    s.errors = [:]
                    s.setup.stopWaiting()
                    s.logins.stop()
                  }
                  for a in s.data.accounts where a.isHook && !s.demo {
                    var paused = a
                    paused.enabled = false
                    try Capture.configure(paused)
                    if operation == "Clear history" { try Capture.configure(a) }
                  }
                  try s.commit(state, clear: true)
                }
              }
            }
          }.padding(.top, 8)
        }
        Text(
          "QuotaBar "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              ?? "Development")
            + (Bundle.main.object(forInfoDictionaryKey: "QBReleaseSuffix") as? String ?? "")
            + " · Build "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")
        ).font(.caption).foregroundStyle(
          .secondary)
        #if canImport(Sparkle)
          if let controller = Updates.controller { UpdateControls(controller: controller) }
        #endif
      }
    }.frame(maxWidth: .infinity, alignment: .leading).panel()
      .sheet(isPresented: $exporting) { UsageExport(s: s) }
      .sheet(isPresented: $showBackup) { BackupSheet(s: s, restore: restoring) }
  }
}
