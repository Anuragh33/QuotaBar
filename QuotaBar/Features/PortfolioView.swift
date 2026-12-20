import SwiftUI

struct PortfolioView: View {
  let s: Store
  @Binding var filter: AccountFilter
  var body: some View {
    let accounts = s.data.accounts
    let sources = accounts.filter { $0.enabled && $0.linked == nil }
    let resets = sources.filter { (s.nextReset($0)?.timeIntervalSinceNow ?? .infinity) <= 86400 }
      .count
    let issues = accounts.filter { s.connection($0) == .problem && $0.linked == nil }.count
    let monitored = sources.filter {
      s.connection($0) == .monitoring || s.connection($0) == .syncing
    }
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 4),
      spacing: 10
    ) {
      tile(
        "Live services", String(Set(monitored.map(\.product)).count), "square.stack.3d.up", .blue
      ) {
        s.adding = true
      }
      tile("Accounts", String(accounts.count), "person.2", .indigo) {
        filter = AccountFilter()
        s.page = "All Accounts"
      }
      tile("Near limit", String(s.near), "gauge.with.dots.needle.67percent", .orange) {
        filter = AccountFilter(near: true)
      }
      tile("Issues", String(issues), "exclamationmark.circle", issues == 0 ? .green : .orange) {
        filter = AccountFilter(state: .problem)
      }
      tile(
        "API this month", s.monthlyAPI()?.formatted(.currency(code: "USD")) ?? "—",
        "dollarsign.circle", .mint
      ) { s.page = "Spending" }.help(
        "Latest current-month OpenRouter key and direct API organization reports in USD")
      tile("Resets in 24h", String(resets), "clock.arrow.circlepath", .blue) {
        filter = AccountFilter(resetSoon: true)
      }
    }
  }
  func tile(
    _ label: String, _ value: String, _ symbol: String, _ color: Color, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 5) {
          Image(systemName: symbol).foregroundStyle(color)
          Text(label).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }.font(.callout)
        Text(value).font(.title2.bold().monospacedDigit()).minimumScaleFactor(0.65).fixedSize(
          horizontal: false, vertical: true)
      }.frame(maxWidth: .infinity, alignment: .leading).panel().contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(label + ", " + value)
  }
}

struct FilterControls: View {
  let s: Store
  @Binding var f: AccountFilter
  @Binding var grid: Bool
  var showLayout = true
  @State private var open = false
  @FocusState private var searching: Bool
  var body: some View {
    HStack {
      Button {
        searching = true
      } label: {
        Image(systemName: "magnifyingglass")
      }
      .buttonStyle(.plain).keyboardShortcut("f").accessibilityLabel("Find accounts").help(
        "Find accounts (⌘F)")
      TextField("Search accounts or models", text: $f.query)
        .textFieldStyle(.roundedBorder).focused($searching)
        .onExitCommand { if f.query.isEmpty { searching = false } else { f.query = "" } }
        .accessibilityIdentifier("accountSearch")
      Button {
        open.toggle()
      } label: {
        Label(
          "Filter",
          systemImage: f.filtering
            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
      }.popover(isPresented: $open) { options }
      Picker("Sort", selection: $f.order) {
        ForEach(AccountOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.labelsHidden().frame(width: 144).accessibilityLabel("Sort accounts")
      if showLayout {
        Button {
          grid.toggle()
        } label: {
          Image(systemName: grid ? "list.bullet" : "square.grid.2x2")
        }.help(grid ? "List view" : "Grid view").accessibilityLabel(
          grid ? "List view" : "Grid view")
      }
    }
    if f.filtering || !f.query.isEmpty {
      HStack {
        Text("\(s.matches(f).count) of \(s.data.accounts.count) accounts").foregroundStyle(
          .secondary)
        if f.near { Text("Below 25% remaining") }
        if f.resetSoon { Text("Reset within 24 hours") }
        if let state = f.state { Text(state.rawValue) }
        if !f.product.isEmpty { Text(f.product) }
        Spacer()
        Button("Clear filters") {
          f = AccountFilter(order: f.order)
        }.buttonStyle(.link)
      }.font(.callout)
    }
  }
  func choice(_ label: String, _ binding: Binding<String>, _ values: [String]) -> some View {
    Picker(label, selection: binding) {
      Text("All").tag("")
      ForEach(Set(values.filter { !$0.isEmpty }).sorted(), id: \.self) { Text($0).tag($0) }
    }
  }
  var options: some View {
    let accounts = s.data.accounts
    return Form {
      choice("Service", $f.product, accounts.map(\.product))
      Picker("Account", selection: $f.profile) {
        Text("All").tag(UUID?.none)
        ForEach(accounts) {
          Text($0.name + " · " + $0.product + " · " + $0.id.uuidString.prefix(4)).tag(
            Optional($0.id))
        }
      }
      choice("Group", $f.group, accounts.map(\.group))
      choice("Model", $f.model, accounts.flatMap { s.current($0).map(\.model) })
      Picker("Status", selection: $f.state) {
        Text("All").tag(AccountState?.none)
        ForEach(AccountState.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
      }
      Picker("Reading age", selection: $f.days) {
        Text("Any time").tag(0)
        ForEach([1, 7, 30, 90, 365], id: \.self) { Text("Last \($0) days").tag($0) }
      }
      Toggle("Pinned only", isOn: $f.pinned)
      Toggle("Below 25% remaining", isOn: $f.near)
      Toggle("Reset within 24 hours", isOn: $f.resetSoon)
      HStack {
        Button("Clear filters") { f = AccountFilter(order: f.order) }
        Spacer()
        Button("Done") { open = false }.keyboardShortcut(.defaultAction)
      }
    }.frame(width: 345).padding(18)
  }
}
