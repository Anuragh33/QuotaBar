import SwiftUI

extension View {
  func panel() -> some View {
    padding(16).background(.background, in: RoundedRectangle(cornerRadius: 10)).overlay(
      RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
  }
}
struct AccountCard: View {
  let s: Store, a: Account, compact: Bool, edit: (Editor) -> Void
  var canReorder = false
  @State private var expanded = false
  @Environment(\.colorSchemeContrast) private var contrast
  var detailLabel: String { (expanded ? "Hide details for " : "Show details for ") + a.name }
  var tint: Color { palette[a.color] ?? .indigo }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        if let pct = s.primary(a)?.validPercent, !compact {
          ZStack {
            Circle().stroke(tint.opacity(contrast == .increased ? 0.38 : 0.14), lineWidth: 4)
            Circle().trim(from: 0, to: pct / 100).stroke(
              pct < 10 ? Color.red : pct < 25 ? Color.orange : tint,
              style: StrokeStyle(lineWidth: 4, lineCap: .round)
            ).rotationEffect(.degrees(-90))
            Text(UsagePercent.label(pct)).lineLimit(1).minimumScaleFactor(0.75).font(
              .caption2.bold().monospacedDigit())
          }.frame(width: 42, height: 42).accessibilityElement(children: .ignore).accessibilityLabel(
            "Lowest remaining, " + UsagePercent.label(pct, spoken: true))
        } else {
          Text(String(a.product.prefix(2)).uppercased()).accessibilityHidden(true).font(
            .caption.bold()
          ).foregroundStyle(tint)
            .frame(width: 32, height: 32).background(
              tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
        }
        VStack(alignment: .leading) {
          Text(a.name).font(.headline).lineLimit(2).truncationMode(.middle)
            .help(a.name).accessibilityAddTraits(.isHeader)
          Text([a.product, a.tier, a.group].filter { !$0.isEmpty }.joined(separator: " · ")).font(
            .caption
          ).foregroundStyle(.secondary)
        }
        Spacer()
        if a.pinned {
          Image(systemName: "pin.fill").foregroundStyle(tint).accessibilityLabel("Pinned")
        }
        if s.active.contains(a.linked ?? a.id) {
          ProgressView().controlSize(.small).accessibilityLabel("Refreshing " + a.name)
        }
        Menu {
          actions
        } label: {
          Image(systemName: "ellipsis.circle").font(.title3).frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Actions for " + a.name).help(
          "Manage " + a.name)
      }
      let status = s.connection(a)
      if !compact || status == .paused || status == .problem {
        HStack {
          status.label
          Spacer()
        }.font(.caption)
      }
      if let owner = s.owner(a) {
        Label("Shared with " + owner.name, systemImage: "link").font(.caption)
      }
      if let error = s.status(a) { Text(error).foregroundStyle(.primary).textSelection(.enabled) }
      if a.automatic, let observed = s.current(a).map(\.time).max(), !compact || s.status(a) != nil
      {
        HStack(spacing: 4) {
          Text("Usage as of")
          Text(observed, style: .time)
          if !Calendar.current.isDateInToday(observed) { Text(observed, style: .date) }
        }.font(.caption).foregroundStyle(.secondary).accessibilityElement(children: .combine)
      }
      if expanded && a.automatic {
        let id = a.linked ?? a.id
        if let date = s.blocked[id], date > Date.now {
          Text("Retry after " + date.formatted()).font(.caption)
        } else if let date = s.lastSuccess[id] {
          Text("Last checked " + date.formatted(date: .abbreviated, time: .shortened)).font(
            .caption
          ).foregroundStyle(.secondary)
        }
      }
      if expanded, a.automatic {
        let source = s.owner(a) ?? a
        if let check = s.eligibleCheck(source), !s.active.contains(source.id) {
          let mode =
            s.liveAccounts.contains(source.id)
            ? "Always live" : s.isLive(source) ? "Live" : "Scheduled"
          Text(
            !s.online && !source.local
              ? "Waiting for network"
              : mode + " · Next eligible check " + check.formatted(date: .omitted, time: .standard)
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
      let rows = s.current(a)
      if let plan = rows.first?.reportedPlan, plan != "unknown", !compact && a.linked == nil {
        Text("Reported plan · " + plan).font(.caption.bold())
      }
      if rows.isEmpty && s.status(a) == nil {
        Text(a.automatic ? "Waiting for the first reading" : "No readings yet").foregroundStyle(
          .secondary)
      }
      let visible = expanded ? rows.count : 2
      ForEach(rows.prefix(visible)) { r in
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(r.series).lineLimit(2).help(r.series)
            Spacer()
            Text(
              r.metric.hasSuffix("%") && r.used != nil
                ? (r.used?.formatted() ?? "") + "% used" : r.summary
            ).monospacedDigit().bold().layoutPriority(1)
          }
          if let pct = r.validPercent {
            let color: Color = pct > 50 ? .green : pct >= 25 ? .yellow : pct >= 10 ? .orange : .red
            HStack {
              ProgressView(value: pct, total: 100).tint(contrast == .increased ? .primary : color)
                .accessibilityHidden(true)
              if compact || contrast == .increased || r.id != s.primary(a)?.id {
                Text(UsagePercent.label(pct) + " left").monospacedDigit().accessibilityLabel(
                  UsagePercent.label(pct, spoken: true) + " left")
              }
            }
          }
          if let reset = r.reset {
            TimelineView(.periodic(from: .now, by: 30)) { context in
              Text(
                reset > context.date
                  ? "Resets " + reset.formatted(.relative(presentation: .numeric))
                  : "Reset passed · update reading")
            }
          }
          if expanded { Text(r.provenance).font(.caption2).foregroundStyle(.secondary) }
        }.font(.callout).accessibilityElement(children: .combine)
      }
      if compact && rows.count > 2 {
        Button(expanded ? "Show less" : "Show \(rows.count - visible) more") { expanded.toggle() }
          .buttonStyle(.link).accessibilityLabel(detailLabel).accessibilityValue(
            expanded ? "Expanded" : "Collapsed")
      }
      if !compact {
        Divider()
        HStack {
          primaryAction
          Spacer()
          Button(expanded ? "Less" : rows.count > 2 ? "All \(rows.count) readings" : "Details") {
            expanded.toggle()
          }.accessibilityLabel(detailLabel).accessibilityValue(expanded ? "Expanded" : "Collapsed")
        }.buttonStyle(.link)
      }
    }.panel().contextMenu { actions }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("account-" + a.id.uuidString)
      .accessibilityActions {
        if canReorder, let index = s.data.accounts.firstIndex(where: { $0.id == a.id }) {
          if index > 0 { Button("Move up") { move(-1) } }
          if index + 1 < s.data.accounts.count { Button("Move down") { move(1) } }
        }
      }
      .accessibilityAction(named: "Edit " + a.name) { edit(.account(a)) }
      .accessibilityAction(named: a.pinned ? "Unpin" : "Pin") {
        s.attempt { try s.togglePin(a.id) }
      }
  }
  var loginSource: Account? {
    let source = s.owner(a) ?? a
    guard !s.demo, source.enabled, let tool = source.loginTool, tool != .gemini,
      source.boundEmail != nil || source.usesCodex && !source.email.isEmpty
    else { return nil }
    return source
  }
  @ViewBuilder func reconnect(_ source: Account) -> some View {
    Button(source.loginTool == .agy ? "Switch to this account" : "Reconnect") {
      s.setup.reconnect(source, store: s)
    }.disabled(s.setup.waiting != nil || s.setup.installing != nil || s.active.contains(source.id))
      .accessibilityLabel((source.loginTool == .agy ? "Switch to " : "Reconnect ") + source.name)
  }
  @ViewBuilder var primaryAction: some View {
    if a.poolSource != nil {
      Button("Manage pool") { s.page = "Quota Pools" }.accessibilityLabel(
        "Manage pool for " + a.name)
    } else if a.automatic {
      if !a.enabled {
        Button("Resume") { s.attempt { try s.setPaused(a, false) } }.accessibilityLabel(
          "Resume " + a.name)
      } else if let source = loginSource, s.inactiveLogins.contains(source.id) {
        reconnect(source)
      } else {
        Button("Refresh") { Task { await s.refresh(a.id) } }.accessibilityLabel("Refresh " + a.name)
          .disabled(
            !a.enabled || s.active.contains(a.linked ?? a.id)
              || (s.blocked[a.linked ?? a.id] ?? .distantPast) > Date.now
              || s.owner(a)?.enabled == false)
      }
    } else {
      Button("Record usage") { edit(.reading(Reading(account: a.id))) }.accessibilityLabel(
        "Record usage for " + a.name)
    }
  }
  func move(_ delta: Int) {
    guard let index = s.data.accounts.firstIndex(where: { $0.id == a.id }),
      s.data.accounts.indices.contains(index + delta)
    else { return }
    s.attempt { try s.moveAccount(a.id, to: s.data.accounts[index + delta].id) }
  }
  @ViewBuilder var actions: some View {
    Button("Edit account…") { edit(.account(a)) }
    if !compact {
      Button("Add another " + a.product + " account…") { Connections(s: s).openProduct(a.product) }
    }
    Button(a.pinned ? "Unpin from menu bar" : "Pin to menu bar") {
      s.attempt { try s.togglePin(a.id) }
    }
    if canReorder, let index = s.data.accounts.firstIndex(where: { $0.id == a.id }),
      s.data.accounts.count > 1
    {
      Menu("Move account") {
        Button("Move up") { move(-1) }.disabled(index == 0)
        Button("Move down") { move(1) }.disabled(index == s.data.accounts.count - 1)
      }
    }
    Divider()
    primaryAction
    if a.automatic && a.enabled {
      if a.linked == nil { AccountLiveSwitch(s: s, a: a) }
      Button("Pause monitoring") { s.attempt { try s.setPaused(a, true) } }
    }
    if let source = loginSource, !s.inactiveLogins.contains(source.id) { reconnect(source) }
    Divider()
    if let tool = a.loginTool, tool != .agy, a.enabled {
      Button("Open " + tool.label + " in Terminal") {
        let profile = LoginCandidate(tool: tool, directory: a.loginDirectory, state: .unknown)
        Task {
          do { try await CLIHandoff.open(profile) } catch {
            s.message = error.localizedDescription
          }
        }
      }
    }
    if !compact && (a.product == "Ollama Local" || a.product == "Codex") {
      Button("Import report…") { importReport() }
    }
    if let url = a.link { Link("Open provider", destination: url) }
  }
}

struct NoMatchingAccounts: View {
  @Binding var filter: AccountFilter
  var reset: some View {
    Button("Show all accounts") { filter = AccountFilter(order: filter.order) }
      .accessibilityIdentifier("resetAccountSearch")
  }
  var body: some View {
    ContentUnavailableView {
      Label("No matching accounts", systemImage: "line.3.horizontal.decrease.circle")
    } description: {
      Text("Try a different search or clear your filters.")
    } actions: {
      reset
    }
  }
}

struct Dashboard: View {
  @Bindable var s: Store
  @State var filter = AccountFilter()
  @AppStorage("dashboardGrid") var grid = false
  @State private var summary = false
  var title: String {
    switch s.page {
    case "Overview": return s.data.accounts.isEmpty ? "Welcome to QuotaBar" : "Live"
    case "All Accounts": return "Accounts"
    case "Providers": return "Add account"
    case "Usage Analytics", "Spending", "Reset Calendar", "History": return "Overview"
    default: return s.page
    }
  }
  var section: String {
    switch s.page {
    case "Spending", "History", "Reset Calendar": return "Usage Analytics"
    case "Providers": return "All Accounts"
    case "Models", "Quota Pools", "Notifications": return "Settings"
    default: return s.page
    }
  }
  var accounts: [Account] { s.matches(filter) }
  var body: some View {
    NavigationSplitView {
      List(selection: Binding(get: { section }, set: { s.page = $0 })) {
        Label("Live", systemImage: "waveform.path.ecg").tag("Overview")
        Label("Overview", systemImage: "chart.xyaxis.line").tag("Usage Analytics")
        Label("Accounts", systemImage: "person.2").tag("All Accounts")
        Label("Settings", systemImage: "gearshape").tag("Settings")
        if !s.pinned.isEmpty {
          Section("Pinned") {
            ForEach(s.pinned) { a in
              Button(a.name) {
                s.page = "All Accounts"
                filter = AccountFilter(profile: a.id)
              }.buttonStyle(.plain)
            }
          }
        }
      }.navigationSplitViewColumnWidth(min: 165, ideal: 185)
    } detail: {
      VStack(spacing: 0) {
        if s.demo {
          Text("Demo accounts · Changes are temporary").padding(6).frame(
            maxWidth: .infinity
          ).font(.caption).foregroundStyle(.secondary).background(.quaternary)
        }
        if !s.online { Text("Offline · Showing stored readings") }
        if s.setup.reconnecting != nil && !s.setup.note.isEmpty {
          ReconnectStatus(s: s).padding(10)
        }
        if !s.message.isEmpty {
          HStack {
            Text(s.message)
            Button("Dismiss") { s.message = "" }
          }.padding(6)
        }
        ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            HStack {
              Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
              Spacer()
              if s.page == "Providers" {
                Button("Done") { s.page = "All Accounts" }.keyboardShortcut(.cancelAction)
              } else if ["Overview", "All Accounts"].contains(s.page), !s.data.accounts.isEmpty {
                Button {
                  s.adding = true
                } label: {
                  Label("Add account", systemImage: "plus")
                }.buttonStyle(.borderedProminent)
              }
            }
            if !s.recentConnections.isEmpty
              && ["Overview", "All Accounts", "Providers"].contains(s.page)
            {
              ConnectionSummary(s: s)
            }
            if section == "Usage Analytics" {
              Picker("Report", selection: $s.page) {
                Text("Usage").tag("Usage Analytics")
                Text("History").tag("History")
                Text("Resets").tag("Reset Calendar")
                Text("API spending").tag("Spending")
              }.pickerStyle(.segmented).labelsHidden().accessibilityLabel("Report")
            }
            switch s.page {
            case "Providers": ProviderPicker(s: s)
            case "Spending": SpendingReport(s: s)
            case "History": HistoryView(s: s)
            case "Quota Pools": PoolView(s: s)
            case "Usage Analytics": Analytics(s: s)
            case "Models", "Reset Calendar": Inventory(s: s)
            case "Notifications", "Settings": Preferences(s: s)
            default: overview
            }
          }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.id(s.page + (s.recentConnections.first?.uuidString ?? "")).background(
          Color(nsColor: .windowBackgroundColor))
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in
        if s.worker != nil, !s.sleeping, !s.demo,
          UserDefaults.standard.object(forKey: "detectLogins") as? Bool != false
        {
          s.logins.scanIfDue(s.data.accounts)
        }
      }
      .toolbar {
        if !s.data.accounts.isEmpty {
          LiveControl(s: s)
          RefreshAccounts(s: s)
        }
      }
    }
    .onChange(of: s.page) {
      if s.page == "Overview" || s.page == "Providers" { filter = AccountFilter() }
      if s.page != "Providers" { s.reviewLogins = false }
    }
    .onChange(of: s.recentConnections) {
      if !s.recentConnections.isEmpty { filter = AccountFilter() }
    }
    .onChange(of: s.adding) {
      if s.adding {
        s.page = "Providers"
        filter = AccountFilter()
        s.adding = false
      }
    }
    .sheet(item: $s.editor) { item in EditSheet(s: s, item: item) }
  }
  @ViewBuilder var overview: some View {
    if s.data.accounts.isEmpty {
      StartHere(s: s)
    } else {
      HStack {
        Text(
          (s.data.accounts.count == 1 ? "1 account" : "\(s.data.accounts.count) accounts")
            + (s.near > 0 ? " · \(s.near) near limit" : "")
        ).foregroundStyle(.secondary)
        Spacer()
        if s.page == "Overview" {
          Button(summary ? "Hide summary" : "Summary") { summary.toggle() }
        }
        if s.page == "All Accounts" && filter.profile != nil {
          Button("Show all") {
            filter = AccountFilter()
          }
        }
      }
      if s.page == "All Accounts" || filter.filtering || !filter.query.isEmpty {
        FilterControls(s: s, f: $filter, grid: $grid, showLayout: s.page == "All Accounts")
      }
      if s.page == "Overview" {
        if summary { PortfolioView(s: s, filter: $filter) }
        if !s.demo { DiscoveryStrip(s: s) }
        ForEach(Array(Set(s.recommendations)).sorted(), id: \.self) {
          Label($0, systemImage: "lightbulb").foregroundStyle(.secondary)
        }
      }
      if accounts.isEmpty {
        NoMatchingAccounts(filter: $filter)
      }
      if s.page == "Overview" {
        LazyVStack(spacing: 12) {
          ForEach(accounts) { a in
            QuickAccount(s: s, a: a, dashboard: true) { s.editor = $0 }
          }
        }
      } else {
        LazyVGrid(
          columns: grid
            ? [GridItem(.adaptive(minimum: 280), spacing: 14, alignment: .top)]
            : [GridItem(.flexible())], spacing: 14
        ) {
          ForEach(accounts) { a in
            AccountCard(
              s: s, a: a, compact: false, edit: { s.editor = $0 },
              canReorder: filter == AccountFilter()
            ).draggable(a.id.uuidString)
              .dropDestination(for: String.self) { ids, _ in
                guard filter.order == .custom else {
                  s.message = "Choose Custom order before dragging accounts."
                  return false
                }
                guard let first = ids.first, let id = UUID(uuidString: first),
                  s.data.accounts.contains(where: { $0.id == id })
                else { return false }
                s.attempt { try s.moveAccount(id, to: a.id) }
                return true
              }
          }
        }
      }
    }
  }
}
extension Store {
  var recommendations: [String] {
    var result = [String]()
    for a in data.accounts where a.enabled && status(a) == nil && !a.screenshot {
      guard let r = primary(a), let pct = r.validPercent, pct < 25,
        r.time.timeIntervalSinceNow > -3600
      else { continue }
      for b in data.accounts
      where b.enabled && b.product == a.product && b.tier == a.tier && !a.tier.isEmpty
        && status(b) == nil && !b.screenshot
      {
        if let other = primary(b), r.series == other.series, r.limit == other.limit,
          r.reset == other.reset, other.time.timeIntervalSinceNow > -3600,
          let higher = other.validPercent, higher > pct
        {
          result.append("\(b.name) has more remaining capacity than \(a.name) · \(r.series)")
          break
        }
      }
    }
    return result
  }
}

extension AccountCard {
  func importReport() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    s.attempt {
      let metadata = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
      guard let size = metadata.fileSize, size <= 16_000_000,
        let date = metadata.contentModificationDate
      else { throw Failure("Select a JSON report under 16 MB.") }
      let data = try Data(contentsOf: url)
      let decoder = JSONDecoder()
      let rows =
        try a.product == "Codex"
        ? decoder.decode(CodexReport.self, from: data).rows(a.id, date: date)
        : decoder.decode(Generation.self, from: data).rows(a.id)
      guard !rows.isEmpty else { throw Failure("No readings.") }
      let alert = NSAlert()
      alert.messageText = "Import for " + a.name + "?"
      alert.informativeText = rows.map { $0.series + " · " + $0.summary + " · " + $0.provenance }
        .joined(separator: "\n")
      alert.addButton(withTitle: "Import")
      alert.addButton(withTitle: "Cancel")
      if alert.runModal() == NSApplication.ModalResponse.alertFirstButtonReturn {
        try s.record(rows)
      }
    }
  }
}
