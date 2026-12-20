import SwiftUI

struct TrendPanel: View {
  let rows: [Reading]
  let single: Bool
  let activity: Trends.Activity
  init(rows: [Reading], single: Bool) {
    self.rows = rows
    self.single = single
    self.activity = Trends.activity(rows)
  }
  @State var selected: Int?
  func number(_ v: Double) -> String { v.formatted(.number.precision(.significantDigits(1...4))) }
  func description(_ key: Int, _ activity: Trends.Activity) -> String {
    let day = Calendar.current.weekdaySymbols[key / 24]
    let hour = String(format: "%02d:00", key % 24)
    let value = activity.cells[key].map(number) ?? "No data"
    return day + " · " + hour + " · " + value
  }
  var body: some View {
    let high = activity.cells.values.max() ?? 0
    let calendar = Calendar.current
    VStack(alignment: .leading, spacing: 12) {
      if single, let estimate = Trends.forecast(rows), let first = rows.first {
        let unit =
          estimate.spend ? "USD" : first.metric.hasSuffix("%") ? "percentage points" : first.metric
        Label("Estimated trend", systemImage: "chart.line.uptrend.xyaxis").font(.headline)
        HStack(spacing: 24) {
          stat("Per hour", number(estimate.hourly))
          stat("Daily average", number(estimate.daily))
          stat(
            estimate.spend ? "Month-end spend" : "Remaining at forecast", number(estimate.projected)
          )
        }
        Text(
          "\(estimate.count) readings over \(number(estimate.span/3600)) hours · \(unit) · projection to \(estimate.horizon.formatted())"
        ).font(.caption).foregroundStyle(.secondary)
        if let time = estimate.exhaustion {
          Label("May run out " + time.formatted(), systemImage: "clock.badge.exclamationmark")
            .foregroundStyle(.orange)
        }
        Divider()
      } else {
        Text(
          single
            ? "Forecast needs three recent, consistent readings in one reset window over at least ten minutes, or a day of monthly API spend."
            : "Choose one account to see its forecast."
        ).font(.caption).foregroundStyle(.secondary)
      }
      HStack {
        Text(activity.observations ? "Reading frequency" : "Usage heatmap").font(.headline)
        Spacer()
        if let peak = activity.peak {
          Text(String(format: "Peak hour · %02d:00", peak)).font(.callout.bold())
        }
      }
      if activity.cells.isEmpty {
        Text("No comparable readings within an hour of each other.").foregroundStyle(.secondary)
      } else {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
          GridRow {
            Text("")
            ForEach(0..<24, id: \.self) { hour in
              Text(hour % 4 == 0 ? "\(hour)" : "").font(.caption2)
            }
          }
          ForEach(0..<7, id: \.self) { index in
            let day = (calendar.firstWeekday - 1 + index) % 7
            GridRow {
              Text(calendar.shortWeekdaySymbols[day]).font(.caption2)
              ForEach(0..<24, id: \.self) { hour in
                let key = day * 24 + hour
                let value = activity.cells[key]
                let strength = high > 0 ? sqrt((value ?? 0) / high) : 0
                RoundedRectangle(cornerRadius: 3).fill(
                  value == nil
                    ? Color.secondary.opacity(0.09) : Color.indigo.opacity(0.18 + 0.82 * strength)
                )
                .frame(minWidth: 8, maxWidth: .infinity, minHeight: 17, maxHeight: 17)
                .overlay(
                  RoundedRectangle(cornerRadius: 3).stroke(selected == key ? Color.primary : .clear)
                )
                .onHover { inside in if inside { selected = key } }
                .onTapGesture { selected = key }
                .accessibilityElement().accessibilityLabel(description(key, activity))
              }
            }
          }
        }
        Text(
          selected.map { description($0, activity) } ?? "Hover over a cell to inspect the total."
        ).font(.callout.monospacedDigit())
        Text(
          activity.observations
            ? "Local time · Counts saved observations only. Polling frequency affects this view."
            : "Local time · Estimated changes assigned to the later reading’s hour. Gaps over one hour and reset boundaries are excluded. Gray means no data."
        ).font(.caption).foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).panel()
  }
  func stat(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.title3.bold().monospacedDigit())
    }
  }
}
