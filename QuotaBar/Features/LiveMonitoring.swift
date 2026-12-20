import SwiftUI

extension Store {
  func unchangedSnapshot(_ a: Account, _ rows: [Reading], now: Date = .now) -> Bool {
    let old = current(a)
    guard !old.isEmpty, old.count == rows.count,
      old.allSatisfy({ now.timeIntervalSince($0.time) >= 0 && now.timeIntervalSince($0.time) < 300 }
      )
    else { return false }
    struct Sample: Hashable {
      let source, metric, window, model: String
      let used, limit, balance: Decimal?
      let reset: Date?
      let unlimited: Bool?
      init(_ r: Reading) {
        source = r.source
        metric = r.metric
        window = r.window
        model = r.model
        used = r.used
        limit = r.limit
        balance = r.balance
        reset = r.reset
        unlimited = r.unlimited
      }
    }
    let previous = Set(old.map(Sample.init))
    return previous.count == rows.count && previous == Set(rows.map(Sample.init))
  }
  func setRapidLocal(_ enabled: Bool) {
    guard !demo else { return }
    livePreferences?.set(enabled, forKey: "rapidLocal")
    rapidLocal = enabled
    restartRapidChecks()
  }
  func resumeMonitoring() {
    guard !demo else { return }
    let saved = Set(
      (livePreferences?.stringArray(forKey: "liveAccounts") ?? []).compactMap(
        UUID.init(uuidString:)))
    liveAccounts = saved.intersection(data.accounts.map(\.id))
    continuous = livePreferences?.bool(forKey: "continuousLive") == true
    startLive(until: continuous ? .distantFuture : nil)
  }
  func isLive(_ a: Account, at now: Date = .now) -> Bool {
    a.enabled && a.automatic && a.interval > 0 && a.linked == nil
      && ((liveUntil ?? .distantPast) > now || liveAccounts.contains(a.id))
  }
  func setAccountLive(_ a: Account, _ enabled: Bool) {
    guard !demo else { return }
    if enabled {
      guard data.accounts.contains(a), a.enabled, a.automatic, a.interval > 0, a.linked == nil
      else { return }
      liveAccounts.insert(a.id)
    } else {
      liveAccounts.remove(a.id)
    }
    livePreferences?.set(liveAccounts.map(\.uuidString), forKey: "liveAccounts")
    startLive(until: liveUntil)
  }
  func clearLiveAccounts() {
    liveAccounts.removeAll()
    livePreferences?.removeObject(forKey: "liveAccounts")
    startLive(until: liveUntil)
  }
  func restartRapidChecks() {
    rapidWorker?.cancel()
    rapidWorker = nil
    guard rapidLocal, data.accounts.contains(where: { isLive($0) && $0.loopbackServer }) else {
      return
    }
    rapidWorker = Task { [weak self] in
      while !Task.isCancelled, self != nil {
        do { try await Task.sleep(for: .seconds(5), tolerance: .milliseconds(250)) } catch {
          return
        }
        await self?.refresh(due: true, loopbackOnly: true, liveOnly: true, waitForCompletion: false)
      }
    }
  }
  func setContinuous(_ enabled: Bool) {
    guard !demo else { return }
    livePreferences?.set(enabled, forKey: "continuousLive")
    continuous = enabled
    startLive(until: enabled ? .distantFuture : nil)
  }
  func toggleLive() {
    if continuous {
      setContinuous(false)
      return
    }
    startLive(until: liveUntil == nil ? Date.now.addingTimeInterval(1800) : nil)
  }
  private func startLive(until end: Date?) {
    liveWorker?.cancel()
    liveWorker = nil
    liveUntil = demo ? nil : end
    restartRapidChecks()
    guard liveUntil != nil || !liveAccounts.isEmpty else { return }
    liveWorker = Task { [weak self] in
      while !Task.isCancelled, self != nil {
        if let until = self?.liveUntil, until <= .now {
          self?.liveUntil = nil
          self?.restartRapidChecks()
          if self?.liveAccounts.isEmpty == true {
            self?.liveWorker = nil
            return
          }
        }
        await self?.refresh(due: true, liveOnly: true, waitForCompletion: false)
        do { try await Task.sleep(for: .seconds(15), tolerance: .seconds(1)) } catch { return }
      }
    }
  }
  func eligibleCheck(_ a: Account, at now: Date = .now) -> Date? {
    guard a.enabled, a.automatic, a.interval > 0, a.linked == nil else { return nil }
    let normal = next[a.id] ?? now
    let floor = blocked[a.id] ?? .distantPast
    guard normal > now, errors[a.id] == nil, let success = lastSuccess[a.id] else {
      return max(floor, normal)
    }
    if !a.local && ProcessInfo.processInfo.isLowPowerModeEnabled
      && UserDefaults.standard.object(forKey: "battery") as? Bool != false
    {
      return max(normal, floor)
    }
    let live = isLive(a, at: now)
    let minimum = live && rapidLocal && a.loopbackServer ? 5.0 : Double(a.minimumMinutes) * 60
    let earliest = success.addingTimeInterval(minimum)
    if live && (liveAccounts.contains(a.id) || earliest < (liveUntil ?? .distantPast)) {
      return max(floor, min(normal, earliest))
    }
    if !a.isHook && !a.screenshot,
      let reset = current(a).compactMap(\.reset).filter({ $0 > success }).min()
    {
      return max(floor, min(normal, max(reset, earliest)))
    }
    return max(floor, normal)
  }
  func dueForCheck(_ a: Account, at now: Date = .now) -> Bool {
    guard let check = eligibleCheck(a, at: now) else { return false }
    return check <= now
  }
}

struct AccountLiveSwitch: View {
  let s: Store, a: Account
  var body: some View {
    Toggle(
      "Keep this account live",
      isOn: Binding(get: { s.liveAccounts.contains(a.id) }, set: { s.setAccountLive(a, $0) })
    )
    .disabled(
      s.demo
        || (!s.liveAccounts.contains(a.id)
          && (!a.enabled || a.interval == 0 || !a.automatic || a.linked != nil))
    )
    .accessibilityIdentifier("accountLive")
    .help(
      "Use the fastest supported schedule for this account, including after relaunch. Pausing suspends checks."
    )
  }
}
struct ClearLiveAccounts: View {
  let s: Store
  var body: some View {
    Button("Clear individual live settings (\(s.liveAccounts.count))") { s.clearLiveAccounts() }
      .disabled(s.liveAccounts.isEmpty).accessibilityIdentifier("clearLiveAccounts")
  }
}

struct LiveControl: View {
  let s: Store
  var body: some View {
    Button {
      s.toggleLive()
    } label: {
      if s.continuous {
        Label("Stop continuous live", systemImage: "stop.circle.fill")
      } else if let end = s.liveUntil {
        Label(
          "Stop live · until " + end.formatted(date: .omitted, time: .shortened),
          systemImage: "stop.circle.fill")
      } else {
        Label("Live for 30 min", systemImage: "waveform.path.ecg")
      }
    }
    .disabled(
      s.demo
        || (s.liveUntil == nil
          && !s.data.accounts.contains {
            $0.enabled && $0.automatic && $0.interval > 0 && $0.linked == nil
          })
    )
    .accessibilityValue(
      s.continuous
        ? "Continuous monitoring" : s.liveUntil == nil ? "Normal schedule" : "Temporary monitoring"
    )
    .accessibilityHint(
      s.liveUntil == nil
        ? "Checks eligible accounts more often for thirty minutes."
        : "Returns to normal schedules. Individually selected accounts stay live."
    )
    .help(
      s.continuous
        ? "Stop continuous monitoring and return to normal schedules."
        : "Check scheduled accounts at their fastest supported interval for 30 minutes. Billing reports may lag. Click again to stop."
    )
  }
}

struct RapidLocalSwitch: View {
  let s: Store
  var body: some View {
    Toggle(
      "Check local servers every 5 seconds during live monitoring",
      isOn: Binding(get: { s.rapidLocal }, set: { s.setRapidLocal($0) })
    )
    .disabled(s.demo).accessibilityIdentifier("rapidLocal")
  }
}
struct ContinuousSwitch: View {
  let s: Store
  var body: some View {
    Toggle(
      "Continuous live monitoring",
      isOn: Binding(get: { s.continuous }, set: { s.setContinuous($0) })
    )
    .disabled(s.demo).accessibilityIdentifier("continuousMonitoring")
  }
}
