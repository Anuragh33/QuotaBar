import Foundation
import GRDB
import UserNotifications

struct AlertPolicy {
  let preferences: UserDefaults
  var calendar = Calendar.current
  func quiet(at date: Date) -> Bool {
    guard preferences.bool(forKey: "quiet") else { return false }
    let start = preferences.object(forKey: "quietStart") as? Int ?? 22
    let end = preferences.object(forKey: "quietEnd") as? Int ?? 8
    let hour = calendar.component(.hour, from: date)
    return start < end ? (start..<end).contains(hour) : hour >= start || hour < end
  }
  func eligible(_ a: Account, at now: Date) -> Bool {
    a.enabled && a.alerts && a.linked == nil && preferences.bool(forKey: "alerts")
      && !preferences.bool(forKey: "mute." + a.product)
      && now.timeIntervalSince1970 >= preferences.double(forKey: "snoozeUntil") && !quiet(at: now)
  }
  func summaries(at now: Date) -> [String] {
    let hour = preferences.object(forKey: "summaryHour") as? Int ?? 9
    guard calendar.component(.hour, from: now) >= hour else { return [] }
    var due = [String]()
    let stamp = calendar.startOfDay(for: now).timeIntervalSince1970
    if preferences.bool(forKey: "dailySummary"), preferences.double(forKey: "sentDaily") < stamp {
      due.append("Daily")
    }
    if preferences.bool(forKey: "weeklySummary"), calendar.component(.weekday, from: now) == 2,
      preferences.double(forKey: "sentWeekly") < stamp
    {
      due.append("Weekly")
    }
    return due
  }
  struct Rule: Equatable {
    let event: String, body: String
    var urgent = false
  }
  static func rules(_ a: Account, _ r: Reading, now: Date) -> [Rule] {
    guard !a.screenshot, r.source != Screenshot.source, r.account == a.id,
      (0...86400).contains(now.timeIntervalSince(r.time)), (r.reset ?? .distantFuture) > now
    else { return [] }
    var results = [Rule]()
    if let remaining = r.percent {
      let thresholds = Set(
        a.thresholds.split(separator: ",").compactMap {
          Double($0.trimmingCharacters(in: .whitespaces))
        }.filter { $0 > 0 && $0 <= 100 && $0 <= 100 - remaining + 0.00001 })
      for t in thresholds.sorted(by: >) {
        let event = "\(r.series)-\(r.reset?.description ?? "open")-\(t)"
        results.append(
          Rule(
            event: event,
            body: r.series + (remaining <= 0 ? " exhausted" : " reached " + t.formatted() + "%"),
            urgent: remaining <= 0))
      }
    }
    return results
  }
  static func money(_ a: Account, _ r: Reading, now: Date) -> Rule? {
    guard r.account == a.id, !a.screenshot, r.source != Screenshot.source,
      (0...86400).contains(now.timeIntervalSince(r.time))
    else { return nil }
    if let low = a.lowUSD, low >= 0, r.metric.hasSuffix(" USD"), let value = r.balance, value <= low
    {
      let day = Trends.utc.startOfDay(for: now).timeIntervalSince1970
      return Rule(
        event: "balance-\(r.series)-\(day)",
        body: "Low balance · " + value.formatted(.currency(code: "USD")))
    }
    if let threshold = a.spendUSD, threshold > 0, r.metric == "Spend USD", r.window == "Monthly",
      let value = r.used, value >= threshold,
      let period = Trends.utc.dateInterval(of: .month, for: now), r.time >= period.start
    {
      return Rule(
        event: "spending-\(period.start.timeIntervalSince1970)",
        body: "Monthly spending reached " + threshold.formatted(.currency(code: "USD")))
    }
    return nil
  }
}
extension DatabaseManager {
  func releaseClaim(_ id: UUID, event: String) throws {
    try queue.write { db in
      try db.execute(
        sql: "DELETE FROM alert WHERE account=? AND event=?", arguments: [id.uuidString, event])
    }
  }
}
extension Store {
  var alertPolicy: AlertPolicy { AlertPolicy(preferences: livePreferences ?? .standard) }
  func allows(_ a: Account) -> Bool {
    !demo && !importing && Bundle.main.bundleURL.pathExtension == "app"
      && alertPolicy.eligible(a, at: .now)
  }
  func evaluate(_ a: Account, _ r: Reading) {
    guard allows(a) else { return }
    let now = Date()
    let thresholds = AlertPolicy.rules(a, r, now: now)
    if let top = thresholds.first {
      notify(a, top.event, top.body, urgent: top.urgent)
      for lower in thresholds.dropFirst() {
        let key = a.id.uuidString + lower.event
        if claimed.insert(key).inserted { _ = try? db?.claim(a.id, lower.event) }
      }
    }
    if let money = AlertPolicy.money(a, r, now: now) { notify(a, money.event, money.body) }
  }
  func notify(_ a: Account, _ event: String, _ body: String, urgent: Bool = false) {
    let key = a.id.uuidString + event
    guard allows(a), !claimed.contains(key), let db else { return }
    let cooldown = Double(alertPolicy.preferences.integer(forKey: "alertCooldown")) * 60
    guard urgent || Date.now.timeIntervalSince(lastNotice[a.id] ?? .distantPast) >= cooldown else {
      return
    }
    do {
      let send = try db.claim(a.id, event)
      if claimed.count > 10000 { claimed.removeAll() }
      claimed.insert(key)
      guard send else { return }
    } catch { return }
    lastNotice[a.id] = .now
    let content = UNMutableNotificationContent()
    content.title = a.name
    content.body = body
    content.threadIdentifier = a.id.uuidString
    if alertPolicy.preferences.bool(forKey: "notificationSound") { content.sound = .default }
    let request = UNNotificationRequest(
      identifier: UUID().uuidString, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request) { [weak self] error in
      if error != nil {
        try? db.releaseClaim(a.id, event: event)
        Task { @MainActor in
          self?.claimed.remove(key)
          self?.message = "Notification delivery failed. Check System Settings."
        }
      }
    }
  }
  func summaryText(_ profiles: [Account]) -> String {
    let low = profiles.filter { (primary($0)?.validPercent ?? 100) < 25 }.count
    let problems = profiles.filter { errors[$0.id] != nil }.count
    let soon = profiles.filter { (nextReset($0)?.timeIntervalSinceNow ?? .infinity) <= 86400 }.count
    return
      "\(profiles.count) sources · \(low) below 25% · \(soon) resets within 24h · \(problems) sync issues"
  }
  func sendSummaries() {
    let policy = alertPolicy
    let now = Date()
    let due = policy.summaries(at: now)
    guard !due.isEmpty else { return }
    let profiles = data.accounts.filter { allows($0) }
    guard !profiles.isEmpty else { return }
    let content = UNMutableNotificationContent()
    content.title = "QuotaBar · " + due.joined(separator: " & ") + " snapshot"
    content.body = summaryText(profiles)
    let stamp = policy.calendar.startOfDay(for: now).timeIntervalSince1970
    for name in due { policy.preferences.set(stamp, forKey: "sent" + name) }
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: "summary-\(stamp)", content: content, trigger: nil)
    ) { [weak self] error in
      guard error != nil else { return }
      Task { @MainActor in
        guard let self else { return }
        for name in due { self.alertPolicy.preferences.removeObject(forKey: "sent" + name) }
      }
    }
  }
}
