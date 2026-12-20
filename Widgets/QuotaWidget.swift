import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
  let date: Date
  let snapshot: WidgetSnapshot
}
struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: WidgetSnapshot()) }
  func entry() -> Entry {
    if let group = Bundle.main.object(forInfoDictionaryKey: "QuotaGroup") as? String,
      !group.isEmpty,
      let data = UserDefaults(suiteName: group)?.data(forKey: WidgetSnapshot.key),
      let value = try? PropertyListDecoder().decode(WidgetSnapshot.self, from: data)
    {
      return Entry(date: .now, snapshot: value)
    }
    return Entry(date: .now, snapshot: WidgetSnapshot())
  }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(entry())
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    let current = entry()
    let refresh = current.date.addingTimeInterval(1800)
    let resets = Set(
      current.snapshot.items.flatMap { [$0.reset, $0.nextReset] }.compactMap { $0 }.filter {
        $0 > current.date && $0 < refresh
      })
    completion(
      Timeline(
        entries: [current] + resets.sorted().map { Entry(date: $0, snapshot: current.snapshot) },
        policy: .after(refresh)))
  }
}
enum Panel: String {
  case pinned = "QuotaBarWidget"
  case single, lowest, resets, favorite
  var title: String {
    switch self {
    case .pinned: return "Pinned capacity"
    case .single: return "First pinned account"
    case .lowest: return "Lowest remaining"
    case .resets: return "Upcoming resets"
    case .favorite: return "Favorite provider"
    }
  }
}

struct WidgetContent: View {
  @Environment(\.widgetFamily) var family
  let entry: Entry
  let panel: Panel
  var snapshot: WidgetSnapshot { entry.snapshot }
  var now: Date { max(entry.date, .now) }
  var count: Int { family == .systemLarge ? 7 : 3 }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(
        panel.title,
        systemImage: "chart.bar.fill"
      ).font(.caption.bold()).foregroundStyle(.secondary).lineLimit(2)
      switch panel {
      case .single, .lowest:
        if let item = panel == .single ? snapshot.items.first : snapshot.lowest(at: now) {
          Text(item.product + " · " + String(item.slot)).font(.caption.bold()).lineLimit(1)
          if let pct = item.remaining(at: now) {
            Text("\(Int(pct.rounded()))% left").font(.title2.bold().monospacedDigit())
            ProgressView(value: pct, total: 100).tint(pct < 25 ? .orange : .indigo)
          } else {
            Text("No current limit").font(.caption)
          }
          Text(item.observed, style: .relative).font(.caption2).foregroundStyle(.secondary)
        } else {
          empty
        }
      case .resets:
        let list = snapshot.upcoming(at: now)
        if list.isEmpty { Text("No upcoming pinned resets").font(.caption) }
        ForEach(list.prefix(count), id: \.slot) { item in
          HStack {
            Text(item.product + " · " + String(item.slot)).lineLimit(1)
            Spacer()
            if let date = item.nextReset { Text(date, style: .relative).monospacedDigit() }
          }.font(.callout)
        }
        overflow(list.count)
      case .pinned, .favorite:
        let list = snapshot.items.filter { panel == .pinned || $0.product == snapshot.favorite }
        if list.isEmpty { empty }
        ForEach(list.prefix(count), id: \.slot) { item in
          HStack {
            Text(item.product + " · " + String(item.slot)).lineLimit(1)
            Spacer()
            if let pct = item.remaining(at: now) {
              ProgressView(value: pct, total: 100).frame(width: 65).tint(
                pct < 25 ? .orange : .indigo)
              Text("\(Int(pct.rounded()))%").monospacedDigit()
            } else {
              Text("—")
            }
          }.font(.callout)
        }
        overflow(list.count)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).containerBackground(.background, for: .widget)
  }
  var empty: some View { Text("Pin an account with a reported quota in QuotaBar.").font(.caption) }
  @ViewBuilder func overflow(_ total: Int) -> some View {
    if total > count { Text("+\(total-count) more").font(.caption2) }
  }
}
protocol QuotaPanel: Widget { var panel: Panel { get } }
extension QuotaPanel {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: panel.rawValue, provider: Provider()) { entry in
      WidgetContent(entry: entry, panel: panel)
    }.configurationDisplayName(panel.title).supportedFamilies(
      panel == .single || panel == .lowest
        ? [.systemSmall, .systemMedium] : [.systemMedium, .systemLarge])
  }
}
struct PinnedWidget: QuotaPanel { let panel = Panel.pinned }
struct SingleWidget: QuotaPanel { let panel = Panel.single }
struct LowestWidget: QuotaPanel { let panel = Panel.lowest }
struct ResetsWidget: QuotaPanel { let panel = Panel.resets }
struct FavoriteWidget: QuotaPanel { let panel = Panel.favorite }
@main struct QuotaWidgets: WidgetBundle {
  var body: some Widget {
    PinnedWidget()
    SingleWidget()
    LowestWidget()
    ResetsWidget()
    FavoriteWidget()
  }
}
