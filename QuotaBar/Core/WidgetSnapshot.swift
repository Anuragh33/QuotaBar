import Foundation

struct WidgetSnapshot: Codable, Equatable, Sendable {
  struct Item: Codable, Equatable, Sendable {
    var product: String
    var slot: Int
    var percent: Double?
    var reset: Date?
    var nextReset: Date?
    var observed: Date
    func remaining(at now: Date) -> Double? {
      guard reset == nil || reset! > now else { return nil }
      return percent
    }
  }
  var items: [Item] = []
  var favorite: String?
  static let key = "widgetSnapshotV2"
  func lowest(at now: Date) -> Item? {
    items.filter { $0.remaining(at: now) != nil }.min { ($0.percent ?? 101) < ($1.percent ?? 101) }
  }
  func upcoming(at now: Date) -> [Item] {
    items.filter { ($0.nextReset ?? .distantPast) > now }.sorted {
      ($0.nextReset ?? .distantFuture) < ($1.nextReset ?? .distantFuture)
    }
  }
}
