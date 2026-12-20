import Foundation

enum Trends {
  struct Estimate {
    let hourly: Double, daily: Double, projected: Double, horizon: Date, exhaustion: Date?,
      count: Int, span: TimeInterval
    let spend: Bool
  }
  struct Activity {
    var cells = [Int: Double]()
    var observations = false
    var peak: Int? {
      let totals = Dictionary(grouping: cells.keys, by: { $0 % 24 }).mapValues {
        $0.reduce(0.0) { $0 + (cells[$1] ?? 0) }
      }
      return totals.filter { $0.value > 0 }.max {
        $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value
      }?.key
    }
  }
  static var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = .gmt
    return c
  }
  static func spending(_ r: Reading) -> Bool {
    r.metric == "Spend USD" && r.window == "Monthly" && r.source.hasSuffix("API")
  }
  static func value(_ r: Reading) -> Decimal? {
    if spending(r) { return r.used }
    if r.metric == "Key cap USD" && r.reset == nil { return nil }
    if r.unlimited == true || r.source == Screenshot.source { return nil }
    if let left = r.remaining { return -left }
    return nil
  }
  static func difference(_ older: Reading, _ newer: Reading) -> Double? {
    guard older.account == newer.account, older.source == newer.source,
      older.metric == newer.metric, older.window == newer.window, older.model == newer.model,
      newer.time > older.time, older.reset == newer.reset, older.limit == newer.limit,
      (newer.reset ?? .distantFuture) > newer.time,
      !spending(newer) || utc.isDate(older.time, equalTo: newer.time, toGranularity: .month),
      let a = value(older), let b = value(newer), b >= a
    else { return nil }
    return NSDecimalNumber(decimal: b - a).doubleValue
  }
  // Newest first. Fit an elapsed-time trend on one uninterrupted quota or billing window.
  static func forecast(_ rows: [Reading], now: Date = .now) -> Estimate? {
    guard let last = rows.first, let firstValue = value(last) else { return nil }
    let spend = spending(last)
    guard (0...(spend ? 86400.0 : 3600.0)).contains(now.timeIntervalSince(last.time)) else {
      return nil
    }
    let horizon: Date
    if spend {
      guard let month = utc.dateInterval(of: .month, for: last.time), now < month.end else {
        return nil
      }
      horizon = month.end
    } else {
      guard let end = last.reset, end > now, (last.remaining ?? 0) > 0 else { return nil }
      horizon = min(end, now.addingTimeInterval(86400))
    }
    var previous = last
    var points: [(Double, Double)] = [(0, 0)]
    for r in rows.dropFirst() {
      let age = last.time.timeIntervalSince(r.time)
      guard age <= (spend ? 31 * 86400.0 : 7 * 86400.0), difference(r, previous) != nil,
        let amount = value(r)
      else { break }
      points.append((-age / 3600, NSDecimalNumber(decimal: amount - firstValue).doubleValue))
      previous = r
    }
    let span = last.time.timeIntervalSince(previous.time)
    guard points.count >= 3, span >= (spend ? 86400 : 600) else { return nil }
    let n = Double(points.count)
    let x = points.reduce(0.0) { $0 + $1.0 } / n
    let y = points.reduce(0.0) { $0 + $1.1 } / n
    var cov = 0.0
    var variance = 0.0
    for (t, v) in points {
      cov += (t - x) * (v - y)
      variance += (t - x) * (t - x)
    }
    let rate = cov / variance
    let average =
      NSDecimalNumber(decimal: firstValue - (value(previous) ?? firstValue)).doubleValue * 86400
      / span
    guard rate.isFinite, rate > 0, average.isFinite else { return nil }
    let amount = NSDecimalNumber(decimal: firstValue).doubleValue
    let expected = amount + rate * horizon.timeIntervalSince(last.time) / 3600
    guard expected.isFinite else { return nil }
    var exhaustion: Date?
    if !spend, let reset = last.reset {
      let seconds = -amount * 3600 / rate
      if seconds.isFinite, seconds > now.timeIntervalSince(last.time),
        seconds < reset.timeIntervalSince(last.time)
      {
        exhaustion = last.time.addingTimeInterval(seconds)
      }
    }
    return Estimate(
      hourly: rate, daily: average, projected: spend ? expected : max(0, -expected),
      horizon: horizon, exhaustion: exhaustion, count: points.count, span: span, spend: spend)
  }
  static func activity(_ rows: [Reading], calendar: Calendar = .current) -> Activity {
    var result = Activity()
    result.observations = !rows.contains { value($0) != nil }
    var latest = [UUID: (row: Reading, cell: Int)]()
    var interval: DateInterval?
    var key = 0
    for r in rows {
      // Cache only the calendar's actual hour. Respect DST and fractional UTC offsets.
      if interval.map({ r.time < $0.start || r.time >= $0.end }) ?? true {
        interval = calendar.dateInterval(of: .hour, for: r.time)
        key =
          (calendar.component(.weekday, from: r.time) - 1) * 24
          + calendar.component(.hour, from: r.time)
      }
      if result.observations {
        result.cells[key, default: 0] += 1
        continue
      }
      if let later = latest[r.account], later.row.time.timeIntervalSince(r.time) <= 3600,
        let delta = difference(r, later.row)
      {
        result.cells[later.cell, default: 0] += delta
      }
      latest[r.account] = (r, key)
    }
    return result
  }
}

enum ChartPeriod: String, CaseIterable {
  case today = "Today"
  case yesterday = "Yesterday"
  case week = "Last 7 days"
  case month = "Last 30 days"
  case quarter = "Last 90 days"
  case year = "Last 365 days"
  case thisMonth = "Current month"
  case previous = "Previous month"
  case thisYear = "Current year"
  case custom = "Custom"
  func dates(from: Date, to: Date, now: Date = .now, calendar c: Calendar = .current) -> Range<Date>
  {
    let today = c.startOfDay(for: now)
    func add(_ unit: Calendar.Component, _ n: Int, _ date: Date) -> Date {
      c.date(byAdding: unit, value: n, to: date) ?? date
    }
    let tomorrow = add(.day, 1, today)
    let month = c.dateInterval(of: .month, for: now)?.start ?? today
    switch self {
    case .today: return today..<tomorrow
    case .yesterday: return add(.day, -1, today)..<today
    case .thisMonth: return month..<tomorrow
    case .previous: return add(.month, -1, month)..<month
    case .thisYear: return (c.dateInterval(of: .year, for: now)?.start ?? today)..<tomorrow
    case .custom:
      return c.startOfDay(for: min(from, to))..<add(.day, 1, c.startOfDay(for: max(from, to)))
    default:
      let days = self == .week ? 7 : self == .month ? 30 : self == .quarter ? 90 : 365
      return add(.day, 1 - days, today)..<tomorrow
    }
  }
}
