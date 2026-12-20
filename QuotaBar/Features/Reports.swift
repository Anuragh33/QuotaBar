import Charts
import SwiftUI

struct SpendingReport: View {
  let s: Store
  var body: some View {
    if !s.data.accounts.contains(where: { s.current($0).contains { $0.metric.hasPrefix("Spend") } })
    {
      ContentUnavailableView(
        "No API spending yet", systemImage: "chart.bar",
        description: Text("Connect a service that reports API costs to see spending here."))
    } else {
      if let usd = s.monthlyAPI() {
        VStack(alignment: .leading, spacing: 6) {
          Text("API spending this month").font(.headline)
          Text(usd.formatted(.currency(code: "USD"))).font(.title2.bold())
          Text(
            "Latest OpenRouter key and direct organization reports this UTC month. Reports can lag. Include each billing scope only once."
          ).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
      }
      Text("Spending snapshots").font(.headline)
      ForEach(s.data.accounts) { a in
        ForEach(s.current(a).filter { $0.metric.hasPrefix("Spend") }) { r in
          Text(a.name + " · " + r.series + " · " + r.summary + " · " + r.provenance)
          if Trends.spending(r),
            let estimate = Trends.forecast(
              s.observations(
                a, during: Trends.utc.dateInterval(of: .month, for: .now).map { $0.start..<$0.end }
              ).filter { $0.series == r.series })
          {
            Label(
              "Estimated month-end spend · " + estimate.projected.formatted(.currency(code: "USD")),
              systemImage: "chart.line.uptrend.xyaxis"
            ).font(.callout)
          }
        }
      }
    }
  }
}
struct Inventory: View {
  let s: Store
  var models: Bool { s.page == "Models" }
  var body: some View {
    let rows = s.data.accounts.flatMap { a in
      if !models { return a.linked != nil ? [] : s.current(a).filter { $0.reset != nil } }
      guard a.linked == nil else { return [] }
      let history = s.paged ? s.data.history.filter { $0.account == a.id } : s.observations(a)
      let latest = history.first { $0.source == "Ollama API" }
      var seen = Set<String>()
      return history.filter { r in
        !r.model.isEmpty
          && (r.source != "Ollama API" || latest?.time == r.time) && seen.insert(r.series).inserted
      }
    }.sorted { ($0.reset ?? .distantFuture) < ($1.reset ?? .distantFuture) }
    if rows.isEmpty {
      Text(models ? "No models recorded." : "No known resets.").foregroundStyle(.secondary)
    }
    ForEach(rows) { r in
      HStack {
        VStack(alignment: .leading) {
          Text(s.data.accounts.first { $0.id == r.account }?.name ?? "").bold()
          Text(r.series)
          Text(r.provenance).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        if models { Text(r.summary) } else if let date = r.reset { Text(date.formatted()) }
      }.panel()
    }
  }
}
struct Analytics: View {
  let s: Store
  @State var metric = ""
  @State var account: UUID?
  @State var period = ChartPeriod.month
  @State var from = Date.now.addingTimeInterval(-30 * 86400)
  @State var to = Date.now
  @State var bucket = "All"
  @State var remaining = false
  private struct Request: Equatable {
    let id: UUID?, range: Range<Date>, revision: Int, metric: String
  }
  @State private var loaded = DatabaseManager.SeriesIndex()
  @State private var completed: Request?
  @State private var loadError = ""
  func name(_ id: UUID) -> String {
    (s.data.accounts.first { $0.id == id }?.name ?? "") + " · " + String(id.uuidString.prefix(4))
  }
  var body: some View {
    let request = Request(
      id: account, range: period.dates(from: from, to: to), revision: s.historyRevision,
      metric: metric)
    let index = completed == request ? loaded : DatabaseManager.SeriesIndex()
    let series = loaded.names
    let selected = series.contains(metric) ? metric : series.first ?? ""
    let matching = index.groups[selected] ?? []
    let hasUsed = matching.contains { $0.used != nil }
    let hasRemaining = matching.contains { $0.remaining != nil }
    let showRemaining = hasRemaining && (remaining || !hasUsed)
    let raw =
      matching.allSatisfy { (showRemaining ? $0.remaining : $0.used) != nil }
      ? matching : matching.filter { (showRemaining ? $0.remaining : $0.used) != nil }
    let values = AnalyticsManager.latest(
      raw, per: ["Daily": Calendar.Component.day, "Weekly": .weekOfYear, "Monthly": .month][bucket])
    HStack {
      Picker("Account", selection: $account) {
        Text("Compare all").tag(UUID?.none)
        ForEach(s.data.accounts) { Text(name($0.id)).tag(Optional($0.id)) }
      }
      Picker("Period", selection: $period) {
        ForEach(ChartPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
    }
    .task(id: request) {
      let profile = s.data.accounts.first { $0.id == request.id }
      loaded.groups.removeAll()
      loadError = ""
      do {
        guard let db = s.db, request.id == nil || profile != nil else {
          throw Failure("Profile unavailable.")
        }
        let job = Task.detached {
          try db.series(for: profile, during: request.range, preferred: request.metric)
        }
        let result = try await withTaskCancellationHandler {
          try await job.value
        } onCancel: {
          job.cancel()
        }
        guard !Task.isCancelled else { return }
        loaded = result
      } catch {
        guard !Task.isCancelled else { return }
        loaded = DatabaseManager.SeriesIndex()
        loadError = "Unable to read this history range."
      }
      completed = request
    }
    if period == .custom {
      HStack {
        DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
        DatePicker("Through", selection: $to, in: from..., displayedComponents: .date)
      }
    }
    Picker("Series", selection: Binding(get: { selected }, set: { metric = $0 })) {
      if series.isEmpty { Text("No readings").tag("") }
      ForEach(series, id: \.self) { Text($0) }
    }
    Picker("Value", selection: Binding(get: { showRemaining }, set: { remaining = $0 })) {
      Text("Used").tag(false).disabled(!hasUsed)
      Text("Remaining").tag(true).disabled(!hasRemaining)
    }.pickerStyle(.segmented)
    Picker("Last observation", selection: $bucket) {
      ForEach(["All", "Daily", "Weekly", "Monthly"], id: \.self) { Text($0) }
    }.pickerStyle(.segmented)
    if !raw.isEmpty {
      TrendPanel(rows: matching, single: account != nil).id(selected + (account?.uuidString ?? ""))
    }
    if completed != request {
      ProgressView("Loading history…")
    } else if !loadError.isEmpty {
      Text(loadError).foregroundStyle(.red)
    } else if values.isEmpty {
      Text("No readings for this selection.").foregroundStyle(.secondary)
    } else {
      let plotted = AnalyticsManager.plot(values, remaining: showRemaining)
      if plotted.count < values.count {
        Text(
          "Chart shows \(plotted.count) of \(values.count) observations, including peaks and lows. Selection uses all observations."
        ).font(.caption).foregroundStyle(.secondary)
      }
      HistoryPlot(values: values, plotted: plotted, showRemaining: showRemaining, name: name) {
        readout($0, remaining: showRemaining)
      }
      Text("Latest observations · \(selected)").font(.headline)
      LazyVStack { ForEach(values.prefix(200)) { r in readout(r, remaining: showRemaining) } }
    }
  }
  func readout(_ r: Reading, remaining: Bool) -> some View {
    HStack {
      Text(name(r.account))
      Spacer()
      Text(r.provenance).foregroundStyle(.secondary)
      Text((remaining ? r.remaining : r.used)?.formatted() ?? "—").bold()
    }.padding(5)
  }
}

// Dragging the rule only updates the chart and readout, leaving reports and heatmaps untouched.
private struct HistoryPlot<Detail: View>: View {
  let values: [Reading], plotted: [Reading], showRemaining: Bool
  let name: (UUID) -> String
  let detail: (Reading) -> Detail
  @State private var selection: Date?
  var body: some View {
    Chart {
      ForEach(plotted.reversed()) { r in
        if let number = showRemaining ? r.remaining : r.used {
          LineMark(
            x: .value("Date", r.time),
            y: .value("Amount", NSDecimalNumber(decimal: number).doubleValue)
          ).foregroundStyle(by: .value("Account", name(r.account))).symbol(.circle)
        }
      }
      if let selection { RuleMark(x: .value("Date", selection)).foregroundStyle(.secondary) }
    }.chartXSelection(value: $selection).frame(height: 245).panel()
    if let selection, let row = AnalyticsManager.nearest(values, to: selection) {
      detail(row)
    }
  }
}
