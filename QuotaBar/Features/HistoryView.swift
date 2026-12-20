import SwiftUI

struct HistoryView: View {
  let s: Store
  @State private var account: UUID?
  @State private var trail = [HistoryCursor]()
  @State private var page = HistoryPage()
  @State private var error = ""
  @State private var loading = false
  @State private var revision = 0
  private struct Request: Hashable { let account: UUID?, cursor: HistoryCursor?, revision: Int }
  var body: some View {
    let request = Request(account: account, cursor: trail.last, revision: revision)
    VStack(alignment: .leading, spacing: 12) {
      Picker(
        "Source",
        selection: Binding(
          get: { account },
          set: {
            account = $0
            trail = []
          })
      ) {
        Text("All source profiles").tag(UUID?.none)
        ForEach(s.data.accounts) { a in Text(a.name + " · " + a.product).tag(Optional(a.id)) }
      }
      HStack {
        HistoryNavigation(trail: $trail, revision: $revision, next: page.next)
        Spacer()
        if loading { ProgressView().controlSize(.small) }
        Text("\(page.readings.count) readings")
      }.disabled(loading)
      Text(
        "50 readings per page. Shared usage appears once under its source. Choose Newest to include recent changes."
      ).font(.caption).foregroundStyle(.secondary)
      if !error.isEmpty {
        Text(error).foregroundStyle(.red)
      } else if page.readings.isEmpty && !loading {
        Text("No readings for this source.")
      }
      LazyVStack(alignment: .leading, spacing: 10) {
        ForEach(page.readings) { row in
          HStack {
            VStack(alignment: .leading) {
              Text(s.data.accounts.first { $0.id == row.account }?.name ?? "Unknown profile").bold()
              Text(row.series)
              Text(row.provenance).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(row.summary).monospacedDigit()
          }
          Divider()
        }
      }
    }
    .task(id: request) {
      guard let db = s.db else {
        error = "Storage unavailable."
        return
      }
      loading = true
      do {
        let result = try await Task.detached {
          try db.page(account: request.account, after: request.cursor)
        }.value
        guard !Task.isCancelled else { return }
        page = result
        error = ""
      } catch {
        guard !Task.isCancelled else { return }
        page = HistoryPage()
        self.error = "Could not read this history page."
      }
      loading = false
    }
  }
}

struct HistoryNavigation: View {
  @Binding var trail: [HistoryCursor]
  @Binding var revision: Int
  let next: HistoryCursor?
  var body: some View {
    HStack {
      Button("Newest") {
        trail = []
        revision += 1
      }.accessibilityIdentifier("historyNewest")
      Button("Newer") { if !trail.isEmpty { trail.removeLast() } }.disabled(trail.isEmpty)
      Text("Page \(trail.count + 1)").monospacedDigit()
      Button("Older") { if let next { trail.append(next) } }.disabled(next == nil)
        .accessibilityIdentifier("historyOlder")
    }
  }
}
