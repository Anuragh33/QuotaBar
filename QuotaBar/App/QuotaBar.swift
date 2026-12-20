import ServiceManagement
import SwiftUI

#if canImport(Sparkle)
  import Sparkle
#endif

@main enum EntryPoint {
  @MainActor static func main() {
    let args = CommandLine.arguments
    if args.count > 1 && ["--claude-status", "--gemini-after-model"].contains(args[1]) {
      Capture.run(args)
      return
    }
    if #available(macOS 15.0, *) { ModernQuotaBar.main() } else { QuotaBarApp.main() }
  }
}
@MainActor private func launchStore() -> Store {
  let model = Store(
    demo: CommandLine.arguments.contains("--demo"),
    memory: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil)
  AppContext.current = model
  #if canImport(Sparkle)
    if !model.demo && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
      Updates.start()
    }
  #endif
  if UserDefaults.standard.bool(forKey: "hideDock") {
    Task { @MainActor in NSApp?.setActivationPolicy(.accessory) }
  }
  if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { model.begin() }
  return model
}
struct QuotaBarApp: App {
  @State private var store = launchStore()
  var body: some Scene {
    DashboardScene(store: store)
    MenuScene(store: store)
  }
}
@available(macOS 15.0, *)
struct ModernQuotaBar: App {
  @State private var store = launchStore()
  @AppStorage("mini") var mini = true
  var body: some Scene {
    DashboardScene(store: store).defaultLaunchBehavior(mini ? .suppressed : .automatic)
    MenuScene(store: store)
  }
}
struct DashboardScene: Scene {
  let store: Store
  @Environment(\.openWindow) private var open
  @AppStorage("appearance") var appearance = "System"
  @AppStorage("mini") var mini = true
  var body: some Scene {
    Window("QuotaBar", id: "home") {
      Group { if store.db == nil { StorageUnavailable(store: store) } else { Dashboard(s: store) } }
        .frame(minWidth: 840, minHeight: 560)
        .preferredColorScheme(appearance == "System" ? nil : appearance == "Dark" ? .dark : .light)
        .onAppear {
          NSApp.setActivationPolicy(
            UserDefaults.standard.bool(forKey: "hideDock") ? .accessory : .regular)
          if #unavailable(macOS 15.0), mini && !store.didLaunch {
            NSApp.windows.first { $0.title == "QuotaBar" }?.orderOut(nil)
          }
          store.didLaunch = true
        }
    }.defaultSize(width: 1050, height: 710)
      .commands {
        CommandGroup(replacing: .appSettings) {
          Button("Settings…") { navigate("Settings") }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {
          Button("Add Account") { navigate("Providers") }.keyboardShortcut("n")
        }
        CommandMenu("Navigate") {
          Button("Live") { navigate("Overview") }.keyboardShortcut("1")
          Button("Overview") { navigate("Usage Analytics") }.keyboardShortcut("2")
          Button("Accounts") { navigate("All Accounts") }.keyboardShortcut("3")
        }
      }
  }
  private func navigate(_ page: String) {
    store.page = page
    open(id: "home")
    NSApp.activate(ignoringOtherApps: true)
    NSApp.windows.first { $0.title == "QuotaBar" }?.makeKeyAndOrderFront(nil)
  }
}
struct MenuScene: Scene {
  let store: Store
  var body: some Scene {
    MenuBarExtra {
      if store.db == nil { StorageUnavailable(store: store) } else { Popover(s: store) }
    } label: {
      Indicator(s: store).accessibilityLabel("QuotaBar").accessibilityValue(
        store.db == nil
          ? "Storage unavailable. Tracking paused."
          : store.active.isEmpty
            ? "\(store.data.accounts.count) accounts, \(store.near) near limit"
            : "Refreshing \(store.active.count) accounts")
    }.menuBarExtraStyle(.window)
  }
}

struct Indicator: View {
  static let symbol = "chart.bar.fill"
  let s: Store
  @AppStorage("mode") var mode = "Icon"
  var body: some View {
    if mode == "Icon" {
      Image(systemName: Self.symbol).symbolRenderingMode(.monochrome)
    } else {
      TimelineView(.periodic(from: .now, by: 30)) { _ in usage }
    }
  }
  @ViewBuilder private var usage: some View {
    let enabled = s.data.accounts.filter { s.availableForIndicator($0) }
    let accounts =
      s.pinned.isEmpty
      ? (mode == "Lowest" ? enabled : Array(enabled.prefix(1)))
      : s.pinned.filter { s.availableForIndicator($0) }
    let values = accounts.compactMap { a in s.primary(a).map { (a, $0) } }
    if values.isEmpty {
      Image(systemName: Indicator.symbol)
    } else if mode == "Countdown", let reset = values.first?.1.reset, reset > Date.now {
      Text(reset, style: .timer)
    } else if mode == "Pinned" {
      Text(
        values.prefix(4).map { a, r in
          String(a.name.prefix(4)) + " " + (r.validPercent.map { UsagePercent.label($0) } ?? "—")
        }.joined(separator: "  "))
    } else if let pct = mode == "Lowest"
      ? values.compactMap({ $0.1.validPercent }).min() : values.first?.1.validPercent
    {
      Text(
        mode == "Used" ? UsagePercent.label(100 - pct) + " used" : UsagePercent.label(pct) + " left"
      )
    } else {
      Text("QB —")
    }
  }
}
struct RefreshAccounts: View {
  let s: Store
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var description: String {
    switch s.active.count {
    case 0: return "Refresh all accounts"
    case 1: return "Refreshing one account"
    default: return "Refreshing " + String(s.active.count) + " accounts"
    }
  }
  var body: some View {
    Button {
      Task { await s.refresh() }
    } label: {
      Group {
        if s.active.isEmpty {
          Image(systemName: "arrow.clockwise")
        } else if reduceMotion {
          Image(systemName: "hourglass")
        } else {
          ProgressView().controlSize(.small)
        }
      }.frame(width: 24, height: 24).contentShape(Rectangle())
    }.help(description).accessibilityLabel(description).accessibilityIdentifier("refreshAccounts")
      .keyboardShortcut("r").disabled(!s.active.isEmpty)
  }
}

struct ServiceSelector: View {
  let products: [String]
  @Binding var selection: String
  private var picker: some View {
    Picker("Service", selection: $selection) {
      Text("All").tag("")
      ForEach(products, id: \.self) { Text($0).tag($0) }
    }.labelsHidden().accessibilityLabel("Filter accounts by service")
      .accessibilityValue(selection.isEmpty ? "All services" : selection)
      .accessibilityIdentifier("menuService")
  }
  var body: some View {
    ViewThatFits(in: .horizontal) {
      picker.pickerStyle(.segmented)
      picker.pickerStyle(.menu).frame(maxWidth: .infinity)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct UsageStrip: View {
  let reading: Reading
  var accountName = ""
  func spokenValue(at date: Date) -> String {
    var parts = [value(at: date, spoken: true)]
    if let reset = reading.reset, reset > date {
      parts.append("Resets " + reset.formatted(date: .abbreviated, time: .shortened))
    }
    return parts.joined(separator: ", ")
  }
  @Environment(\.colorSchemeContrast) private var contrast
  func value(at date: Date, spoken: Bool = false) -> String {
    if let reset = reading.reset, reset <= date { return "Reset passed" }
    guard let pct = reading.percent else { return reading.summary }
    if pct == 0 { return "At limit" }
    return UsagePercent.label(pct, spoken: spoken) + " left"
  }
  var body: some View {
    TimelineView(.periodic(from: .now, by: 30)) { tick in
      let expired = (reading.reset ?? .distantFuture) <= tick.date
      let pct = expired ? nil : reading.percent
      let exhausted = pct == 0
      VStack(alignment: .leading, spacing: 5) {
        HStack(alignment: .firstTextBaseline) {
          Text(reading.series.replacingOccurrences(of: " % · ", with: " · ")).lineLimit(2).help(
            reading.series)
          Spacer(minLength: 6)
          Text(value(at: tick.date))
            .fontWeight(.semibold).monospacedDigit().layoutPriority(1)
        }
        if let pct {
          let tint: Color = pct == 0 ? .red : pct < 25 ? .orange : .teal
          GeometryReader { proxy in
            Capsule().fill(.secondary.opacity(contrast == .increased ? 0.35 : 0.15))
              .overlay(alignment: .leading) {
                Capsule().fill(contrast == .increased ? Color.primary : tint)
                  .frame(width: proxy.size.width * pct / 100)
              }
          }.frame(height: 6).accessibilityHidden(true)
        }
        if let reset = reading.reset {
          Group {
            if reset <= tick.date {
              Text("Refresh to check the new limit")
            } else if exhausted {
              HStack(spacing: 4) {
                Text("Resets in")
                Text(timerInterval: tick.date...reset, countsDown: true).monospacedDigit()
              }
            } else {
              Text("Resets " + reset.formatted(.relative(presentation: .numeric)))
            }
          }.font(.caption).foregroundStyle(Color.primary.opacity(0.74))
        }
      }.font(.callout).accessibilityElement(children: .ignore)
        .accessibilityLabel(
          [accountName, reading.series.replacingOccurrences(of: " % · ", with: " · ")].filter {
            !$0.isEmpty
          }.joined(separator: ", ")
        )
        .accessibilityValue(spokenValue(at: tick.date))
    }
  }
}

struct QuickAccount: View {
  let s: Store
  let a: Account
  var dashboard = false
  var addAnother: (() -> Void)? = nil
  private var spokenName: String { a.name == a.product ? a.product : a.product + ", " + a.name }
  private func preview(_ rows: [Reading]) -> [Reading] {
    guard !expanded, rows.count > 2 else { return rows }
    if let primary = s.primary(a), !rows.prefix(2).contains(where: { $0.id == primary.id }) {
      return [rows[0], primary]
    }
    return Array(rows.prefix(2))
  }
  let edit: (Editor) -> Void
  @State private var expanded = false
  var body: some View {
    let rows = s.current(a)
    let card = AccountCard(s: s, a: a, compact: !dashboard, edit: edit)
    let state = s.connection(a)
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(a.product).font(.headline).accessibilityAddTraits(.isHeader).accessibilityLabel(
            spokenName)
          if a.name != a.product {
            Text(a.name).lineLimit(1).truncationMode(.middle).help(a.name).accessibilityHidden(true)
              .font(.callout)
              .foregroundStyle(Color.primary.opacity(0.74))
          }
        }
        Spacer()
        if a.pinned {
          Image(systemName: "pin.fill").foregroundStyle(Color.primary.opacity(0.74))
            .accessibilityLabel("Pinned")
        }
        if state != .monitoring {
          state.label.font(.caption)
        } else if s.isLive(s.owner(a) ?? a) {
          Label("Live", systemImage: "waveform.path.ecg").font(.caption)
        }
        Menu {
          if let addAnother {
            Button("Add another " + a.product + " account…", action: addAnother)
            Button("Collapse " + a.product) { s.collapsed.insert(a.product) }
            Divider()
          }
          card.actions
        } label: {
          Image(systemName: "ellipsis.circle").font(.title3)
        }
        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Actions for " + a.name)
      }
      if let owner = s.owner(a) {
        Label("Shared with " + owner.name, systemImage: "link").font(.caption)
      }
      if let issue = s.status(a) {
        Text(issue).font(.callout).fixedSize(horizontal: false, vertical: true)
      }
      if rows.isEmpty || state == .problem || state == .paused
        || s.inactiveLogins.contains(a.linked ?? a.id)
      {
        if dashboard || a.poolSource == nil { card.primaryAction.buttonStyle(.link) }
      }
      ForEach(preview(rows)) { row in
        UsageStrip(reading: row, accountName: spokenName)
        if expanded {
          Text([row.summary, row.provenance].joined(separator: " · ")).font(.caption)
            .foregroundStyle(Color.primary.opacity(0.74))
        }
      }
      if !rows.isEmpty {
        HStack {
          if let observed = rows.map(\.time).max() {
            Text(
              "As of "
                + observed.formatted(
                  date: Calendar.current.isDateInToday(observed) ? .omitted : .abbreviated,
                  time: .shortened)
            )
            .foregroundStyle(Color.primary.opacity(0.74))
          }
          Spacer()
          Button(expanded ? "Less" : rows.count > 2 ? "All \(rows.count) readings" : "Details") {
            expanded.toggle()
          }
          .buttonStyle(.link).accessibilityLabel(
            (expanded ? "Hide details for " : "Show details for ") + a.name
          )
          .accessibilityValue(expanded ? "Expanded" : "Collapsed")
          .accessibilityIdentifier("readingDetails-" + a.id.uuidString)
        }.font(.caption)
      }
    }.padding(13).background(.background, in: RoundedRectangle(cornerRadius: 12))
      .overlay { RoundedRectangle(cornerRadius: 12).stroke(.quaternary) }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("quickAccount-" + a.id.uuidString)
      .accessibilityAction(named: "Edit " + a.name) { edit(.account(a)) }
      .accessibilityAction(named: (a.pinned ? "Unpin " : "Pin ") + a.name) {
        s.attempt { try s.togglePin(a.id) }
      }
  }
}

struct Popover: View {
  let s: Store
  @Environment(\.openWindow) var open
  @AppStorage("pinnedOnly") var pinnedOnly = false
  @State private var selected = ""
  @State private var contentHeight: CGFloat = 300
  var visible: [Account] { pinnedOnly && !s.pinned.isEmpty ? s.pinned : s.data.accounts }
  var products: [String] { Set(visible.map(\.product)).sorted() }
  func filtered(_ product: String) -> [Account] {
    let accounts = visible
    guard !product.isEmpty, accounts.contains(where: { $0.product == product }) else {
      return accounts
    }
    return accounts.filter { $0.product == product }
  }
  func show(_ page: String) {
    s.page = page
    open(id: "home")
    NSApp.activate(ignoringOtherApps: true)
    NSApp.windows.first { $0.title == "QuotaBar" }?.makeKeyAndOrderFront(nil)
  }
  var body: some View {
    let accounts = filtered(selected)
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label(s.demo ? "QuotaBar · Demo" : "QuotaBar", systemImage: Indicator.symbol).font(
          .headline)
        Spacer()
        if !accounts.isEmpty {
          Menu {
            LiveControl(s: s)
            if !s.pinned.isEmpty { Toggle("Pinned only", isOn: $pinnedOnly) }
          } label: {
            Image(systemName: "waveform.path.ecg").foregroundStyle(
              s.liveUntil == nil ? Color.primary : .accentColor)
          }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Live monitoring")
          RefreshAccounts(s: s)
        }
        Button {
          show("Settings")
        } label: {
          Image(systemName: "gearshape").frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .help("Settings").accessibilityLabel("Open QuotaBar settings")
      }.buttonStyle(.plain)
      if !s.online { Label("Offline · Saved readings", systemImage: "wifi.slash").font(.callout) }
      if s.setup.reconnecting != nil && !s.setup.note.isEmpty {
        ReconnectStatus(s: s)
      }
      if pinnedOnly && !s.pinned.isEmpty {
        HStack {
          Label("Pinned only", systemImage: "pin.fill").font(.callout)
          Spacer()
          Button("Show all accounts") { pinnedOnly = false }.buttonStyle(.link)
        }
      }
      if accounts.isEmpty {
        Text("Add your first account to see usage and reset times here.").foregroundStyle(
          .secondary
        )
        .fixedSize(horizontal: false, vertical: true)
      } else {
        if products.count > 1 {
          ServiceSelector(products: products, selection: $selected)
        }
        ScrollView {
          LazyVStack(spacing: 10) {
            ForEach(accounts) { a in
              if !s.collapsed.contains(a.product) {
                QuickAccount(
                  s: s, a: a,
                  addAnother: {
                    show("All Accounts")
                    Connections(s: s).openProduct(a.product)
                  }
                ) { item in
                  show("All Accounts")
                  s.editor = item
                }
              } else if accounts.first(where: { $0.product == a.product })?.id == a.id {
                Button {
                  s.collapsed.remove(a.product)
                } label: {
                  Label("Show " + a.product, systemImage: "chevron.right")
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }.buttonStyle(.plain)
              }
            }
          }
          .padding(1).background(
            GeometryReader { geometry in
              Color.clear.onChange(of: geometry.size.height, initial: true) {
                contentHeight = min(405, max(80, ceil(geometry.size.height)))
              }
            })
        }.id(selected).frame(height: contentHeight)
      }
      Divider()
      HStack {
        Button {
          show(s.data.accounts.isEmpty ? "Overview" : "Providers")
        } label: {
          Label("Add account", systemImage: "plus")
        }
        Spacer()
        Button("Dashboard") { show("Overview") }.keyboardShortcut("d")
        Button {
          NSApp.terminate(nil)
        } label: {
          Image(systemName: "power")
        }
        .keyboardShortcut("q").help("Quit QuotaBar").accessibilityLabel("Quit QuotaBar")
      }.buttonStyle(.borderless)
    }.padding(16).frame(width: 372)
      .onChange(of: products) { if !products.contains(selected) { selected = "" } }
  }
}

private struct StorageUnavailable: View {
  let store: Store
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("Can’t open usage history", systemImage: "externaldrive.badge.exclamationmark").font(
        .headline)
      Text("Tracking is paused. Keep the database and its companion files together.")
      Text(store.message).foregroundStyle(.secondary).textSelection(.enabled)
      HStack {
        Button("Retry") { Task { await store.retryStorage() } }.disabled(store.reopening)
        Button("Show in Finder") {
          NSWorkspace.shared.activateFileViewerSelecting([
            DatabaseManager.defaultFile.deletingLastPathComponent()
          ])
        }
        if store.reopening { ProgressView().controlSize(.small) }
        Spacer()
        Button("Quit") { NSApp.terminate(nil) }
      }
    }.frame(width: 320).padding(20)
  }
}
