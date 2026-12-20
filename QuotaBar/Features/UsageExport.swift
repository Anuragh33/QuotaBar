import SwiftUI

extension Archive {
  func filtered(product: String, account: UUID?, metric: String, from: Date, to: Date) -> Archive {
    let profiles = accounts.filter {
      (product.isEmpty || $0.product == product) && (account == nil || $0.id == account)
    }
    let ids = Set(profiles.map(\.id))
    let selected = history.filter {
      ids.contains($0.account) && (metric.isEmpty || $0.metric == metric) && $0.time >= from
        && $0.time < to
    }
    return Archive(accounts: profiles, history: selected)
  }
}
struct UsageExport: View {
  let s: Store
  @Environment(\.dismiss) var dismiss
  @State var kind = ReportKind.usage
  @State var account: UUID?
  @State var product = ""
  @State var metric = ""
  @State var from: Date
  @State var to = Date.now
  @State var error = ""
  init(s: Store) {
    self.s = s
    _from = State(initialValue: (try? s.db?.oldest()) ?? s.data.history.last?.time ?? .now)
  }
  @State private var matching: Int?
  @State private var busy = false
  var selection: ExportSelection {
    let calendar = Calendar.current
    let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: to)) ?? to
    let profiles = s.data.accounts.filter {
      (product.isEmpty || $0.product == product) && (account == nil || $0.id == account)
    }
    return ExportSelection(
      accounts: profiles.map(\.id), metric: metric, from: calendar.startOfDay(for: from), to: end)
  }
  var report: ProfileExport {
    ProfileExport(s.data, product: product, account: account)
  }
  var count: Int { kind == .usage ? (matching ?? 0) : report.rows.count }
  var body: some View {
    VStack(alignment: .leading) {
      Text("Export reports").font(.title2.bold())
      Picker("Report", selection: $kind) {
        ForEach(ReportKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      Form {
        Picker("Product", selection: $product) {
          Text("All products").tag("")
          ForEach(Set(s.data.accounts.map(\.product)).sorted(), id: \.self) { Text($0) }
        }.onChange(of: product) { account = nil }
        Picker("Account", selection: $account) {
          Text("All accounts").tag(UUID?.none)
          ForEach(s.data.accounts.filter { product.isEmpty || $0.product == product }) { a in
            Text(a.name + " · " + a.product).tag(Optional(a.id))
          }
        }
        if kind == .usage {
          Picker("Measure", selection: $metric) {
            Text("All measures").tag("")
            ForEach(Set(s.data.history.map(\.metric)).sorted(), id: \.self) { Text($0) }
          }
          DatePicker("From", selection: $from, displayedComponents: .date)
          DatePicker("Through", selection: $to, displayedComponents: .date)
        }
      }
      Text(
        kind == .usage
          ? "Shared usage is filed under its source profile. JSON contains reading IDs and measurements only. CSV also includes account names and products."
          : "Includes display names and record IDs. Excludes credentials, login fields, local paths and private notes."
      ).font(.caption).foregroundStyle(.secondary)
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        if busy || (kind == .usage && matching == nil) {
          ProgressView().controlSize(.small)
        } else {
          Text("\(count) records")
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Group {
          Button("CSV") { write(true) }
          Button("JSON") { write(false) }
        }.disabled(count == 0)
      }
    }.padding(22).frame(width: 465).disabled(busy).interactiveDismissDisabled(busy)
      .task(id: kind == .usage ? selection : nil) {
        guard kind == .usage, let db = s.db else { return }
        let query = selection
        matching = nil
        error = ""
        do {
          let total = try await Task.detached { try db.count(query) }.value
          if !Task.isCancelled { matching = total }
        } catch {
          if !Task.isCancelled {
            matching = 0
            self.error = error.localizedDescription
          }
        }
      }
  }
  func write(_ csv: Bool) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = kind.rawValue.lowercased() + (csv ? ".csv" : ".json")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    if kind == .usage {
      guard let db = s.db else {
        error = "Storage unavailable."
        return
      }
      let query = selection
      let profiles = s.data.accounts
      busy = true
      Task {
        defer { busy = false }
        do {
          try await Task.detached { try db.export(query, profiles: profiles, csv: csv, to: url) }
            .value
          dismiss()
        } catch { self.error = error.localizedDescription }
      }
    } else {
      do {
        try report.data(csv: csv).write(to: url, options: .atomic)
        dismiss()
      } catch { self.error = error.localizedDescription }
    }
  }
}
