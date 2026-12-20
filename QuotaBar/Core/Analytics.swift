import Foundation

enum AnalyticsManager {
  // A series consists of observations, so summing them would double-count usage.
  static func latest(
    _ readings: [Reading], per component: Calendar.Component?, calendar: Calendar = .current
  ) -> [Reading] {
    guard let component else { return readings }
    var buckets = [UUID: Set<Date>]()
    var interval: DateInterval?
    return readings.filter { row in
      if interval.map({ row.time < $0.start || row.time >= $0.end }) ?? true {
        interval = calendar.dateInterval(of: component, for: row.time)
      }
      guard let date = interval?.start else {
        return false
      }
      return buckets[row.account, default: []].insert(date).inserted
    }
  }
  static func exhaustion(_ rows: [Reading], now: Date = .now) -> Date? {
    guard let latest = rows.first, let end = latest.reset, end > now, let left = latest.remaining,
      left > 0,
      (0...3600).contains(now.timeIntervalSince(latest.time))
    else { return nil }
    let sample = rows.prefix { r in
      r.account == latest.account && r.series == latest.series && r.limit == latest.limit
        && r.reset == end && r.source == latest.source && r.remaining != nil
    }
    guard sample.count >= 3, let first = sample.last, let start = first.remaining, start > left,
      latest.time.timeIntervalSince(first.time) >= 600,
      zip(sample, sample.dropFirst()).allSatisfy({ ($0.remaining ?? 0) <= ($1.remaining ?? 0) })
    else { return nil }
    let seconds =
      latest.time.timeIntervalSince(first.time)
      * NSDecimalNumber(decimal: left / (start - left)).doubleValue
    let forecast = latest.time.addingTimeInterval(seconds)
    return forecast > now && forecast < end ? forecast : nil
  }
}

extension AnalyticsManager {
  // Keep series endpoints and both extremes in each consecutive block of observations.
  static func plot(_ rows: [Reading], remaining: Bool, budget: Int = 1200) -> [Reading] {
    guard rows.count > budget else { return rows }
    let groups = Dictionary(grouping: rows.indices, by: { rows[$0].account })
    let target = max(4, budget / groups.count)
    var selected = [Int]()
    func value(_ i: Int) -> Decimal { (remaining ? rows[i].remaining : rows[i].used) ?? 0 }
    for indices in groups.values {
      guard indices.count > target else {
        selected += indices
        continue
      }
      selected.append(indices[0])
      let blocks = (target - 2) / 2
      let step = (indices.count - 2 + blocks - 1) / blocks
      for start in stride(from: 1, to: indices.count - 1, by: step) {
        var low = indices[start]
        var high = low
        var minimum = value(low)
        var maximum = minimum
        for i in indices[start..<min(indices.count - 1, start + step)] {
          let amount = value(i)
          if amount < minimum {
            minimum = amount
            low = i
          }
          if amount > maximum {
            maximum = amount
            high = i
          }
        }
        selected.append(low)
        if high != low { selected.append(high) }
      }
      selected.append(indices[indices.count - 1])
    }
    return selected.sorted().map { rows[$0] }
  }
}

extension AnalyticsManager {
  static func nearest(_ readings: [Reading], to date: Date) -> Reading? {
    var lo = 0
    var hi = readings.count
    while lo < hi {
      let mid = (hi + lo) / 2
      if readings[mid].time > date { lo = mid + 1 } else { hi = mid }
    }
    guard lo > 0 else { return readings.first }
    let newer = readings[lo - 1]
    guard lo < readings.count,
      date.timeIntervalSince(readings[lo].time) < newer.time.timeIntervalSince(date)
    else { return newer }
    return readings[lo]
  }
}
